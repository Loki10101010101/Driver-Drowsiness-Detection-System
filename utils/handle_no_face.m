function state = handle_no_face(state, cfg)
% HANDLE_NO_FACE
%   Updates drowsiness state when no face is detected in the frame.
%   If face is absent for more than 2 seconds, gradually increases
%   the drowsiness score (driver may have head down).

    if ~isfield(state, 'no_face_count')
        state.no_face_count = 0;
    end

    state.no_face_count = state.no_face_count + 1;

    % Escalate score if face absent for more than 2 seconds
    if state.no_face_count > (cfg.fps_target * 2)
        state.score_smooth = min(1.0, state.score_smooth + 0.02);
    end

end
