% =========================================================================
%  EVALUATE_ON_DATASET.m
%  Offline evaluation script for benchmarking the drowsiness detection
%  system against labeled video datasets (e.g., NTHU-DDD, YawDD).
%
%  Usage:
%    evaluate_on_dataset('path/to/video.avi', labels_struct)
%
%  labels_struct fields:
%    .timestamps  - vector of timestamps (seconds)
%    .labels      - vector of 0 (alert) or 1 (drowsy) per timestamp
% =========================================================================

function results = evaluate_on_dataset(video_path, labels)

    clc;
    fprintf('========================================\n');
    fprintf('  Drowsiness System - Dataset Evaluation\n');
    fprintf('========================================\n\n');

    %% --- Configuration ---
    cfg = get_default_config();

    %% --- Open video file ---
    if nargin < 1 || isempty(video_path)
        [fname, fpath] = uigetfile({'*.avi;*.mp4;*.mov', 'Video Files'}, ...
                                   'Select evaluation video');
        if isequal(fname, 0)
            fprintf('[INFO] No file selected. Exiting.\n');
            results = [];
            return;
        end
        video_path = fullfile(fpath, fname);
    end

    fprintf('[INFO] Loading: %s\n', video_path);
    vReader = VideoReader(video_path);
    total_frames = round(vReader.Duration * vReader.FrameRate);
    fprintf('[INFO] Duration: %.1fs | Frames: %d | FPS: %.1f\n\n', ...
            vReader.Duration, total_frames, vReader.FrameRate);

    %% --- Initialize detectors ---
    faceDetector     = vision.CascadeObjectDetector('FrontalFace', ...
        'MinSize', [60 60], 'MergeThreshold', 4, 'ScaleFactor', 1.1);
    leftEyeDetector  = vision.CascadeObjectDetector('LeftEye',  'MergeThreshold', 3);
    rightEyeDetector = vision.CascadeObjectDetector('RightEye', 'MergeThreshold', 3);

    %% --- Default calibration (no live calibration for offline mode) ---
    calib = struct();
    calib.baseline_EAR        = 0.30;
    calib.EAR_std             = 0.03;
    calib.baseline_blink_rate = 15;
    calib.head_pitch_ref      = 0;
    calib.head_yaw_ref        = 0;

    %% --- Initialize state ---
    buf_size = cfg.PERCLOS_window_sec * round(vReader.FrameRate);
    state = struct();
    state.frame_count       = 0;
    state.fps               = vReader.FrameRate;
    state.last_time         = tic;
    state.drowsiness_score  = 0;
    state.score_smooth      = 0;
    state.alert_level       = 0;
    state.alert_count       = 0;
    state.EAR_buffer        = ones(1, buf_size) * 0.30;
    state.EAR_buf_idx       = 1;
    state.blink_timestamps  = [];
    state.in_blink          = false;
    state.yawn_count        = 0;
    state.in_yawn           = false;
    state.head_pitch_hist   = zeros(1, 30);
    state.head_yaw_hist     = zeros(1, 30);
    state.head_hist_idx     = 1;
    state.last_alert_time   = -inf;

    %% --- Storage for results ---
    pred_scores     = [];
    pred_labels     = [];
    frame_times     = [];
    EAR_log         = [];
    PERCLOS_log     = [];
    blink_rate_log  = [];
    head_pitch_log  = [];
    score_log       = [];

    frame_idx = 0;
    t_start   = tic;

    fprintf('[EVAL] Processing frames...\n');
    progress_step = max(1, round(total_frames / 20));

    %% --- Main processing loop ---
    while hasFrame(vReader)

        frame     = readFrame(vReader);
        frame_idx = frame_idx + 1;
        t_frame   = (frame_idx - 1) / vReader.FrameRate;

        if mod(frame_idx, progress_step) == 0
            pct = frame_idx / total_frames * 100;
            fprintf('  [%5.1f%%] Frame %d/%d  t=%.1fs\n', ...
                    pct, frame_idx, total_frames, t_frame);
        end

        %% Preprocessing
        frame_proc = preprocess_frame(frame);

        %% Face detection
        face_bbox = step(faceDetector, frame_proc);
        if isempty(face_bbox)
            pred_scores(end+1)    = state.score_smooth; %#ok<AGROW>
            pred_labels(end+1)    = double(state.score_smooth >= cfg.alert_mild_thresh); %#ok<AGROW>
            frame_times(end+1)    = t_frame; %#ok<AGROW>
            score_log(end+1)      = state.score_smooth; %#ok<AGROW>
            EAR_log(end+1)        = 0; %#ok<AGROW>
            PERCLOS_log(end+1)    = compute_PERCLOS(state.EAR_buffer, cfg.EAR_closed_thresh); %#ok<AGROW>
            blink_rate_log(end+1) = 0; %#ok<AGROW>
            head_pitch_log(end+1) = 0; %#ok<AGROW>
            continue;
        end

        if size(face_bbox,1) > 1
            areas = face_bbox(:,3).*face_bbox(:,4);
            [~,idx] = max(areas);
            face_bbox = face_bbox(idx,:);
        end

        %% Feature extraction
        feats = struct();
        try
            lm  = detectFacialLandmarks(frame_proc, face_bbox, 'ModelType', 'Tree68');
            pts = lm.Positions;
            feats.EAR_left  = compute_EAR(pts(37:42,:));
            feats.EAR_right = compute_EAR(pts(43:48,:));
            feats.EAR       = (feats.EAR_left + feats.EAR_right) / 2;
            feats.MAR       = compute_MAR(pts(49:68,:));
            feats.head      = estimate_head_pose(pts, frame_proc);
        catch
            [eye_pts, ok] = fallback_landmark_detection(frame_proc, face_bbox, ...
                leftEyeDetector, rightEyeDetector);
            feats.EAR  = ok ? estimate_EAR_from_eyes(eye_pts, frame_proc) : 0.30;
            feats.EAR_left  = feats.EAR;
            feats.EAR_right = feats.EAR;
            feats.MAR  = 0.30;
            feats.head = struct('pitch', 0, 'yaw', 0, 'roll', 0);
        end

        %% Temporal updates
        state.EAR_buffer(state.EAR_buf_idx) = feats.EAR;
        state.EAR_buf_idx = mod(state.EAR_buf_idx, buf_size) + 1;

        [state, ~] = detect_blink(state, feats.EAR, cfg);
        feats.blink_rate = compute_blink_rate(state.blink_timestamps, cfg);
        feats.PERCLOS    = compute_PERCLOS(state.EAR_buffer, cfg.EAR_closed_thresh);

        if feats.MAR > cfg.MAR_yawn_thresh && ~state.in_yawn
            state.yawn_count = state.yawn_count + 1;
            state.in_yawn    = true;
        elseif feats.MAR <= cfg.MAR_yawn_thresh
            state.in_yawn    = false;
        end

        state.head_pitch_hist(state.head_hist_idx) = feats.head.pitch;
        state.head_hist_idx = mod(state.head_hist_idx, 30) + 1;
        feats.head_pitch_avg = mean(abs(state.head_pitch_hist));
        feats.head_yaw_avg   = mean(abs(state.head_yaw_hist));

        %% Fusion
        [state.drowsiness_score, ~] = fuse_drowsiness_score(feats, state, cfg, calib);
        state.score_smooth = cfg.score_smooth_alpha * state.drowsiness_score + ...
                             (1 - cfg.score_smooth_alpha) * state.score_smooth;

        %% Log
        pred_label = double(state.score_smooth >= cfg.alert_mild_thresh);
        pred_scores(end+1)    = state.score_smooth; %#ok<AGROW>
        pred_labels(end+1)    = pred_label; %#ok<AGROW>
        frame_times(end+1)    = t_frame; %#ok<AGROW>
        EAR_log(end+1)        = feats.EAR; %#ok<AGROW>
        PERCLOS_log(end+1)    = feats.PERCLOS; %#ok<AGROW>
        blink_rate_log(end+1) = feats.blink_rate; %#ok<AGROW>
        head_pitch_log(end+1) = feats.head.pitch; %#ok<AGROW>
        score_log(end+1)      = state.score_smooth; %#ok<AGROW>

    end

    t_eval = toc(t_start);
    fprintf('\n[EVAL] Processing complete in %.1fs\n\n', t_eval);

    %% --- Compute metrics (if ground truth available) ---
    if nargin >= 2 && ~isempty(labels)
        results = compute_metrics(pred_labels, pred_scores, frame_times, labels);
    else
        results = struct();
        results.pred_scores    = pred_scores;
        results.pred_labels    = pred_labels;
        results.frame_times    = frame_times;
        results.EAR_log        = EAR_log;
        results.PERCLOS_log    = PERCLOS_log;
        results.blink_rate_log = blink_rate_log;
        results.head_pitch_log = head_pitch_log;
    end

    %% --- Plot evaluation results ---
    plot_evaluation_results(results, frame_times, score_log, ...
                            EAR_log, PERCLOS_log, labels);

    fprintf('[EVAL] Done.\n');

