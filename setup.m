% =========================================================================
%  SETUP.m
%  Run this once to add all system paths to MATLAB's search path.
%  Then run main_drowsiness_detection.m to start the system.
%
%  Usage:
%    >> setup
%    >> main_drowsiness_detection
% =========================================================================

clc;
fprintf('Setting up Driver Drowsiness Detection System...\n\n');

% Get the directory of this setup file
root_dir = fileparts(mfilename('fullpath'));

% Add all subdirectories to path
addpath(root_dir);
addpath(fullfile(root_dir, 'utils'));
addpath(fullfile(root_dir, 'alerts'));
addpath(fullfile(root_dir, 'calibration'));
addpath(fullfile(root_dir, 'dashboard'));

% Verify toolboxes
required_toolboxes = {
    'Computer Vision Toolbox',       'vision.CascadeObjectDetector';
    'Image Processing Toolbox',      'adapthisteq';
    'Audio Toolbox',                 'audioplayer';
};

fprintf('Checking required toolboxes:\n');
all_ok = true;
for i = 1:size(required_toolboxes, 1)
    tb_name = required_toolboxes{i, 1};
    test_fn = required_toolboxes{i, 2};
    try
        exist(test_fn, 'builtin') || exist(test_fn, 'file');
        fprintf('  [OK] %s\n', tb_name);
    catch
        fprintf('  [MISSING] %s\n', tb_name);
        all_ok = false;
    end
end

% Check webcam
fprintf('\nChecking webcam availability:\n');
try
    cam_list = webcamlist();
    if isempty(cam_list)
        fprintf('  [WARN] No webcams detected.\n');
    else
        fprintf('  [OK] Found %d camera(s):\n', numel(cam_list));
        for i = 1:numel(cam_list)
            fprintf('       %d: %s\n', i, cam_list{i});
        end
    end
catch
    fprintf('  [WARN] webcam() not available. Check Image Acquisition Toolbox.\n');
end

fprintf('\n');
if all_ok
    fprintf('Setup complete. Run: main_drowsiness_detection\n');
    fprintf('For offline eval: evaluate_on_dataset(''video.mp4'')\n\n');
else
    fprintf('[WARN] Some toolboxes may be missing. System may run in degraded mode.\n\n');
end

% Save path for future sessions (optional)
% savepath;
