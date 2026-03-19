% =========================================================================
%  DRIVER DROWSINESS DETECTION SYSTEM - MAIN SCRIPT
%  Multi-modal, adaptive, real-time drowsiness detection using MATLAB
%
%  Features:
%   - Adaptive per-driver baseline calibration
%   - Multi-modal feature fusion (eyes, head pose, mouth)
%   - Lighting-invariant preprocessing
%   - 3-level graduated alert system
%   - Real-time dashboard visualization
%
%  Requirements:
%   - MATLAB R2022b or later
%   - Computer Vision Toolbox
%   - Image Processing Toolbox
%   - Audio Toolbox (for alerts)
%   - Webcam support (Image Acquisition Toolbox or webcam())
%
%  Usage: Run this script. Press 'Q' to quit.
% =========================================================================

clc; clear; close all;

fprintf('========================================\n');
fprintf('  Driver Drowsiness Detection System\n');
fprintf('========================================\n\n');

%% -------------------------------------------------------------------------
%  GLOBAL SYSTEM CONFIGURATION
% -------------------------------------------------------------------------
cfg = struct();

% Camera
cfg.cam_index       = 1;          % Webcam index
cfg.frame_width     = 640;
cfg.frame_height    = 480;
cfg.fps_target      = 15;

% Feature thresholds (will be adapted per driver)
cfg.EAR_closed_thresh   = 0.21;   % Below this = eye closed
cfg.MAR_yawn_thresh     = 0.65;   % Mouth Aspect Ratio for yawn
cfg.PERCLOS_mild        = 0.20;   % 20% closed = mild drowsy
cfg.PERCLOS_critical    = 0.40;   % 40% closed = critical
cfg.blink_rate_low      = 8;      % Blinks/min below this = drowsy
cfg.blink_rate_high     = 20;     % Normal range upper bound
cfg.head_pitch_thresh   = 15;     % Degrees nodding = drowsy
cfg.head_yaw_thresh     = 25;     % Degrees turning = distracted

% Temporal windows
cfg.PERCLOS_window_sec  = 60;     % PERCLOS computed over 60s rolling window
cfg.blink_window_sec    = 60;     % Blink rate computed over 60s
cfg.score_smooth_alpha  = 0.3;    % EMA smoothing factor for drowsiness score

% Alert thresholds (score 0-1)
cfg.alert_mild_thresh     = 0.35;
cfg.alert_critical_thresh = 0.65;

% Calibration
cfg.calib_duration_sec  = 30;     % Calibration phase duration

% Fusion weights (must sum to 1.0)
cfg.w_EAR       = 0.30;
cfg.w_PERCLOS   = 0.30;
cfg.w_head      = 0.20;
cfg.w_blink     = 0.10;
cfg.w_yawn      = 0.10;

%% -------------------------------------------------------------------------
%  INITIALIZE DETECTORS
% -------------------------------------------------------------------------
fprintf('[INFO] Initializing face and landmark detectors...\n');

try
    detector_models = {'FrontalFaceCART', 'FrontalFaceLBP', 'FrontalFace'};
faceDetector = [];
for m = 1:numel(detector_models)
    try
        faceDetector = vision.CascadeObjectDetector(detector_models{m}, ...
            'MinSize', [80 80], ...
            'MergeThreshold', 4, ...
            'ScaleFactor', 1.1);
        fprintf('[INFO] Face detector ready: %s\n', detector_models{m});
        break;
    catch
        continue;
    end
end
if isempty(faceDetector)
    faceDetector = vision.CascadeObjectDetector();
    fprintf('[INFO] Using default face detector.\n');
end
catch ME
    error('Face detector init failed: %s', ME.message);
end

% Eye detector as fallback for landmark-less modes
leftEyeDetector  = vision.CascadeObjectDetector('LeftEye',  'MergeThreshold', 3);
rightEyeDetector = vision.CascadeObjectDetector('RightEye', 'MergeThreshold', 3);

%% -------------------------------------------------------------------------
%  INITIALIZE WEBCAM
% -------------------------------------------------------------------------
fprintf('[INFO] Opening webcam...\n');
try
    cam = webcam(cfg.cam_index);
    cam.Resolution = sprintf('%dx%d', cfg.frame_width, cfg.frame_height);
