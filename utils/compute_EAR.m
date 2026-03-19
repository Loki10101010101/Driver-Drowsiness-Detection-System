function EAR = compute_EAR(eye_pts)
% COMPUTE_EAR  Eye Aspect Ratio from 6 landmark points
%   eye_pts : 6x2 array of [x y] for one eye
%   Returns EAR value in range [0, 0.5]

    if size(eye_pts,1) < 6
        EAR = 0.30;
        return;
    end

    p1 = eye_pts(1,:);
    p2 = eye_pts(2,:);
    p3 = eye_pts(3,:);
    p4 = eye_pts(4,:);
    p5 = eye_pts(5,:);
    p6 = eye_pts(6,:);

    A = norm(p2 - p6);
    B = norm(p3 - p5);
    C = norm(p1 - p4);

    if C < 1e-6
        EAR = 0.30;
        return;
    end

    EAR = (A + B) / (2.0 * C);
    EAR = max(0.0, min(0.5, EAR));

end
