function ddca3_addPaths(cfg)
% ddca3_addPaths  Puts the professor's folder (read only) and this folder
% on the MATLAB path. Stops if local_SVM resolves to any other copy.

    addpath(cfg.professorDir);
    addpath(cfg.softwareDir);

    expected = fullfile(cfg.professorDir, 'local_SVM.m');
    found = which('local_SVM');

    if ~strcmp(found, expected)
        error("local_SVM resolves to %s, expected the professor's %s.", found, expected);
    end
end