catch
    % Fallback: try first available camera
    cams = webcamlist();
    if isempty(cams)
        error('[ERROR] No webcam found. Please connect a camera.');
    end
    cam = webcam(1);
    fprintf('[WARN] Using camera: %s\n', cams{1});
end
fprintf('[INFO] Camera ready.\n\n');

%% -------------------------------------------------------------------------
%  DRIVER CALIBRATION PHASE
% -------------------------------------------------------------------------
fprintf('[INFO] Starting driver calibration (%ds)...\n', cfg.calib_duration_sec);
fprintf('       Please look at the camera naturally.\n\n');

calib = run_calibration(cam, faceDetector, cfg);

fprintf('[INFO] Calibration complete.\n');
fprintf('       Baseline EAR:    %.3f\n', calib.baseline_EAR);
fprintf('       Baseline blink:  %.1f bpm\n', calib.baseline_blink_rate);
fprintf('       Head pitch ref:  %.1f deg\n\n', calib.head_pitch_ref);

% Adapt thresholds from calibration
cfg.EAR_closed_thresh = calib.baseline_EAR * 0.75;
cfg.blink_rate_low    = max(4, calib.baseline_blink_rate * 0.50);

%% -------------------------------------------------------------------------
%  INITIALIZE STATE
% -------------------------------------------------------------------------
state = struct();
state.frame_count       = 0;
state.fps               = 0;
state.last_time         = tic;
state.drowsiness_score  = 0;   % 0=alert, 1=critical
state.alert_level       = 0;   % 0=none, 1=mild, 2=critical
state.alert_count       = 0;   % Times alerted this session

% Circular buffers for temporal features
buf_size = cfg.PERCLOS_window_sec * cfg.fps_target;
state.EAR_buffer        = ones(1, buf_size) * 0.35;
state.EAR_buf_idx       = 1;
state.blink_timestamps  = [];   % Timestamps of detected blinks
state.yawn_count        = 0;
state.last_blink_EAR    = 0.35;
state.in_blink          = false;
state.score_smooth      = 0;

% Head pose history
state.head_pitch_hist   = zeros(1, 30);
state.head_yaw_hist     = zeros(1, 30);
state.head_hist_idx     = 1;

% Alert cooldown
state.last_alert_time   = -inf;
state.alert_cooldown    = 5;    % seconds between repeated alerts

%% -------------------------------------------------------------------------
%  INITIALIZE REAL-TIME DASHBOARD
% -------------------------------------------------------------------------
hFig = create_dashboard();

%% -------------------------------------------------------------------------
%  MAIN DETECTION LOOP
% -------------------------------------------------------------------------
fprintf('[INFO] Detection running. Press Q in figure to quit.\n\n');

running = true;
set(hFig, 'KeyPressFcn', @(src,evt) handle_key(src, evt));
setappdata(hFig, 'running', true);

frame_timer = tic;

