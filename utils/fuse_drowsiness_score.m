function [score, components] = fuse_drowsiness_score(feats, state, cfg, calib)
% FUSE_DROWSINESS_SCORE  Multi-modal weighted fusion engine
%   Combines EAR, PERCLOS, head pose, blink rate and yawn
%   into a single drowsiness score in [0, 1]
%
%   0.0 = fully alert
%   0.5 = moderately drowsy (mild alert)
%   1.0 = critically drowsy (emergency alert)

    components = struct();

    % ------------------------------------------------------------------
    % 1. EAR Score
    % ------------------------------------------------------------------
    EAR_normal = calib.baseline_EAR;
    EAR_closed = cfg.EAR_closed_thresh;

    if feats.EAR >= EAR_normal
        s_EAR = 0.0;
    elseif feats.EAR <= EAR_closed
        s_EAR = 1.0;
    else
        s_EAR = (EAR_normal - feats.EAR) / (EAR_normal - EAR_closed);
    end
    s_EAR = max(0, min(1, s_EAR));
    components.EAR = s_EAR;

    % ------------------------------------------------------------------
    % 2. PERCLOS Score
    % ------------------------------------------------------------------
    PERCLOS_normal = 0.05;
    PERCLOS_crit   = cfg.PERCLOS_critical;

    if feats.PERCLOS <= PERCLOS_normal
        s_PERCLOS = 0.0;
    elseif feats.PERCLOS >= PERCLOS_crit
        s_PERCLOS = 1.0;
    else
        s_PERCLOS = (feats.PERCLOS - PERCLOS_normal) / ...
                    (PERCLOS_crit - PERCLOS_normal);
    end
    s_PERCLOS = max(0, min(1, s_PERCLOS));
    components.PERCLOS = s_PERCLOS;

    % ------------------------------------------------------------------
    % 3. Head Pose Score
    % ------------------------------------------------------------------
    effective_pitch = abs(feats.head.pitch - calib.head_pitch_ref);
    effective_yaw   = abs(feats.head.yaw   - calib.head_yaw_ref);

    s_pitch = smoothstep(effective_pitch, ...
                         cfg.head_pitch_thresh, ...
                         cfg.head_pitch_thresh + 10);

    s_yaw   = smoothstep(effective_yaw, ...
                         cfg.head_yaw_thresh, ...
                         cfg.head_yaw_thresh + 15);

    s_head  = max(0, min(1, 0.70*s_pitch + 0.30*s_yaw));
    components.head = s_head;

    % ------------------------------------------------------------------
    % 4. Blink Rate Score
    % ------------------------------------------------------------------
    blink_lo = calib.baseline_blink_rate * 0.7;
    blink_hi = calib.baseline_blink_rate * 1.3;

    if feats.blink_rate >= blink_lo && feats.blink_rate <= blink_hi
        s_blink = 0.0;
    elseif feats.blink_rate < blink_lo
        min_blink = max(1, cfg.blink_rate_low);
        s_blink   = (blink_lo - feats.blink_rate) / max(blink_lo - min_blink, 1);
    else
        s_blink = min(0.4, (feats.blink_rate - blink_hi) / 20);
    end
    s_blink = max(0, min(1, s_blink));
    components.blink = s_blink;

    % ------------------------------------------------------------------
    % 5. Yawn Score
    % ------------------------------------------------------------------
    if feats.MAR >= cfg.MAR_yawn_thresh
        s_yawn = min(1.0, (feats.MAR - cfg.MAR_yawn_thresh) / 0.3);
    else
        s_yawn = 0.0;
    end
    s_yawn = max(0, min(1, s_yawn));
    components.yawn = s_yawn;

    % ------------------------------------------------------------------
    % 6. Weighted Fusion
    % ------------------------------------------------------------------
    w = [cfg.w_EAR, cfg.w_PERCLOS, cfg.w_head, cfg.w_blink, cfg.w_yawn];
    s = [s_EAR,    s_PERCLOS,     s_head,     s_blink,    s_yawn];

    score = dot(w, s);

    % ------------------------------------------------------------------
    % 7. Context-Aware Amplification
    %    If 3+ signals elevated simultaneously, boost confidence
    % ------------------------------------------------------------------
    n_elevated = sum(s > 0.4);
    if n_elevated >= 3
        score = score * 1.20;
    elseif n_elevated == 2
        score = score * 1.10;
    end

    score = max(0.0, min(1.0, score));
    components.raw   = score;
    components.all_s = s;
    components.all_w = w;

end


% =========================================================================
function val = smoothstep(x, lo, hi)
% Smooth threshold mapping [lo, hi] -> [0, 1]
    if x <= lo
        val = 0.0;
    elseif x >= hi
        val = 1.0;
    else
        t   = (x - lo) / (hi - lo);
        val = 3*t^2 - 2*t^3;
    end
end
