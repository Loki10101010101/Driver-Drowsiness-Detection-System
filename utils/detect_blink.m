function [state, blink_detected] = detect_blink(state, EAR_val, cfg)
% DETECT_BLINK  State-machine blink detector using EAR temporal profile
%   Detects valid blinks (50ms - 400ms duration)
%   Updates state.blink_timestamps with each confirmed blink

    blink_detected = false;

    if ~isfield(state, 'in_blink'),    state.in_blink    = false; end
    if ~isfield(state, 'blink_start'), state.blink_start = 0;     end

    t_now = toc(state.last_time);

    if EAR_val < cfg.EAR_closed_thresh && ~state.in_blink
        % Eye just closed - start blink timer
        state.in_blink    = true;
        state.blink_start = t_now;

    elseif EAR_val >= cfg.EAR_closed_thresh && state.in_blink
        % Eye just opened - measure blink duration
        blink_duration = t_now - state.blink_start;
        state.in_blink = false;

        % Valid blink: 50ms to 400ms
        if blink_duration >= 0.05 && blink_duration <= 0.40
            blink_detected = true;
            state.blink_timestamps(end+1) = t_now;
        end
    end

    % Remove blink timestamps older than 60 seconds
    if ~isempty(state.blink_timestamps)
        state.blink_timestamps = state.blink_timestamps( ...
            state.blink_timestamps > (t_now - 60));
    end

end