while ishandle(hFig) && getappdata(hFig, 'running')

    %% --- Capture frame ---
    try
        frame = snapshot(cam);
    catch
        fprintf('[WARN] Frame capture failed, retrying...\n');
        pause(0.05);
        continue;
    end

    state.frame_count = state.frame_count + 1;
    t_now = toc(state.last_time);

    %% --- Preprocessing ---
    frame_proc = preprocess_frame(frame);

    %% --- Face Detection ---
    face_bbox = step(faceDetector, frame_proc);

    if isempty(face_bbox)
        % No face detected
        state = handle_no_face(state, cfg);
        update_dashboard(hFig, frame, state, [], struct());
        continue;
    end

    % Use largest detected face
    if size(face_bbox, 1) > 1
        areas = face_bbox(:,3) .* face_bbox(:,4);
        [~, idx] = max(areas);
        face_bbox = face_bbox(idx, :);
    end

    %% --- Facial Landmark Detection ---
    try
        landmarks = detectFacialLandmarks(frame_proc, face_bbox, ...
            'ModelType', 'Tree68');
        pts = landmarks.Positions;   % 68x2 matrix
        use_landmarks = true;
    catch
        % Fallback to eye cascade detection
        [pts, use_landmarks] = fallback_landmark_detection( ...
            frame_proc, face_bbox, leftEyeDetector, rightEyeDetector);
    end

    %% --- Feature Extraction ---
    feats = struct();

    if use_landmarks && size(pts,1) >= 68
        % -- Eye Aspect Ratio (EAR) --
        feats.EAR_left  = compute_EAR(pts(37:42, :));
        feats.EAR_right = compute_EAR(pts(43:48, :));
        feats.EAR       = (feats.EAR_left + feats.EAR_right) / 2;

        % -- Mouth Aspect Ratio (MAR) for yawn --
        feats.MAR       = compute_MAR(pts(49:68, :));

        % -- Head Pose Estimation --
        feats.head      = estimate_head_pose(pts, frame_proc);

    else
        % Degraded mode with partial landmarks
        feats.EAR       = estimate_EAR_from_eyes(pts, frame_proc);
        feats.EAR_left  = feats.EAR;
        feats.EAR_right = feats.EAR;
        feats.MAR       = 0.3;     % Unknown
        feats.head      = struct('pitch', 0, 'yaw', 0, 'roll', 0);
    end

    %% --- Temporal Feature Updates ---
    % Update EAR circular buffer
    state.EAR_buffer(state.EAR_buf_idx) = feats.EAR;
    state.EAR_buf_idx = mod(state.EAR_buf_idx, buf_size) + 1;

    % Blink detection (EAR dip below threshold and recovery)
    [state, feats.blink_detected] = detect_blink(state, feats.EAR, cfg);

    % Blink rate (blinks per minute over rolling window)
    feats.blink_rate = compute_blink_rate(state.blink_timestamps, cfg);

    % PERCLOS (percentage of frames with EAR < threshold)
    feats.PERCLOS = compute_PERCLOS(state.EAR_buffer, cfg.EAR_closed_thresh);

    % Yawn detection
    if feats.MAR > cfg.MAR_yawn_thresh
        if ~isfield(state, 'in_yawn') || ~state.in_yawn
            state.yawn_count = state.yawn_count + 1;
            state.in_yawn = true;
        end
    else
        state.in_yawn = false;
    end

    % Head pose history update
    state.head_pitch_hist(state.head_hist_idx) = feats.head.pitch;
    state.head_yaw_hist(state.head_hist_idx)   = feats.head.yaw;
    state.head_hist_idx = mod(state.head_hist_idx, 30) + 1;
    feats.head_pitch_avg = mean(abs(state.head_pitch_hist));
    feats.head_yaw_avg   = mean(abs(state.head_yaw_hist));

    %% --- Multi-Modal Fusion ---
    [state.drowsiness_score, score_components] = ...
        fuse_drowsiness_score(feats, state, cfg, calib);

    % Exponential moving average smoothing
    state.score_smooth = cfg.score_smooth_alpha * state.drowsiness_score + ...
                         (1 - cfg.score_smooth_alpha) * state.score_smooth;

    %% --- Alert System ---
    state = trigger_alerts(state, state.score_smooth, cfg, hFig);

    %% --- FPS Computation ---
    elapsed = toc(frame_timer);
    frame_timer = tic;
    state.fps = 0.9 * state.fps + 0.1 * (1 / max(elapsed, 0.001));

    %% --- Dashboard Update ---
    update_dashboard(hFig, frame, state, face_bbox, feats, ...
                     score_components, pts, use_landmarks);

    %% --- Frame Rate Throttle ---
    pause(max(0, (1/cfg.fps_target) - toc(frame_timer)));

end

%% -------------------------------------------------------------------------
%  CLEANUP
% -------------------------------------------------------------------------
fprintf('\n[INFO] Shutting down...\n');
clear cam;
if ishandle(hFig), close(hFig); end
fprintf('[INFO] Session summary:\n');
fprintf('       Frames processed: %d\n', state.frame_count);
fprintf('       Total alerts:     %d\n', state.alert_count);
fprintf('[INFO] Done.\n');

% =========================================================================
%  LOCAL CALLBACK
% =========================================================================
function handle_key(src, evt)
    if strcmpi(evt.Key, 'q')
        setappdata(src, 'running', false);
    end
end
