function cfg = ddca3_config()
% ddca3_config  Settings for the three-node DDCA software validation.
%
%   Tree:            A (root + learning worker)
%                   /                          \
%                  B (worker)                   C (worker)
%
% Algorithm values follow standard_CoCoA.m and the two-node system
% (ddca_two_usrp_integration/ddca2_config.m): lambda = 1, H = 10000.

    cfg = struct();

    %% Paths
    cfg.softwareDir = fileparts(mfilename('fullpath'));
    cfg.portfolioDir = fileparts(cfg.softwareDir);

    % Upstream DDCA repository (MIT, not included here): environment
    % variable DDCA_UPSTREAM_DIR, or a clone in external/ (see external/README.md).
    cfg.repoDir = string(getenv('DDCA_UPSTREAM_DIR'));
    if strlength(cfg.repoDir) == 0
        cfg.repoDir = fullfile(cfg.portfolioDir, 'external', ...
            'Distributed_Dual_Coordinate_Ascent_in_Tree_Networks');
    end
    cfg.repoDir = char(cfg.repoDir);
    cfg.professorDir = fullfile(cfg.repoDir, '02_Cov_classification');   % local_SVM, standard_CoCoA (read only)

    % Saved two-node software-simulation gaps (test T13).
    cfg.twoNodeSimCsv = fullfile(cfg.portfolioDir, 'results', 'two_node_simulation', ...
        'SIM_combined_20261019_234448_rounds.csv');
    cfg.datasetFile = fullfile(cfg.repoDir, '00_Dataset', 'cov', 'covtype.libsvm.binary.scale');
    cfg.dataDir = fullfile(cfg.softwareDir, 'data');
    cfg.datasetCacheFile = fullfile(cfg.dataDir, 'ddca3_covtype_dataset.mat');
    cfg.resultsDir = fullfile(cfg.softwareDir, 'results');

    %% Topology (fixed)
    cfg.roles = ["A", "B", "C"];          % worker order = partition order = summation order
    cfg.root = "A";
    cfg.children = ["B", "C"];
    % Allowed directed links. There is no B <-> C link.
    cfg.links = ["B->A", "C->A", "A->B", "A->C"];

    %% Algorithm
    cfg.K = 3;
    cfg.lambda = 1;
    cfg.H = 10000;
    cfg.rounds = 5;
    cfg.expectedM = 581008;
    cfg.expectedN = 54;

    % local_SVM draws coordinates with randperm. Each node owns its own
    % generator (A and B use the two-node seeds; C gets a new one).
    cfg.rngSeed = struct('A', 101, 'B', 202, 'C', 303);

    % Seed for the single shared generator used when reproducing the
    % professor's unmodified standard_CoCoA (test T03).
    cfg.professorSeed = 0;

    % Message payloads are double in software. RF (later) carries float32.
    cfg.payloadPrecision = "double";
end
