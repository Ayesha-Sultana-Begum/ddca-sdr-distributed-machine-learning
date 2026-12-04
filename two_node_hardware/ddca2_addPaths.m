function ddca2_addPaths(cfg)
% ddca2_addPaths  Puts the professor's folder, the 54-element experiment
% folder and this folder on the MATLAB path. The professor's functions
% (usrpSendVector, usrpReceiveVector, local_SVM, bytesToBits,
% bitsToBytes) are used unchanged from 02_Cov_classification.

    for folder = {cfg.professorDir, cfg.experimentDir}
        if ~isfolder(folder{1})
            error("Required folder not found: %s", folder{1});
        end
    end

    addpath(cfg.professorDir);
    addpath(cfg.experimentDir);
    addpath(cfg.integrationDir);

    required = ["usrpSendVector", "usrpReceiveVector", "local_SVM", ...
        "bytesToBits", "bitsToBytes"];

    for name = required
        location = which(name);
        if ~startsWith(location, cfg.professorDir)
            error("%s resolves to '%s', not the professor's folder. " + ...
                "Remove other copies (e.g. windows_rf_tx_package) from the path.", ...
                name, location);
        end
    end

    for name = ["ddca54_FakeRx", "ddca54_diagnosticDecode", "ddca54_buildPacket"]
        if isempty(which(name))
            error("%s not found in %s.", name, cfg.experimentDir);
        end
    end

    for folder = {cfg.rfResultsDir, cfg.simResultsDir, cfg.diagDir, cfg.dataDir}
        if ~isfolder(folder{1})
            mkdir(folder{1});
        end
    end
end
