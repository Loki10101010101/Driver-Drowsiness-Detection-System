function PERCLOS = compute_PERCLOS(EAR_buffer, EAR_closed_thresh)
% COMPUTE_PERCLOS  Percentage of eyelid closure over a rolling buffer
%   EAR_buffer        : circular buffer of recent EAR values
%   EAR_closed_thresh : threshold below which eye is considered closed
%   Returns PERCLOS in range [0, 1]

    n_closed = sum(EAR_buffer < EAR_closed_thresh);
    PERCLOS  = n_closed / numel(EAR_buffer);

end
