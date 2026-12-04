function ov = ddca2_noiseConfig(noiseDbFs, runTag)
% ddca2_noiseConfig  Settings for one controlled-noise run (cfg overrides
% passed to ddca2_runNode). The baseline ddca2_config.m is not changed.
%
%   ov = ddca2_noiseConfig(-12, "N01_A-12dBFS")
%
% WHAT THE NOISE IS: complex white Gaussian noise of power noiseDbFs (dB
% relative to digital full scale, |x| = 1) added IN SOFTWARE to every
% received 1 s capture, inside ddca2_processCapture, before CFO estimation
% and decoding. It does not change transmit power or the radio. The real
% receiver noise (about -70 dBFS) is still there; total noise = both.
%
% It is NOT Eb/N0. Approximate conversion for this link (40 samples/symbol):
%   Eb/N0 [dB] ~ P_packet [dBFS] - noiseDbFs + 16.0
% with P_packet ~ -17 dBFS (+-2 dB) estimated from the 2026-10-23 baseline.
% Software calibration (SIMULATION, results/noise_experiments/
% calibration_SIMULATION_20261023.csv): decoding works down to about
% Eb/N0 9 dB and fails completely below about 7 dB.
%
% Only the node(s) given these overrides add noise to what THEY receive.

    if ~isnumeric(noiseDbFs) || ~isscalar(noiseDbFs)
        error("noiseDbFs must be a number (dBFS) or -Inf.");
    end

    if isfinite(noiseDbFs) && (noiseDbFs < -60 || noiseDbFs > -6)
        error(['noiseDbFs %g is outside the calibrated range -60 .. -6 dBFS. ', ...
            'Beyond -8 dBFS every packet fails in simulation and node A will abort.'], noiseDbFs);
    end

    runTag = string(runTag);
    if ~matches(runTag, regexpPattern('[A-Za-z0-9_+\-.]+'))
        error("runTag may contain only letters, digits, _ + - .");
    end

    here = fileparts(mfilename('fullpath'));

    ov = struct();
    ov.addedNoiseDbFs = noiseDbFs;
    ov.impairmentSeed = 6;   % same as ddca2_config; fixed for reproducibility
    ov.rfResultsDir = fullfile(here, 'results', 'noise_experiments', char(runTag));
end
