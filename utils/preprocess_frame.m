function frame_proc = preprocess_frame(frame)
% PREPROCESS_FRAME  Lighting-invariant preprocessing pipeline
%   Handles: grayscale conversion, gamma correction,
%            CLAHE enhancement, Gaussian noise reduction
%
%   Input  : frame      - RGB uint8 image from webcam
%   Output : frame_proc - Preprocessed grayscale uint8 image

    % Convert to grayscale
    if size(frame, 3) == 3
        gray = rgb2gray(frame);
    else
        gray = frame;
    end

    % Estimate ambient brightness
    mean_lum = mean(gray(:));

    % Gamma correction for dark frames (night / tunnel driving)
    if mean_lum < 80
        % Dark environment - brighten
        gamma = 0.6;
        gray  = imadjust(gray, [], [], gamma);
    elseif mean_lum > 200
        % Overexposed / bright sunlight - compress highlights
        gray = imadjust(gray, [0.1 0.9], []);
    end

    % CLAHE - Contrast Limited Adaptive Histogram Equalization
    % Improves local contrast without over-amplifying noise
    gray = adapthisteq(gray, ...
        'ClipLimit',    0.02, ...
        'NumTiles',     [8 8], ...
        'Distribution', 'rayleigh');

    % Mild Gaussian smoothing to reduce sensor noise
    gray = imgaussfilt(gray, 0.8);

    frame_proc = gray;

end
