function blink_rate = compute_blink_rate(blink_timestamps, cfg)
% COMPUTE_BLINK_RATE  Blinks per minute over rolling 60 second window
%   blink_timestamps : vector of timestamps of confirmed blinks
%   Returns blink_rate in blinks per minute

    if isempty(blink_timestamps)
        blink_rate = 0;
        return;
    end

    window = cfg.blink_window_sec;
    t_now  = max(blink_timestamps);

    recent     = blink_timestamps(blink_timestamps > (t_now - window));
    blink_rate = numel(recent) / (window / 60);

end
