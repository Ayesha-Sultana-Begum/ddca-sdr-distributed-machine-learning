function state = ddca2_runNoiseNode(role, rounds, noiseDbFs, runTag)
% ddca2_runNoiseNode  HARDWARE. One node of a controlled-noise DDCA run.
% Same as ddca2_runNode(role, rounds) except:
%   - software AWGN of noiseDbFs (dBFS, NOT Eb/N0) is added to this node's
%     received I/Q before decoding (see ddca2_noiseConfig);
%   - all output (state, CSV, MAT) goes to results/noise_experiments/<runTag>/,
%     so the baseline in results/rf_measurement/ is never touched.
%
%   Windows:  ddca2_runNoiseNode("A", 5, -12, "N01_A-12dBFS")
%
% Refuses to start if <runTag> already holds a result of this role.

    ov = ddca2_noiseConfig(noiseDbFs, runTag);
    role = upper(string(role));

    if isfolder(ov.rfResultsDir) && ...
            ~isempty(dir(fullfile(ov.rfResultsDir, "RF_node" + role + "_*_result.mat")))
        error("%s already has a node %s result. Use a new runTag.", ov.rfResultsDir, role);
    end

    % Restart the seeded noise stream so every run uses the same noise sequence.
    clear ddca2_processCapture

    state = ddca2_runNode(role, rounds, "new", ov);
end
