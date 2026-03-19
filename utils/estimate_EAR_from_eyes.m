function EAR = estimate_EAR_from_eyes(eye_pts, frame)
% ESTIMATE_EAR_FROM_EYES
%   Fallback EAR estimation using eye bounding box aspect ratios.
%   Used when full 68-point landmarks are not available.
%
%   eye_pts : Nx4 array of [x y w h] bounding boxes for detected eyes
%   Returns approximate EAR value

    if isempty(eye_pts) || size(eye_pts,1) < 1
        EAR = 0.30;
        return;
    end

    % Height/width ratio of eye region as EAR proxy
    ratios = eye_pts(:,4) ./ max(eye_pts(:,3), 1);
    EAR    = mean(ratios) * 0.8;
    EAR    = max(0.0, min(0.5, EAR));

end
