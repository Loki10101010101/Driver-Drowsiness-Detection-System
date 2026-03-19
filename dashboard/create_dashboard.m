% =========================================================================
%  CREATE_DASHBOARD.m
%  Creates the real-time drowsiness monitoring dashboard figure.
%  Returns handle to the main figure.
% =========================================================================

function hFig = create_dashboard()

    hFig = figure('Name', 'Driver Drowsiness Detection System', ...
                  'NumberTitle', 'off', ...
                  'Position', [50 50 1280 760], ...
                  'Color', [0.08 0.08 0.08], ...
                  'MenuBar', 'none', ...
                  'ToolBar', 'none', ...
                  'Resize', 'on');

    % ---- Main camera view ----
    ax_cam = axes(hFig, 'Position', [0.01 0.35 0.50 0.63], ...
                  'Color', 'k', 'XColor', 'none', 'YColor', 'none');
    set(ax_cam, 'Tag', 'ax_cam');
    title(ax_cam, 'Camera Feed', 'Color', [0.7 0.7 0.7], 'FontSize', 11);

    % ---- Drowsiness score gauge ----
    ax_gauge = axes(hFig, 'Position', [0.53 0.62 0.45 0.36], ...
                    'Color', [0.08 0.08 0.08], ...
                    'XColor', [0.5 0.5 0.5], 'YColor', [0.5 0.5 0.5]);
    set(ax_gauge, 'Tag', 'ax_gauge');
    axis(ax_gauge, 'off');

    % ---- EAR timeline plot ----
    ax_ear = axes(hFig, 'Position', [0.53 0.38 0.45 0.21], ...
                  'Color', [0.1 0.1 0.1], ...
                  'XColor', [0.5 0.5 0.5], 'YColor', [0.5 0.5 0.5]);
    set(ax_ear, 'Tag', 'ax_ear');
    xlabel(ax_ear, 'Frames', 'Color', [0.5 0.5 0.5]);
    ylabel(ax_ear, 'EAR', 'Color', [0.5 0.5 0.5]);
    title(ax_ear, 'Eye Aspect Ratio (EAR)', 'Color', [0.7 0.7 0.7], 'FontSize', 10);
    ylim(ax_ear, [0 0.5]);
    grid(ax_ear, 'on');
    set(ax_ear, 'GridColor', [0.2 0.2 0.2], 'GridAlpha', 1);

    % ---- Feature bar chart ----
    ax_bars = axes(hFig, 'Position', [0.01 0.02 0.48 0.30], ...
                   'Color', [0.1 0.1 0.1], ...
                   'XColor', [0.5 0.5 0.5], 'YColor', [0.5 0.5 0.5]);
    set(ax_bars, 'Tag', 'ax_bars');
    title(ax_bars, 'Feature Scores', 'Color', [0.7 0.7 0.7], 'FontSize', 10);
    ylim(ax_bars, [0 1]);

    % ---- Stats text panel ----
    ax_stats = axes(hFig, 'Position', [0.53 0.02 0.45 0.33], ...
                    'Color', [0.1 0.1 0.1], ...
                    'Visible', 'off');
    set(ax_stats, 'Tag', 'ax_stats');

    % Store EAR history in figure app data
    setappdata(hFig, 'EAR_history', zeros(1, 200));
    setappdata(hFig, 'score_history', zeros(1, 200));
    setappdata(hFig, 'history_idx', 1);

    drawnow;

end


% =========================================================================
%  UPDATE_DASHBOARD.m
%  Updates all panels of the real-time dashboard with current data.
% =========================================================================

