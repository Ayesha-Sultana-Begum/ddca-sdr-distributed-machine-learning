function [labels, features] = ddca2_readDataset(cfg)
% ddca2_readDataset  Reads the covtype LIBSVM file.
%
% Uses the compiled libsvmread when it exists and runs (Windows .mexw64).
% Otherwise (Kali Linux: no .mexa64 in the repo) parses the text file.
% Both give the same doubles. Same reader as ddca54_loadActualWTri.m.

    addpath(cfg.libsvmDir);
    cleanupPath = onCleanup(@() rmpath(cfg.libsvmDir));

    if exist('libsvmread', 'file') == 3
        try
            [labels, features] = libsvmread(cfg.datasetFile);
            return;
        catch mexError
            fprintf("libsvmread failed (%s); using the text parser.\n", ...
                mexError.message);
        end
    end

    fprintf("Parsing %s with MATLAB (about 1-2 minutes)...\n", cfg.datasetFile);

    fid = fopen(cfg.datasetFile, 'r');

    if fid < 0
        error("Cannot open %s", cfg.datasetFile);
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
