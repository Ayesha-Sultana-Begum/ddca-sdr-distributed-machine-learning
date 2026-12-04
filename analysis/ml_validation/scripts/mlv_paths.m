function P = mlv_paths()
% mlv_paths  Locations used by the ML validation. Read-only use of the
% thesis repository: professor functions and ddca2 helpers are added to the
% MATLAB path, never edited. All outputs go to this validation folder.

    P.valDir = fileparts(fileparts(mfilename('fullpath')));
    P.resDir = fullfile(P.valDir, 'results');
    P.figDir = fullfile(P.valDir, 'figures');
    % Public-repository layout: upstream DDCA repository from DDCA_UPSTREAM_DIR or
    % external/; non-public saved run files from DDCA_PRIVATE_RESULTS_DIR.
    P.publicRoot = fileparts(fileparts(P.valDir));
    P.repoDir = getenv('DDCA_UPSTREAM_DIR');
    if isempty(P.repoDir)
        P.repoDir = fullfile(P.publicRoot, 'external', 'Distributed_Dual_Coordinate_Ascent_in_Tree_Networks');
    end
    P.privDir = getenv('DDCA_PRIVATE_RESULTS_DIR');
    if isempty(P.privDir)
        P.privDir = fullfile(P.publicRoot, 'external', 'saved_results');
    end
    for d = {P.resDir, P.figDir}
        if ~isfolder(d{1}), mkdir(d{1}); end
    end
    P.intDir = fullfile(P.publicRoot, 'two_node_hardware');
    P.profDir = fullfile(P.repoDir, '02_Cov_classification');

    addpath(P.profDir);   % local_SVM.m, standard_CoCoA.m (unchanged)
    addpath(P.intDir);    % ddca2_config, ddca2_loadDataset, ddca2_readDataset (unchanged)

    if ~startsWith(which('local_SVM'), P.profDir)
        error('local_SVM does not resolve to the professor folder: %s', which('local_SVM'));
    end
    if ~startsWith(which('standard_CoCoA'), P.profDir)
        error('standard_CoCoA does not resolve to the professor folder: %s', which('standard_CoCoA'));
    end

    % Saved original results (read only)
    % Saved node result files (.mat) are NOT public (stage V0/V1 only); the two
    % combined CSV files are published under results/.
    P.simA = fullfile(P.privDir, 'SIM_twoNode_20261020_132124_nodeA_result.mat');
    P.simB = fullfile(P.privDir, 'SIM_twoNode_20261020_132124_nodeB_result.mat');
    P.simCombined = fullfile(P.publicRoot, 'results', 'two_node_simulation', 'SIM_combined_20261020_132125_rounds.csv');
    base = P.privDir;
    P.rfA = fullfile(base, 'RF_nodeA_20261023_145018_result.mat');
    P.rfB = fullfile(base, 'RF_nodeB_20261023_144914_result.mat');
    P.rfCombined = fullfile(P.publicRoot, 'results', 'two_node_hardware', 'RF_combined_20261023_151457_rounds.csv');
end
