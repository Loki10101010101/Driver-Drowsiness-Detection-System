function MAR = compute_MAR(mouth_pts)
% COMPUTE_MAR  Mouth Aspect Ratio for yawn detection
%   mouth_pts : 20x2 array (landmarks 49-68 from 68-point model)
%   Returns MAR value in range [0, 1.5]

    if size(mouth_pts,1) < 20
        MAR = 0.30;
        return;
    end

    p1 = mouth_pts(1,:);   % left corner
    p7 = mouth_pts(7,:);   % right corner

    % Vertical distances between top and bottom lip
    A = norm(mouth_pts(3,:)  - mouth_pts(9,:));
    B = norm(mouth_pts(4,:)  - mouth_pts(10,:));
    C = norm(mouth_pts(5,:)  - mouth_pts(11,:));

    % Horizontal mouth width
    D = norm(p1 - p7);

    if D < 1e-6
        MAR = 0.30;
        return;
    end

    MAR = (A + B + C) / (3.0 * D);
    MAR = max(0.0, min(1.5, MAR));

end
