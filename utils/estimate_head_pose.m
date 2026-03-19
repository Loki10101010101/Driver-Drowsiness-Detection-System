function pose = estimate_head_pose(pts, frame)
% ESTIMATE_HEAD_POSE  Head pose from 68 facial landmarks
%   Uses simplified PnP solution to estimate pitch, yaw, roll
%
%   Returns:
%     pose.pitch - Nodding angle (deg). Positive = head down
%     pose.yaw   - Left-right turn (deg). Positive = turned right
%     pose.roll  - Tilt (deg). Positive = tilted right

    pose = struct('pitch', 0, 'yaw', 0, 'roll', 0);

    if size(pts,1) < 68
        return;
    end

    [img_h, img_w] = size(frame);

    % 3D reference face model (canonical, mm scale)
    model_3d = [
         0.0,    0.0,    0.0;    % Nose tip        (pt 31)
         0.0,  -63.6,  -12.5;   % Chin             (pt 9)
       -43.3,   32.7,  -26.0;   % Left eye corner  (pt 37)
        43.3,   32.7,  -26.0;   % Right eye corner (pt 46)
       -28.9,  -28.9,  -24.1;   % Left mouth       (pt 49)
        28.9,  -28.9,  -24.1;   % Right mouth      (pt 55)
    ];

    % Corresponding 2D image points
    pts_2d = [
        pts(31,:);
        pts(9, :);
        pts(37,:);
        pts(46,:);
        pts(49,:);
        pts(55,:);
    ];

    % Camera intrinsic matrix (pinhole approximation)
    focal_length = img_w;
    cam_matrix   = [focal_length  0           img_w/2;
                    0             focal_length img_h/2;
                    0             0            1      ];

    try
        [rvec, ~] = solvePnP_DLT(model_3d, pts_2d, cam_matrix);
        R         = rodrigues_rotation(rvec);

        pitch = atan2d(R(3,2), R(3,3));
        yaw   = atan2d(-R(3,1), sqrt(R(3,2)^2 + R(3,3)^2));
        roll  = atan2d(R(2,1), R(1,1));

        pose.pitch = pitch;
        pose.yaw   = yaw;
        pose.roll  = roll;

    catch
        pose = estimate_pose_geometric(pts, img_w, img_h);
    end

    % Clamp to physiologically plausible range
    pose.pitch = max(-60, min(60, pose.pitch));
    pose.yaw   = max(-80, min(80, pose.yaw));
    pose.roll  = max(-45, min(45, pose.roll));

end


% =========================================================================
function [rvec, tvec] = solvePnP_DLT(pts3d, pts2d, K)

    n = size(pts3d, 1);
    A = zeros(2*n, 12);

    for i = 1:n
        X = pts3d(i,1); Y = pts3d(i,2); Z = pts3d(i,3);
        u = pts2d(i,1); v = pts2d(i,2);
        A(2*i-1,:) = [X Y Z 1  0 0 0 0  -u*X -u*Y -u*Z -u];
        A(2*i,  :) = [0 0 0 0  X Y Z 1  -v*X -v*Y -v*Z -v];
    end

    [~,~,V] = svd(A);
    P_vec   = V(:,end);
    P       = reshape(P_vec, 4, 3)';
    M       = K \ P(:,1:3);

    r1 = M(:,1)/norm(M(:,1));
    r2 = M(:,2)/norm(M(:,2));
    r3 = cross(r1,r2);

    R_est = [r1, r2, r3];
    [U,~,Vt] = svd(R_est);
    R_est = U * diag([1 1 det(U*Vt')]) * Vt';

    t_est = (K \ P(:,4)) / norm(M(:,1));

    theta = acos(max(-1, min(1, (trace(R_est)-1)/2)));
    if abs(theta) < 1e-6
        rvec = [0;0;0];
    else
        rvec = (theta/(2*sin(theta))) * ...
               [R_est(3,2)-R_est(2,3);
                R_est(1,3)-R_est(3,1);
                R_est(2,1)-R_est(1,2)];
    end
    tvec = t_est;

end


% =========================================================================
function R = rodrigues_rotation(rvec)

    theta = norm(rvec);
    if theta < 1e-9
        R = eye(3); return;
    end

    k      = rvec / theta;
    K_skew = [ 0    -k(3)  k(2);
               k(3)  0    -k(1);
              -k(2)  k(1)  0   ];

    R = eye(3) + sin(theta)*K_skew + (1-cos(theta))*(K_skew*K_skew);

end


% =========================================================================
function pose = estimate_pose_geometric(pts, img_w, img_h)

    pose = struct('pitch',0,'yaw',0,'roll',0);

    left_eye_center  = mean(pts(37:42,:),1);
    right_eye_center = mean(pts(43:48,:),1);
    nose             = pts(34,:);
    chin             = pts(9, :);

    face_center_x = (left_eye_center(1)+right_eye_center(1))/2;
    pose.yaw      = (face_center_x - img_w/2) / (img_w/2) * 30;

    if norm(chin-nose) > 1e-6
        direction  = chin - nose;
        pose.pitch = atan2d(direction(2), abs(direction(1))) - 90;
    end

    eye_dx = right_eye_center(1) - left_eye_center(1);
    eye_dy = right_eye_center(2) - left_eye_center(2);
    if abs(eye_dx) > 1e-6
        pose.roll = atan2d(eye_dy, eye_dx);
    end

end
