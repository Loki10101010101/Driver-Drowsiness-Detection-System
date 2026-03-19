function [eye_pts, success] = fallback_landmark_detection( ...
        frame_proc, face_bbox, leftEyeDetector, rightEyeDetector)
% FALLBACK_LANDMARK_DETECTION
%   Used when 68-point detectFacialLandmarks is unavailable.
%   Uses cascade eye detectors inside the face bounding box.
%
%   Returns:
%     eye_pts : Nx4 array of eye bounding boxes [x y w h]
%     success : true if at least one eye was detected

    success = false;
    eye_pts = [];

    try
        % Clamp face crop to image bounds
        x1 = max(1, face_bbox(1));
        y1 = max(1, face_bbox(2));
        x2 = min(size(frame_proc,2), face_bbox(1) + face_bbox(3));
        y2 = min(size(frame_proc,1), face_bbox(2) + face_bbox(4));

        if x2 <= x1 || y2 <= y1
            return;
        end

        face_crop = frame_proc(y1:y2, x1:x2);

        % Detect left and right eyes inside face crop
        left_boxes  = step(leftEyeDetector,  face_crop);
        right_boxes = step(rightEyeDetector, face_crop);

        all_eyes = [left_boxes; right_boxes];

        if ~isempty(all_eyes)
            % Translate coordinates back to full frame
            all_eyes(:,1) = all_eyes(:,1) + x1 - 1;
            all_eyes(:,2) = all_eyes(:,2) + y1 - 1;
            eye_pts = all_eyes;
            success = true;
        end

    catch
        success = false;
    end

end