function update_dashboard(hFig, frame, state, face_bbox, feats, ...
                          score_components, pts, use_landmarks)

    if ~ishandle(hFig), return; end

    if nargin < 6, score_components = struct(); end
    if nargin < 7, pts = []; end
    if nargin < 8, use_landmarks = false; end

    score = state.score_smooth;

    % Determine alert color
    if score < 0.35
        alert_color = [0.2 0.9 0.4];    % Green
        alert_label = 'ALERT';
    elseif score < 0.65
        alert_color = [1.0 0.85 0.1];   % Yellow
        alert_label = 'MILD DROWSY';
    else
        alert_color = [1.0 0.15 0.15];  % Red
        alert_label = 'CRITICAL';
    end

    % --- Update EAR history ---
    EAR_hist  = getappdata(hFig, 'EAR_history');
    hist_idx  = getappdata(hFig, 'history_idx');

    EAR_val = 0.30;
    if isstruct(feats) && isfield(feats, 'EAR')
        EAR_val = feats.EAR;
    end
    EAR_hist(hist_idx) = EAR_val;
    hist_idx = mod(hist_idx, 200) + 1;
    setappdata(hFig, 'EAR_history', EAR_hist);
    setappdata(hFig, 'history_idx', hist_idx);

    % -------------------------------------------------------------------------
    %  1. CAMERA FEED WITH OVERLAYS
    % -------------------------------------------------------------------------
    ax_cam = findobj(hFig, 'Tag', 'ax_cam');
    if ~isempty(ax_cam)
        frame_disp = frame;

        % Draw face bounding box
        if ~isempty(face_bbox) && numel(face_bbox) >= 4
            frame_disp = insertShape(frame_disp, 'Rectangle', face_bbox, ...
                'Color', round(alert_color * 255), 'LineWidth', 2);
        end

        % Draw facial landmarks
        if use_landmarks && ~isempty(pts) && size(pts,1) >= 68
            frame_disp = draw_landmarks(frame_disp, pts);
        end

        % Score overlay text
        score_str  = sprintf('Score: %.2f  |  %s', score, alert_label);
        fps_str    = sprintf('FPS: %.1f  |  Frames: %d', state.fps, state.frame_count);
        frame_disp = insertText(frame_disp, [10 10], score_str, ...
            'FontSize', 16, 'BoxColor', 'black', ...
            'TextColor', round(alert_color * 255), 'BoxOpacity', 0.5);
        frame_disp = insertText(frame_disp, [10 44], fps_str, ...
            'FontSize', 11, 'BoxColor', 'black', 'TextColor', [180 180 180], ...
            'BoxOpacity', 0.4);

        imshow(frame_disp, 'Parent', ax_cam);
    end

    % -------------------------------------------------------------------------
    %  2. DROWSINESS GAUGE
    % -------------------------------------------------------------------------
    ax_gauge = findobj(hFig, 'Tag', 'ax_gauge');
    if ~isempty(ax_gauge)
        cla(ax_gauge);
        axis(ax_gauge, 'off');

        % Semicircular gauge background
        theta_bg = linspace(pi, 0, 100);
        r = 1.0;
        x_bg = r * cos(theta_bg);
        y_bg = r * sin(theta_bg);
        fill(ax_gauge, [x_bg 0], [y_bg 0], [0.15 0.15 0.15], ...
             'EdgeColor', [0.3 0.3 0.3], 'LineWidth', 0.5);
        hold(ax_gauge, 'on');

        % Colored fill (green → yellow → red) based on score
        theta_fill = linspace(pi, pi - score*pi, max(2, round(score*100)));
        x_fill = r * cos(theta_fill);
        y_fill = r * sin(theta_fill);
        fill(ax_gauge, [x_fill 0], [y_fill 0], alert_color, ...
             'EdgeColor', 'none', 'FaceAlpha', 0.85);

        % Zone markers
        for zone_pct = [0.35 0.65]
            theta_m = pi - zone_pct * pi;
            xm = [0.75*cos(theta_m), cos(theta_m)];
            ym = [0.75*sin(theta_m), sin(theta_m)];
            plot(ax_gauge, xm, ym, '-', 'Color', [0.4 0.4 0.4], 'LineWidth', 1.5);
        end

        % Needle
        theta_needle = pi - score * pi;
        needle_len   = 0.85;
        plot(ax_gauge, [0, needle_len*cos(theta_needle)], ...
             [0, needle_len*sin(theta_needle)], '-', ...
             'Color', 'white', 'LineWidth', 2.5);
        plot(ax_gauge, 0, 0, 'o', 'Color', 'white', ...
             'MarkerFaceColor', [0.4 0.4 0.4], 'MarkerSize', 10);

        % Labels
        text(ax_gauge, -1.1, 0.05, '0', 'Color', [0.6 0.6 0.6], 'FontSize', 9);
        text(ax_gauge,  0.95, 0.05, '1', 'Color', [0.6 0.6 0.6], 'FontSize', 9);
        text(ax_gauge, 0, -0.25, sprintf('%.2f', score), ...
             'Color', alert_color, 'FontSize', 22, 'FontWeight', 'bold', ...
             'HorizontalAlignment', 'center');
        text(ax_gauge, 0, -0.50, alert_label, ...
             'Color', alert_color, 'FontSize', 13, 'FontWeight', 'bold', ...
             'HorizontalAlignment', 'center');
        text(ax_gauge, 0, 1.15, 'Drowsiness Score', ...
             'Color', [0.7 0.7 0.7], 'FontSize', 11, ...
             'HorizontalAlignment', 'center');

        axis(ax_gauge, 'equal');
        axis(ax_gauge, 'off');
        xlim(ax_gauge, [-1.3 1.3]);
        ylim(ax_gauge, [-0.6 1.4]);
    end

    % -------------------------------------------------------------------------
    %  3. EAR TIMELINE
    % -------------------------------------------------------------------------
    ax_ear = findobj(hFig, 'Tag', 'ax_ear');
    if ~isempty(ax_ear)
        cla(ax_ear);

        % Rearrange circular buffer for display
        plot_EAR = [EAR_hist(hist_idx:end), EAR_hist(1:hist_idx-1)];
        x_vals   = 1:numel(plot_EAR);

        % Color segments by alert level
        hold(ax_ear, 'on');
        plot(ax_ear, x_vals, plot_EAR, '-', 'Color', [0.3 0.7 1.0], 'LineWidth', 1.2);

        if isstruct(feats) && isfield(feats, 'EAR')
            % Threshold line
            yline(ax_ear, 0.21, '--', 'Color', [1 0.4 0.4], ...
                  'LineWidth', 1, 'Label', 'Closed threshold');
        end

        % Current value dot
        plot(ax_ear, 200, EAR_val, 'o', 'Color', alert_color, ...
             'MarkerFaceColor', alert_color, 'MarkerSize', 7);

        xlim(ax_ear, [1 200]);
        ylim(ax_ear, [0 0.5]);
        set(ax_ear, 'Color', [0.1 0.1 0.1], ...
                    'XColor', [0.5 0.5 0.5], 'YColor', [0.5 0.5 0.5]);
        grid(ax_ear, 'on');
        title(ax_ear, sprintf('EAR = %.3f', EAR_val), ...
              'Color', [0.7 0.7 0.7], 'FontSize', 10);
        hold(ax_ear, 'off');
    end

    % -------------------------------------------------------------------------
    %  4. FEATURE SCORE BAR CHART
    % -------------------------------------------------------------------------
    ax_bars = findobj(hFig, 'Tag', 'ax_bars');
    if ~isempty(ax_bars) && isstruct(score_components)
        cla(ax_bars);

        feat_names  = {'EAR', 'PERCLOS', 'Head', 'Blink', 'Yawn'};
        feat_fields = {'EAR', 'PERCLOS', 'head', 'blink', 'yawn'};
        feat_vals   = zeros(1, 5);

        for i = 1:5
            if isfield(score_components, feat_fields{i})
                feat_vals(i) = score_components.(feat_fields{i});
            end
        end

        bar_colors = zeros(5, 3);
        for i = 1:5
            v = feat_vals(i);
            if v < 0.35
                bar_colors(i,:) = [0.2 0.75 0.35];
            elseif v < 0.65
                bar_colors(i,:) = [0.9 0.75 0.1];
            else
                bar_colors(i,:) = [0.9 0.2 0.2];
            end
        end

        hBar = bar(ax_bars, feat_vals, 'FaceColor', 'flat');
        hBar.CData = bar_colors;

        set(ax_bars, 'XTickLabel', feat_names, ...
                     'Color', [0.1 0.1 0.1], ...
                     'XColor', [0.7 0.7 0.7], ...
                     'YColor', [0.7 0.7 0.7]);
        ylim(ax_bars, [0 1]);
        title(ax_bars, 'Feature Component Scores', ...
              'Color', [0.7 0.7 0.7], 'FontSize', 10);
        grid(ax_bars, 'on');
        set(ax_bars, 'GridColor', [0.2 0.2 0.2]);
    end

    % -------------------------------------------------------------------------
    %  5. STATS TEXT PANEL
    % -------------------------------------------------------------------------
    ax_stats = findobj(hFig, 'Tag', 'ax_stats');
    if ~isempty(ax_stats)
        cla(ax_stats);
        axis(ax_stats, 'off');

        stats = {};
        stats{end+1} = sprintf('FPS:          %.1f', state.fps);
        stats{end+1} = sprintf('Frames:       %d',   state.frame_count);
        stats{end+1} = sprintf('Alerts:       %d',   state.alert_count);

        if isstruct(feats)
            if isfield(feats, 'blink_rate')
                stats{end+1} = sprintf('Blink rate:   %.1f /min', feats.blink_rate);
            end
            if isfield(feats, 'PERCLOS')
                stats{end+1} = sprintf('PERCLOS:      %.1f%%', feats.PERCLOS*100);
            end
            if isfield(feats, 'MAR')
                stats{end+1} = sprintf('MAR (yawn):   %.3f', feats.MAR);
            end
            if isfield(feats, 'head')
                stats{end+1} = sprintf('Head pitch:   %.1f°', feats.head.pitch);
                stats{end+1} = sprintf('Head yaw:     %.1f°', feats.head.yaw);
            end
        end

        if isfield(state, 'yawn_count')
            stats{end+1} = sprintf('Yawns:        %d', state.yawn_count);
        end

        n = numel(stats);
        for i = 1:n
            text(ax_stats, 0.05, 1 - (i-1)/(n+1), stats{i}, ...
                 'Color', [0.75 0.75 0.75], 'FontSize', 10, ...
                 'FontName', 'Courier New', 'Units', 'normalized');
        end
    end

    drawnow limitrate;

