function ds = ddca2_loadDataset(cfg)
% ddca2_loadDataset  Builds the CoCoA matrix A exactly as
% standard_CoCoA_2PC_usrp.m (lines 129-210) and caches it.
%
%   ds.A        n x m  (54 x 581008)
%   ds.y0       m x 1 labels (+1/-1)
%   ds.m, ds.n
%   ds.splitPoint  role A owns 1:splitPoint, role B owns splitPoint+1:m
%
% Local data for one node:  ds.A(:, ddca2_localSet(ds, role))

    if isfile(cfg.datasetCacheFile)
        loaded = load(cfg.datasetCacheFile, 'ds');
        ds = loaded.ds;

        if ds.lambda == cfg.lambda
            return;
        end
    end

    fprintf("Loading dataset %s\n", cfg.datasetFile);

    if ~isfile(cfg.datasetFile)
        error("Dataset file not found: %s", cfg.datasetFile);
    end

    [covLabel, covAttributes] = ddca2_readDataset(cfg);

    % Convert labels to +1 and -1.
    covLabel = (covLabel ~= 2) - 1 * (covLabel == 2);

    Dataset = full([covAttributes, covLabel]);
    clear covAttributes;

    fprintf("Normalizing dataset (same row loop as the training script)...\n");

    for rowIndex = 1:size(Dataset, 1)

        featureNorm = norm(Dataset(rowIndex, 1:end-1));

        if featureNorm > 0
            Dataset(rowIndex, 1:end-1) = Dataset(rowIndex, 1:end-1) / featureNorm;
        end
    end

    % Preserve the behavior of the original project.
    Dataset(end-3:end, :) = [];

    y0 = Dataset(:, end);
    X = Dataset(:, 1:end-1).';
    clear Dataset;

    [n, m] = size(X);

    if n ~= cfg.vectorLength
        error("Dataset has %d features, expected %d.", n, cfg.vectorLength);
    end

    A = (1 / (cfg.lambda * m)) * X;
    clear X;

    % Same single multiplication per element as the per-column loop.
    A = A .* y0.';

    ds = struct('A', A, 'y0', y0, 'm', m, 'n', n, ...
        'lambda', cfg.lambda, 'splitPoint', round(m / 2));

    % The cache folder may not exist yet when this is called without
    % ddca2_addPaths (e.g. on a fresh Windows copy).
    cacheDir = fileparts(cfg.datasetCacheFile);
    if ~isfolder(cacheDir)
        [ok, msg] = mkdir(cacheDir);
        if ~ok
            error("Cannot create dataset cache folder %s: %s", cacheDir, msg);
        end
    end

    fprintf("Caching dataset to %s\n", cfg.datasetCacheFile);
    save(cfg.datasetCacheFile, 'ds', '-v7.3');
end
