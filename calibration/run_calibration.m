% =========================================================================
%  RUN_CALIBRATION.m
%  Learns per-driver baseline features during a calibration phase.
%  Returns a calibration struct used to adapt detection thresholds.
% =========================================================================

function calib = run_calibration(cam, faceDetector, cfg)

    calib = struct();
    duration   = cfg.calib_duration_sec;
    target_fps = cfg.fps_target;
    n_frames   = duration * target_fps;

    % Storage for calibration samples
    EAR_samples     = [];
    blink_times     = [];
    pitch_samples   = [];
    yaw_samples     = [];

    % Setup calibration figure
    hCalib = figure('Name', 'Calibration', 'NumberTitle', 'off', ...
                    'Position', [200 200 640 520], ...
                    'Color', [0.1 0.1 0.1], ...
                    'MenuBar', 'none', 'ToolBar', 'none');
    hAx = axes(hCalib, 'Position', [0.01 0.15 0.98 0.83]);
    axis(hAx, 'off');
    hImg = imshow(zeros(480, 640, 3, 'uint8'), 'Parent', hAx);

    hProg = uicontrol(hCalib, 'Style', 'text', ...
        'Position', [10 5 620 30], ...
        'BackgroundColor', [0.1 0.1 0.1], ...
        'ForegroundColor', [0.2 0.9 0.4], ...
        'FontSize', 13, 'FontWeight', 'bold', ...
        'String', 'Calibrating... Look at the camera naturally.');

    leftEyeDetector  = vision.CascadeObjectDetector('LeftEye',  'MergeThreshold', 3);
    rightEyeDetector = vision.CascadeObjectDetector('RightEye', 'MergeThreshold', 3);

    last_EAR   = 0.35;
    in_blink   = false;
    t_start    = tic;
    frame_idx  = 0;

    fprintf('[CALIB] ');

    while toc(t_start) < duration && ishandle(hCalib)

        frame_idx = frame_idx + 1;
        elapsed   = toc(t_start);
        pct       = elapsed / duration;

        try
            frame = snapshot(cam);
        catch
            continue;
        end

        frame_proc = preprocess_frame(frame);

        % Display progress overlay
        frame_disp = frame;
        bar_w = round(pct * 620);
        frame_disp(470:480, 10:10+bar_w, 1) = 80;
        frame_disp(470:480, 10:10+bar_w, 2) = 200;
        frame_disp(470:480, 10:10+bar_w, 3) = 120;

        time_str = sprintf('Calibrating: %ds / %ds', round(elapsed), duration);
        frame_disp = insertText(frame_disp, [10 10], time_str, ...
            'FontSize', 18, 'BoxColor', 'black', 'TextColor', 'green');

        set(hImg, 'CData', frame_disp);
        drawnow limitrate;

        % Face detection
        face_bbox = step(faceDetector, frame_proc);
        if isempty(face_bbox), continue; end

        if size(face_bbox,1) > 1
            areas = face_bbox(:,3).*face_bbox(:,4);
            [~,idx] = max(areas);
            face_bbox = face_bbox(idx,:);
        end

        % Landmark detection
        try
            lm  = detectFacialLandmarks(frame_proc, face_bbox, 'ModelType', 'Tree68');
            pts = lm.Positions;
            EAR_left  = compute_EAR(pts(37:42,:));
            EAR_right = compute_EAR(pts(43:48,:));
            EAR_val   = (EAR_left + EAR_right) / 2;
            head      = estimate_head_pose(pts, frame_proc);
            pitch_samples(end+1) = head.pitch; %#ok<AGROW>
            yaw_samples(end+1)   = head.yaw;   %#ok<AGROW>
        catch
            [eye_pts, ok] = fallback_landmark_detection(frame_proc, face_bbox, ...
                leftEyeDetector, rightEyeDetector);
            if ~ok, continue; end
            EAR_val = estimate_EAR_from_eyes(eye_pts, frame_proc);
        end

        EAR_samples(end+1) = EAR_val; %#ok<AGROW>

        % Detect blinks during calibration
        if EAR_val < 0.21 && ~in_blink
            in_blink = true;
        elseif EAR_val >= 0.23 && in_blink
            in_blink = false;
            blink_times(end+1) = elapsed; %#ok<AGROW>
        end

        last_EAR = EAR_val;

        % Progress dots
        if mod(frame_idx, 15) == 0
            fprintf('.');
        end
    end

    fprintf(' done\n');
    if ishandle(hCalib), close(hCalib); end

    % --- Compute calibration statistics ---

    if isempty(EAR_samples)
        warning('[CALIB] No EAR samples collected. Using defaults.');
        calib.baseline_EAR        = 0.30;
        calib.EAR_std             = 0.03;
        calib.baseline_blink_rate = 15;
        calib.head_pitch_ref      = 0;
        calib.head_yaw_ref        = 0;
        return;
    end

    % Trim outliers (bottom 5% — closed frames — and top 5%)
    EAR_sorted = sort(EAR_samples);
    trim_lo    = round(0.05 * numel(EAR_sorted));
    trim_hi    = round(0.95 * numel(EAR_sorted));
    EAR_trim   = EAR_sorted(max(1,trim_lo):min(end,trim_hi));

    calib.baseline_EAR  = mean(EAR_trim);
    calib.EAR_std       = std(EAR_trim);
    calib.EAR_all       = EAR_samples;

    % Blink rate
    if numel(blink_times) >= 2
        calib.baseline_blink_rate = numel(blink_times) / (duration / 60);
    else
        calib.baseline_blink_rate = 15;  % default
    end

    % Head pose reference
    if ~isempty(pitch_samples)
        calib.head_pitch_ref = median(pitch_samples);
        calib.head_yaw_ref   = median(yaw_samples);
    else
        calib.head_pitch_ref = 0;
        calib.head_yaw_ref   = 0;
    end

    % Sanity clamp
    calib.baseline_EAR        = max(0.18, min(0.45, calib.baseline_EAR));
    calib.baseline_blink_rate = max(5, min(30, calib.baseline_blink_rate));

end
