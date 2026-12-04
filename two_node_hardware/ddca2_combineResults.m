function combined = ddca2_combineResults(fileA, fileB, outDirOverride)
% ddca2_combineResults  Joins the result files of node A and node B and
% computes, per committed round:
%   - duality gap P(w) - D(alpha), exactly as combine_results.m
%   - node-to-node model difference ||wA - wB|| / ||wA||
%   - communication / computation time and attempts
%
%   ddca2_combineResults("results/rf_measurement/RF_nodeA_..._result.mat", ...
%                        "results/rf_measurement/RF_nodeB_..._result.mat")
%
% Copy B's _result.mat to the same PC first. Output files start with the
% data source (RF_ or SIM_) so hardware and simulation never mix.

    a = load(fileA);
    b = load(fileB);
    a = a.(firstField(a));
    b = b.(firstField(b));

    if a.role ~= "A" || b.role ~= "B"
        error("Pass node A's file first, then node B's.");
    end

    if a.dataSource ~= b.dataSource
        error("Mixing %s and %s results is not allowed.", a.dataSource, b.dataSource);
    end

    [rounds, ia, ib] = intersect(a.history.round, b.history.round);
    rounds = rounds(:);

    if isempty(rounds)
        error("The two files have no committed round in common.");
    end

    %% Duality gap (combine_results.m lines 83-98)

    cfg = ddca2_config("A");
    ddca2_addPaths(cfg);
    ds = ddca2_loadDataset(cfg);

    if ds.m ~= a.m || ds.splitPoint ~= a.splitPoint || ds.lambda ~= a.lambda
        error("Dataset does not match the result files.");
    end

    A = ds.A;
    m = ds.m;
    lambda = ds.lambda;

    D = @(alpha) sum(alpha) - 1 / (2 * lambda) * norm(A * alpha)^2;
    P = @(w) (lambda / 2) * (w' * w) + 1 / m * sum(max(0, 1 - lambda * m * (A' * w)));

    count = numel(rounds);
    dualityGap = zeros(count, 1);
    syncError = zeros(count, 1);

    for k = 1:count
        alphaFull = zeros(m, 1);
        alphaFull(1:a.splitPoint) = full(a.history.alpha{ia(k)});
        alphaFull(a.splitPoint + 1:m) = full(b.history.alpha{ib(k)});

        wA = a.history.w(:, ia(k));
        wB = b.history.w(:, ib(k));

        dualityGap(k) = P(wA) - D(alphaFull);
        syncError(k) = norm(wA - wB) / max(norm(wA), realmin);
    end

    %% Time axis from node A (computation + communication, as tOP)

    computeA = a.history.computeTime(ia);
    commA = a.history.commTime(ia);
    elapsed = cumsum(computeA(:) + commA(:));

    roundTable = table(repmat(a.dataSource, count, 1), rounds, dualityGap, ...
        syncError, computeA(:), commA(:), elapsed, a.history.attempts(ia), ...
        b.history.attempts(ib), ...
        'VariableNames', {'dataSource', 'round', 'dualityGap', ...
        'modelDifferenceAB', 'computeTimeA_s', 'commTimeA_s', 'elapsedA_s', ...
        'attemptsA', 'repliesB'});

    summary = table(a.dataSource, count, a.committedRound, b.committedRound, ...
        b.tentativeRound, a.counters.updateTransmissions, ...
        a.counters.retransmissions, b.counters.duplicateRequests, ...
        sum(commA), sum(computeA), mean(commA), max(syncError), dualityGap(end), ...
        string(a.status), string(b.status), ...
        'VariableNames', {'dataSource', 'roundsCompared', 'committedA', ...
        'committedB', 'tentativeB', 'updateTransmissionsA', 'retransmissionsA', ...
        'duplicateRepliesB', 'totalCommTimeA_s', 'totalComputeTimeA_s', ...
        'meanCommTimePerRoundA_s', 'maxModelDifferenceAB', 'finalDualityGap', ...
        'statusA', 'statusB'});

    %% Save

    if a.dataSource == "RF_MEASUREMENT"
        outDir = cfg.rfResultsDir;
        tag = "RF";
        label = "Real RF measurement (two USRP N210)";
    else
        outDir = cfg.simResultsDir;
        tag = "SIM";
        label = "SIMULATION (no radio)";
    end

    % Optional (noise study): write into the experiment's own folder and
    % show the added receiver noise in the plot title.
    if nargin >= 3 && strlength(string(outDirOverride)) > 0
        outDir = char(outDirOverride);
        if ~isfolder(outDir)
            mkdir(outDir);
        end
    end

    noiseA = -Inf;
    noiseB = -Inf;
    if isfield(a, 'cfg') && isfield(a.cfg, 'addedNoiseDbFs')
        noiseA = a.cfg.addedNoiseDbFs;
    end
    if isfield(b, 'cfg') && isfield(b.cfg, 'addedNoiseDbFs')
        noiseB = b.cfg.addedNoiseDbFs;
    end
    if isfinite(noiseA) || isfinite(noiseB)
        label = label + sprintf(", added RX noise A %g / B %g dBFS", noiseA, noiseB);
    end

    stamp = string(datetime('now', 'Format', 'yyyyMMdd_HHmmss'));
    prefix = fullfile(outDir, tag + "_combined_" + stamp);

    writetable(roundTable, prefix + "_rounds.csv");
    writetable(summary, prefix + "_summary.csv");

    combined = struct('roundTable', roundTable, 'summary', summary, ...
        'sourceFiles', [string(fileA), string(fileB)]);
    save(prefix + ".mat", 'combined');

    %% Plots

    fig = figure('Color', 'w', 'Position', [100 100 1100 420]);
    layout = tiledlayout(fig, 1, 3, 'TileSpacing', 'compact');
    title(layout, "DDCA/CoCoA over two nodes - " + label);

    ax = nexttile(layout);
    semilogy(ax, rounds, max(dualityGap, realmin), '-o', 'LineWidth', 1.5);
    grid(ax, 'on');
    xlabel(ax, 'Communication round');
    ylabel(ax, 'Duality gap');

    ax = nexttile(layout);
    semilogy(ax, elapsed, max(dualityGap, realmin), '-o', 'LineWidth', 1.5);
    grid(ax, 'on');
    xlabel(ax, 'Elapsed time at node A (s)');
    ylabel(ax, 'Duality gap');

    ax = nexttile(layout);
    bar(ax, rounds, commA);
    grid(ax, 'on');
    xlabel(ax, 'Communication round');
    ylabel(ax, 'Communication time at A (s)');

    exportgraphics(fig, prefix + "_convergence.png", 'Resolution', 200);
    savefig(fig, prefix + "_convergence.fig");

    fprintf("Combined %d rounds (%s). Final duality gap %.4e, " + ...
        "max model difference %.3e\n", count, a.dataSource, dualityGap(end), ...
        max(syncError));
    fprintf("Saved %s_*\n", prefix);
end

function name = firstField(s)
    names = fieldnames(s);
    name = names{1};
end
