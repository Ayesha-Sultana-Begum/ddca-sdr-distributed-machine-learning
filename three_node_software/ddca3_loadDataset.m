function ds = ddca3_loadDataset(cfg)
% ddca3_loadDataset  Covtype preprocessing exactly as the professor's
% 02_Cov_classification/main.m (lines 25-35), then the CoCoA matrix A
% exactly as standard_CoCoA.m (lines 7-14).
%
%   ds.Dataset  m x 55   rows [x_i, y_i], ||x_i|| = 1   (input of standard_CoCoA)
%   ds.A        54 x m   A_i = y_i * x_i / (lambda * m)
%   ds.y0       m x 1    labels +1 / -1
%
% The preprocessed Dataset is cached in ddca_three_node_software/data.

    if isfile(cfg.datasetCacheFile)
        loaded = load(cfg.datasetCacheFile, 'Dataset');
        Dataset = loaded.Dataset;
    else
        [covLabel, covAttr] = readLibsvm(cfg.datasetFile);

        % main.m line 30: labels to +1 / -1
        covLabel = (covLabel ~= 2) - 1 * (covLabel == 2);

        % main.m lines 31-35: normalize every row, drop the last 4 rows
        Dataset = full([covAttr, covLabel]);
        clear covAttr;

        for ii = 1:size(Dataset, 1)
            Dataset(ii, 1:end-1) = Dataset(ii, 1:end-1) / norm(Dataset(ii, 1:end-1));
        end

        Dataset(end-3:end, :) = [];

        if ~isfolder(cfg.dataDir)
            mkdir(cfg.dataDir);
        end

        fprintf("Caching preprocessed dataset to %s\n", cfg.datasetCacheFile);
        save(cfg.datasetCacheFile, 'Dataset', '-v7.3');
    end

    % standard_CoCoA.m lines 7-14
    lambda = cfg.lambda;
    y0 = Dataset(:, end);
    X = Dataset(:, 1:end-1)';
    [n, m] = size(X);
    A = (1 / (lambda * m)) * X;
    clear X;
    A = A .* y0';   % same as the per-column loop A(:,ii)=y0(ii)*A(:,ii); y0 is +/-1, so exact

    ds = struct('Dataset', Dataset, 'A', A, 'y0', y0, 'm', m, 'n', n, 'lambda', lambda);
end

function [labels, features] = readLibsvm(file)
% Text parser for the LIBSVM file (the repo has no Linux libsvmread mex).
% Same approach as ddca_two_usrp_integration/ddca2_readDataset.m.

    fprintf("Parsing %s (about 1-2 minutes)...\n", file);

    fid = fopen(file, 'r');
    if fid < 0
        error("Cannot open %s", file);
    end
    closeFile = onCleanup(@() fclose(fid));

    lines = textscan(fid, '%s', 'Delimiter', '\n', 'Whitespace', '');
    lines = lines{1};
    lines = lines(~cellfun(@isempty, strtrim(lines)));

    rowCount = numel(lines);
    labels = zeros(rowCount, 1);
    rowCells = cell(rowCount, 1);
    colCells = cell(rowCount, 1);
    valCells = cell(rowCount, 1);

    for row = 1:rowCount
        values = sscanf(strrep(lines{row}, ':', ' '), '%f');
        labels(row) = values(1);
        colCells{row} = values(2:2:end);
        valCells{row} = values(3:2:end);
        rowCells{row} = repmat(row, numel(colCells{row}), 1);
    end

    columns = vertcat(colCells{:});
    features = sparse(vertcat(rowCells{:}), columns, vertcat(valCells{:}), ...
        rowCount, max(columns));
end