end


% =========================================================================
%  COMPUTE_METRICS  (internal)
% =========================================================================
function results = compute_metrics(pred_labels, pred_scores, pred_times, labels)

    % Interpolate ground truth to prediction timestamps
    gt_interp = interp1(labels.timestamps, double(labels.labels), ...
                        pred_times, 'nearest', 'extrap');
    gt_interp = round(gt_interp);

    TP = sum( pred_labels == 1 & gt_interp == 1 );
    TN = sum( pred_labels == 0 & gt_interp == 0 );
    FP = sum( pred_labels == 1 & gt_interp == 0 );
    FN = sum( pred_labels == 0 & gt_interp == 1 );

    precision   = TP / max(TP + FP, 1);
    recall      = TP / max(TP + FN, 1);
    f1          = 2 * precision * recall / max(precision + recall, 1e-9);
    accuracy    = (TP + TN) / numel(gt_interp);
    specificity = TN / max(TN + FP, 1);

    % AUC-ROC
    [~, sort_idx] = sort(pred_scores, 'descend');
    gt_sorted = gt_interp(sort_idx);
    TPR = cumsum(gt_sorted)   / max(sum(gt_interp), 1);
    FPR = cumsum(~gt_sorted)  / max(sum(~gt_interp), 1);
    auc = trapz(FPR, TPR);

    results = struct();
    results.TP          = TP;
    results.TN          = TN;
    results.FP          = FP;
    results.FN          = FN;
    results.precision   = precision;
    results.recall      = recall;
    results.f1          = f1;
    results.accuracy    = accuracy;
    results.specificity = specificity;
    results.auc         = auc;
    results.TPR         = TPR;
    results.FPR         = FPR;
    results.pred_scores = pred_scores;
    results.pred_labels = pred_labels;
    results.gt_labels   = gt_interp;

    fprintf('=== EVALUATION RESULTS ===\n');
    fprintf('Accuracy:    %.2f%%\n', accuracy * 100);
    fprintf('Precision:   %.2f%%\n', precision * 100);
    fprintf('Recall:      %.2f%%\n', recall * 100);
    fprintf('F1-Score:    %.4f\n',   f1);
    fprintf('Specificity: %.2f%%\n', specificity * 100);
    fprintf('AUC-ROC:     %.4f\n',   auc);
    fprintf('TP=%d | TN=%d | FP=%d | FN=%d\n', TP, TN, FP, FN);
    fprintf('==========================\n\n');

