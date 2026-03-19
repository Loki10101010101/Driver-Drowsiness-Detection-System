% =========================================================================
%  TRIGGER_ALERTS.m
%  Graduated 3-level alert system.
%
%  Level 0: Alert      (score < mild_thresh)    - No action
%  Level 1: Mild       (mild ≤ score < critical) - Audio tone + dashboard yellow
%  Level 2: Critical   (score ≥ critical)        - Loud alarm + dashboard red
%                                                  + emergency pre-charge signal
% =========================================================================

function state = trigger_alerts(state, score, cfg, hFig)

    if ~isfield(state, 'last_alert_time'), state.last_alert_time = -inf; end
    if ~isfield(state, 'alert_level'),     state.alert_level     = 0;    end
    if ~isfield(state, 'alert_count'),     state.alert_count     = 0;    end
    if ~isfield(state, 'in_yawn'),         state.in_yawn         = false; end

    t_now    = toc(state.last_time);
    cooldown = cfg.alert_cooldown;

    % Determine new alert level
    if score >= cfg.alert_critical_thresh
        new_level = 2;
        cooldown  = 3;   % Critical alerts repeat more often
    elseif score >= cfg.alert_mild_thresh
        new_level = 1;
        cooldown  = 5;
    else
        new_level = 0;
        state.alert_level = 0;
        return;
    end

    % Escalation: immediate trigger on level jump
    level_jumped = (new_level > state.alert_level);

    if level_jumped || (t_now - state.last_alert_time) > cooldown

        state.alert_level     = new_level;
        state.last_alert_time = t_now;
        state.alert_count     = state.alert_count + 1;

        switch new_level
            case 1
                play_alert_tone(440, 0.5, 0.3);   % 440 Hz, 0.5s, vol 0.3
                flash_dashboard(hFig, [1 0.85 0]); % Yellow flash
                log_alert(t_now, 1, score);

            case 2
                play_alert_tone(880, 1.5, 0.9);    % 880 Hz, 1.5s, vol 0.9
                flash_dashboard(hFig, [1 0.1 0.1]); % Red flash
                trigger_emergency_signal(score);
                log_alert(t_now, 2, score);
        end
    end

end


% =========================================================================
%  PLAY_ALERT_TONE  (internal)
%  Synthesizes and plays a warning tone using MATLAB's audioplayer.
% =========================================================================
function play_alert_tone(freq_hz, duration_s, volume)

    try
        Fs      = 8000;
        t_audio = 0 : 1/Fs : duration_s;

        % Swept frequency for urgency (level 2 sweeps)
        if freq_hz > 600
            sweep = linspace(freq_hz, freq_hz * 1.5, numel(t_audio));
            tone  = volume * sin(2*pi * sweep .* t_audio);
        else
            tone  = volume * sin(2*pi * freq_hz * t_audio);
        end

        % Apply envelope (fade in/out to avoid clicks)
        env_len = min(round(0.05 * Fs), floor(numel(tone)/2));
        env     = ones(1, numel(tone));
        env(1:env_len)       = linspace(0, 1, env_len);
        env(end-env_len+1:end) = linspace(1, 0, env_len);
        tone = tone .* env;

        player = audioplayer(tone, Fs);
        playblocking(player);

    catch ME
        % Fallback: system beep
        beep;
        fprintf('[ALERT] Audio alert (freq=%dHz, vol=%.1f) | Audio err: %s\n', ...
                round(freq_hz), volume, ME.message);
    end

end


% =========================================================================
%  FLASH_DASHBOARD  (internal)
%  Briefly changes dashboard background to signal alert.
% =========================================================================
function flash_dashboard(hFig, color_rgb)

    if ~ishandle(hFig), return; end

    try
        orig_color = get(hFig, 'Color');

        for i = 1:3
            set(hFig, 'Color', color_rgb);
            drawnow;
            pause(0.07);
            set(hFig, 'Color', [0.08 0.08 0.08]);
            drawnow;
            pause(0.07);
        end

        set(hFig, 'Color', orig_color);
    catch
        % Figure may have closed
    end

end


% =========================================================================
%  TRIGGER_EMERGENCY_SIGNAL  (internal)
%  Logs an emergency brake pre-charge signal.
%  In a real embedded system this would output a CAN bus / GPIO signal.
% =========================================================================
function trigger_emergency_signal(score)

    fprintf('\n');
    fprintf('!!! CRITICAL DROWSINESS DETECTED !!!\n');
    fprintf('    Score: %.2f\n', score);
    fprintf('    [SIM] Emergency brake pre-charge signal sent.\n');
    fprintf('    [SIM] Fleet management notification triggered.\n');
    fprintf('\n');

    % Log to file
    try
        fid = fopen('drowsiness_alerts.log', 'a');
        fprintf(fid, '%s | CRITICAL | score=%.3f | EMERGENCY_SIGNAL\n', ...
                datestr(now, 'yyyy-mm-dd HH:MM:SS'), score);
        fclose(fid);
    catch
        % Log write failed — non-fatal
    end

end


% =========================================================================
%  LOG_ALERT  (internal)
% =========================================================================
function log_alert(t_now, level, score)

    level_names = {'NONE', 'MILD', 'CRITICAL'};
    fprintf('[ALERT] t=%6.1fs | Level: %-8s | Score: %.3f\n', ...
            t_now, level_names{level+1}, score);

    try
        fid = fopen('drowsiness_alerts.log', 'a');
        fprintf(fid, '%s | %s | score=%.3f | t=%.1f\n', ...
                datestr(now, 'yyyy-mm-dd HH:MM:SS'), ...
                level_names{level+1}, score, t_now);
        fclose(fid);
    catch
    end

end
