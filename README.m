% =========================================================================
%  README - Driver Drowsiness Detection System
%  MATLAB Implementation
% =========================================================================

QUICK START
-----------
1. Open MATLAB R2022b or later
2. Navigate to this folder
3. Run: setup
4. Run: main_drowsiness_detection
5. Press Q to quit

FILES & STRUCTURE
-----------------
drowsiness_detection/
│
├── setup.m                          ← Run first (adds paths)
├── main_drowsiness_detection.m      ← Main real-time system entry point
├── evaluate_on_dataset.m            ← Offline evaluation on video files
│
├── calibration/
│   └── run_calibration.m            ← Per-driver adaptive calibration
│
├── utils/
│   ├── preprocess_frame.m           ← Lighting-invariant preprocessing
│   ├── feature_extraction.m         ← compute_EAR, compute_MAR,
│   │                                    compute_PERCLOS, detect_blink,
│   │                                    compute_blink_rate,
│   │                                    estimate_EAR_from_eyes,
│   │                                    fallback_landmark_detection
│   ├── estimate_head_pose.m         ← Head pose from 68-pt landmarks
│   └── fuse_drowsiness_score.m      ← Multi-modal weighted fusion engine
│
├── alerts/
│   └── trigger_alerts.m             ← Graduated 3-level alert system
│
└── dashboard/
    └── create_dashboard.m           ← Real-time visualization panel
                                         (also contains update_dashboard)

SYSTEM FEATURES
---------------
[1] ADAPTIVE CALIBRATION (30s)
    Learns each driver's personal eye geometry, blink rate, and head
    position. Thresholds are automatically adjusted per-driver.

[2] MULTI-MODAL FEATURE FUSION
    Feature        Weight  Description
    ─────────────────────────────────────────────────────────
    EAR            30%     Eye Aspect Ratio (current frame)
    PERCLOS        30%     % eye closure over 60s window
    Head Pose      20%     Pitch (nod) + yaw (turn)
    Blink Rate     10%     Blinks/min (low = drowsy)
    Mouth/Yawn     10%     Mouth Aspect Ratio

[3] LIGHTING-INVARIANT PREPROCESSING
    - CLAHE (Contrast Limited Adaptive Histogram Equalization)
    - Gamma correction for dark/bright environments
    - Gaussian noise reduction

[4] 3-LEVEL GRADUATED ALERT
    Level 0  Score <0.35  ALERT      No action
    Level 1  Score 0.35+  MILD       Audio tone 440Hz + yellow flash
    Level 2  Score 0.65+  CRITICAL   Alarm 880Hz + red flash
                                     + emergency brake pre-charge signal

[5] 68-POINT FACIAL LANDMARKS
    Uses MATLAB's detectFacialLandmarks() (R2022b+) for precise EAR/MAR.
    Falls back to cascade eye detectors on older MATLAB versions.

[6] OFFLINE EVALUATION
    evaluate_on_dataset('video.avi', labels)
    Produces: Accuracy, Precision, Recall, F1, AUC-ROC, confusion matrix.
    Compatible with NTHU-DDD and YawDD datasets.

REQUIREMENTS
------------
- MATLAB R2022b+ (R2021a minimum for most features)
- Computer Vision Toolbox
- Image Processing Toolbox
- Audio Toolbox
- Image Acquisition Toolbox (for webcam)
- Webcam (720p or higher recommended, IR preferred for night driving)

CONFIGURATION
-------------
Edit cfg struct in main_drowsiness_detection.m to tune:
  cfg.EAR_closed_thresh   - Default 0.21 (lower = more sensitive)
  cfg.PERCLOS_critical    - Default 0.40 (40% closure = critical)
  cfg.calib_duration_sec  - Default 30 (seconds for calibration)
  cfg.fps_target          - Default 15 (frames per second target)
  cfg.w_EAR, cfg.w_PERCLOS, ...  - Feature fusion weights (sum=1.0)

DATASET EVALUATION
------------------
Compatible datasets:
  - NTHU-DDD: https://cv.cs.nthu.edu.tw/php/callforpaper/datasets/DDD/
  - YawDD:    https://ieee-dataport.org/open-access/yawdd-dataset

Label format expected:
  labels.timestamps = [0.0, 0.5, 1.0, ...];  % seconds
  labels.labels     = [0, 0, 1, 1, ...];      % 0=alert, 1=drowsy

CITATION / REFERENCES
----------------------
EAR method:
  Soukupová & Čech, "Real-time eye blink detection using facial landmarks,"
  Computer Vision Winter Workshop, 2016.

PERCLOS:
  Wierwille & Ellsworth, "Evaluation of driver drowsiness by trained raters,"
  Accident Analysis & Prevention, 1994.

Head Pose PnP:
  Lepetit, Moreno-Noguer & Fua, "EPnP: An accurate O(n) solution to the
  PnP problem," IJCV, 2009.