end


% =========================================================================
%  DRAW_LANDMARKS  (helper)
%  Draws 68-point facial landmarks on the frame image.
% =========================================================================
function frame_out = draw_landmarks(frame, pts)

    frame_out = frame;

    if isempty(pts) || size(pts,1) < 68
        return;
    end

    % Eye regions (green)
    eye_groups = {37:42, 43:48};
    for g = eye_groups
        idx = g{1};
        for i = 1:numel(idx)-1
            p1 = round(pts(idx(i),   :));
            p2 = round(pts(idx(i+1), :));
            frame_out = insertShape(frame_out, 'Line', [p1 p2], ...
                'Color', 'green', 'LineWidth', 1);
        end
        % Close the loop
        p1 = round(pts(idx(end), :));
        p2 = round(pts(idx(1),   :));
        frame_out = insertShape(frame_out, 'Line', [p1 p2], ...
            'Color', 'green', 'LineWidth', 1);
    end

    % Jaw line (gray)
    for i = 1:16
        p1 = round(pts(i,   :));
        p2 = round(pts(i+1, :));
        frame_out = insertShape(frame_out, 'Line', [p1 p2], ...
            'Color', [100 100 100], 'LineWidth', 1);
    end

    % Nose (cyan)
    for i = 28:35
        if i < size(pts,1)
            frame_out = insertMarker(frame_out, pts(i,:), 'o', ...
                'Color', 'cyan', 'Size', 3);
        end
    end

    % Mouth (yellow)
    mouth_idx = [49:60, 49];
    for i = 1:numel(mouth_idx)-1
        p1 = round(pts(mouth_idx(i),   :));
        p2 = round(pts(mouth_idx(i+1), :));
        frame_out = insertShape(frame_out, 'Line', [p1 p2], ...
            'Color', 'yellow', 'LineWidth', 1);
    end

end