end


% =========================================================================
%  PLOT_EVALUATION_RESULTS  (internal)
% =========================================================================
function plot_evaluation_results(results, frame_times, score_log, ...
                                 EAR_log, PERCLOS_log, labels)

    hFig = figure('Name', 'Evaluation Results', 'Position', [100 100 1200 700], ...
                  'Color', [0.08 0.08 0.08]);

    % Drowsiness score timeline
    ax1 = subplot(3,2,[1 2], 'Parent', hFig);
    plot(ax1, frame_times, score_log, 'Color', [0.3 0.7 1.0], 'LineWidth', 1.2);
    hold(ax1, 'on');
    yline(ax1, 0.35, '--', 'Color', 'yellow', 'Label', 'Mild threshold');
    yline(ax1, 0.65, '--', 'Color', 'red',    'Label', 'Critical threshold');

    if nargin >= 6 && ~isempty(labels)
        gt_plot = interp1(labels.timestamps, double(labels.labels), ...
                          frame_times, 'nearest', 'extrap');
        plot(ax1, frame_times, gt_plot * 0.5, 'Color', [1 0.5 0.2], ...
             'LineWidth', 1.5, 'DisplayName', 'Ground truth');
        legend(ax1, {'Score', 'Mild', 'Critical', 'GT'}, ...
               'TextColor', 'w', 'Color', [0.12 0.12 0.12]);
    end

    set(ax1, 'Color', [0.1 0.1 0.1], 'XColor', 'w', 'YColor', 'w');
    xlabel(ax1, 'Time (s)', 'Color', 'w');
    ylabel(ax1, 'Score', 'Color', 'w');
    title(ax1, 'Drowsiness Score Timeline', 'Color', 'w');
    ylim(ax1, [0 1]);

    % EAR timeline
    ax2 = subplot(3,2,3, 'Parent', hFig);
    plot(ax2, frame_times, EAR_log, 'Color', [0.2 0.9 0.4], 'LineWidth', 1);
    yline(ax2, 0.21, '--r', 'Label', 'Closed');
    set(ax2, 'Color', [0.1 0.1 0.1], 'XColor', 'w', 'YColor', 'w');
    title(ax2, 'Eye Aspect Ratio', 'Color', 'w');
    ylim(ax2, [0 0.5]);

    % PERCLOS timeline
    ax3 = subplot(3,2,4, 'Parent', hFig);
    plot(ax3, frame_times, PERCLOS_log * 100, 'Color', [1 0.6 0.2], 'LineWidth', 1);
    yline(ax3, 20, '--', 'Color', 'yellow', 'Label', 'Mild');
    yline(ax3, 40, '--r', 'Label', 'Critical');
    set(ax3, 'Color', [0.1 0.1 0.1], 'XColor', 'w', 'YColor', 'w');
    title(ax3, 'PERCLOS (%)', 'Color', 'w');
    ylim(ax3, [0 100]);

    % ROC Curve
    ax4 = subplot(3,2,5, 'Parent', hFig);
    if isfield(results, 'FPR') && isfield(results, 'TPR')
        plot(ax4, results.FPR, results.TPR, 'Color', [0.4 0.7 1.0], 'LineWidth', 2);
        hold(ax4, 'on');
        plot(ax4, [0 1], [0 1], '--', 'Color', [0.4 0.4 0.4]);
        text(ax4, 0.6, 0.2, sprintf('AUC = %.4f', results.auc), ...
             'Color', 'w', 'FontSize', 11);
        title(ax4, 'ROC Curve', 'Color', 'w');
        xlabel(ax4, 'FPR', 'Color', 'w');
        ylabel(ax4, 'TPR', 'Color', 'w');
    end
    set(ax4, 'Color', [0.1 0.1 0.1], 'XColor', 'w', 'YColor', 'w');

    % Confusion matrix heatmap
    ax5 = subplot(3,2,6, 'Parent', hFig);
    if isfield(results, 'TP')
        cm = [results.TN, results.FP; results.FN, results.TP];
        imagesc(ax5, cm);
        colormap(ax5, 'hot');
        axis(ax5, 'equal', 'tight');
        set(ax5, 'XTick', [1 2], 'XTickLabel', {'Pred Alert','Pred Drowsy'}, ...
                 'YTick', [1 2], 'YTickLabel', {'True Alert','True Drowsy'}, ...
                 'XColor', 'w', 'YColor', 'w');
        title(ax5, 'Confusion Matrix', 'Color', 'w');
        text(ax5, 1, 1, num2str(results.TN), 'HorizontalAlignment', 'center', ...
             'Color', 'w', 'FontSize', 14, 'FontWeight', 'bold');
        text(ax5, 2, 1, num2str(results.FP), 'HorizontalAlignment', 'center', ...
             'Color', 'w', 'FontSize', 14, 'FontWeight', 'bold');
        text(ax5, 1, 2, num2str(results.FN), 'HorizontalAlignment', 'center', ...
             'Color', 'w', 'FontSize', 14, 'FontWeight', 'bold');
        text(ax5, 2, 2, num2str(results.TP), 'HorizontalAlignment', 'center', ...
             'Color', 'w', 'FontSize', 14, 'FontWeight', 'bold');
    end

    set(hFig, 'Color', [0.08 0.08 0.08]);

end


% =========================================================================
%  GET_DEFAULT_CONFIG  (internal)
% =========================================================================
function cfg = get_default_config()

    cfg = struct();
    cfg.EAR_closed_thresh   = 0.21;
    cfg.MAR_yawn_thresh     = 0.65;
    cfg.PERCLOS_mild        = 0.20;
    cfg.PERCLOS_critical    = 0.40;
    cfg.blink_rate_low      = 8;
    cfg.blink_rate_high     = 20;
    cfg.head_pitch_thresh   = 15;
    cfg.head_yaw_thresh     = 25;
    cfg.PERCLOS_window_sec  = 60;
    cfg.blink_window_sec    = 60;
    cfg.score_smooth_alpha  = 0.30;
    cfg.alert_mild_thresh   = 0.35;
    cfg.alert_critical_thresh = 0.65;
    cfg.fps_target          = 15;
    cfg.w_EAR     = 0.30;
    cfg.w_PERCLOS = 0.30;
    cfg.w_head    = 0.20;
    cfg.w_blink   = 0.10;
    cfg.w_yawn    = 0.10;

end
