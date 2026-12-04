function report = ddca3_runValidation()
% ddca3_runValidation  Software validation of the three-node DDCA tree.
%
%   matlab -batch "cd three_node_software; addpath('tests'); ddca3_runValidation"
%
% Writes everything to a new folder results/VALIDATION_<time>/.
% Does not touch any radio, the professor's files or the two-node folder.

    testsDir = fileparts(mfilename('fullpath'));
    addpath(fileparts(testsDir));
    cfg = ddca3_config();
    ddca3_addPaths(cfg);

    runId = string(datetime('now', 'Format', 'yyyyMMdd_HHmmss'));
    runDir = fullfile(cfg.resultsDir, "VALIDATION_" + runId);
    mkdir(runDir);
    diary(fullfile(runDir, 'log.txt'));
    cleanupDiary = onCleanup(@() diary('off'));

    fprintf("Three-node DDCA software validation %s\n", runId);
    fprintf("K = %d, H = %d, lambda = %g, rounds = %d, payload = %s\n\n", ...
        cfg.K, cfg.H, cfg.lambda, cfg.rounds, cfg.payloadPrecision);

    tests = table('Size', [0 4], 'VariableTypes', {'string', 'string', 'string', 'string'}, ...
        'VariableNames', {'id', 'check', 'result', 'detail'});

    R = cfg.rounds;
    K = cfg.K;

    %% Dataset
    ds = ddca3_loadDataset(cfg);
    A = ds.A;
    m = ds.m;
    lambda = ds.lambda;
    rowNorms = vecnorm(ds.Dataset(:, 1:end-1), 2, 2);
    labels = unique(ds.y0)';
    ok = m == cfg.expectedM && ds.n == cfg.expectedN && isequal(labels, [-1 1]) ...
        && all(isfinite(ds.Dataset(:))) && max(abs(rowNorms - 1)) < 1e-12;
    tests = add(tests, "T01", "Dataset preprocessed as main.m (m, n, labels, ||x_i|| = 1)", ok, ...
        sprintf("m = %d, n = %d, labels = [%s], max | ||x_i|| - 1 | = %.1e", ...
        m, ds.n, num2str(labels), max(abs(rowNorms - 1))));

    %% Partition
    sets = ddca3_partition(m, K);
    sizes = cellfun(@numel, sets)';
    allIdx = [sets{:}];
    ok = isequal(sizes, [193669 193669 193670]) && isequal(sort(allIdx), 1:m) ...
        && numel(unique(allIdx)) == m;
    tests = add(tests, "T02", "Three disjoint partitions covering all rows", ok, ...
        sprintf("A %d-%d (%d), B %d-%d (%d), C %d-%d (%d)", ...
        sets{1}(1), sets{1}(end), sizes(1), sets{2}(1), sets{2}(end), sizes(2), ...
        sets{3}(1), sets{3}(end), sizes(3)));

    %% T03: reference reproduces the professor's unmodified standard_CoCoA (K = 8)
    fprintf("\nRunning the professor's standard_CoCoA (K = 8, unmodified)...\n");
    rng(cfg.professorSeed, 'twister');
    [gapProf, ~, roundsProf] = standard_CoCoA(ds.Dataset, R, 0, cfg.H);
    rng(cfg.professorSeed, 'twister');
    ref8 = ddca3_reference(ds, 8, cfg.H, R, "global", []);
    diff8 = max(abs(gapProf - ref8.gap));
    ok = roundsProf == R && isequal(gapProf, ref8.gap);
    tests = add(tests, "T03", "Reference == professor's standard_CoCoA (K = 8, same seed)", ok, ...
        sprintf("%d rounds, max |gap difference| = %.3g, bit-identical = %d", ...
        roundsProf, diff8, isequal(gapProf, ref8.gap)));

    %% Three-node run and K = 3 reference
    fprintf("\nRunning the three-node simulation...\n");
    sim = ddca3_simulateThreeNodes(cfg, ds);
    seeds = [cfg.rngSeed.A, cfg.rngSeed.B, cfg.rngSeed.C];
    fprintf("Running the K = 3 reference...\n");
    ref3 = ddca3_reference(ds, K, cfg.H, R, "perWorker", seeds);

    gap = zeros(R, 1); P = gap; D = gap; gapTwoNode = gap; mismatch = gap; invErr = gap;
    for T = 1:R
        g = ddca3_dualityGap(A, vertcat(sim.alpha{:, T}), sim.w.A(:, T), lambda, K);
        gap(T) = g.gap; P(T) = g.P; D(T) = g.D; gapTwoNode(T) = g.gapTwoNode;
        mismatch(T) = g.mismatch; invErr(T) = g.invariantErr;
    end

    alphaSame = isequal(sim.alpha, ref3.alpha);
    ok = isequal(sim.w.A, ref3.w) && alphaSame && isequal(gap, ref3.gap);
    tests = add(tests, "T04", "Three-node run == K = 3 reference (w, alpha, gap)", ok, ...
        sprintf("max |w diff| = %.3g, alpha identical = %d, max |gap diff| = %.3g", ...
        max(abs(sim.w.A - ref3.w), [], 'all'), alphaSame, max(abs(gap - ref3.gap))));

    %% T05: genuine local optimization on every node
    ok = true;
    detail = strings(0);
    for k = 1:K
        role = cfg.roles(k);
        nd = sim.nodeData.(char(role));
        ok = ok && isequal(nd.localSet, sets{k}) && isequal(nd.ALocalSize, [ds.n numel(sets{k})]);
        changed = 0;
        for T = 1:R
            aT = sim.alphaTri{k, T};
            wT = sim.wTri{k, T};
            ok = ok && nnz(aT) > 0 && norm(wT) > 0 ...
                && isequal(wT, A(:, sets{k}) * aT) ...
                && all(sim.alpha{k, T} >= 0) && all(sim.alpha{k, T} <= 1/m);
            changed = changed + nnz(aT);
        end
        detail(end + 1) = sprintf("%s: %d coordinate updates", role, changed); %#ok<AGROW>
    end
    for T = 1:R
        ok = ok && ~isequal(sim.wTri{1, T}, sim.wTri{2, T}) && ~isequal(sim.wTri{2, T}, sim.wTri{3, T});
    end
    tests = add(tests, "T05", "A, B, C each run local_SVM on their own data only", ok, ...
        join(detail, "; ") + " (wTri = A_k*alphaTri_k, alpha in [0, 1/m], updates differ)");

    %% T06: aggregation at A
    ok = true;
    wPrev = zeros(ds.n, 1);
    for T = 1:R
        ok = ok && isequal(sim.received.B(:, T), sim.wTri{2, T}) ...
            && isequal(sim.received.C(:, T), sim.wTri{3, T});
        expected = wPrev + ((sim.wTri{1, T} + sim.received.B(:, T)) + sim.received.C(:, T)) / 3;
        ok = ok && isequal(expected, sim.w.A(:, T));
        wPrev = sim.w.A(:, T);
    end
    tests = add(tests, "T06", "A computes w = w + (wTri_A + wTri_B + wTri_C)/3 from received updates", ok, ...
        "recomputed from the message payloads, bit-identical every round");

    %% T07: model synchronization
    ok = isequal(sim.w.A, sim.w.B) && isequal(sim.w.A, sim.w.C) && all(sim.synced);
    tests = add(tests, "T07", "Global model identical on A, B and C after every round", ok, ...
        sprintf("max |wA-wB| = %.3g, max |wA-wC| = %.3g, checksum ACKs matched %d/%d", ...
        max(abs(sim.w.A - sim.w.B), [], 'all'), max(abs(sim.w.A - sim.w.C), [], 'all'), ...
        sum(sim.synced), R));

    %% T08: message flow
    msgLog = struct2table(sim.log);
    expectedOrder = ["UPDATE B->A", "UPDATE C->A", "GLOBAL A->B", "GLOBAL A->C", "ACK B->A", "ACK C->A"];
    ok = height(msgLog) == 6 * R;
    for T = 1:R
        rows = msgLog(msgLog.round == T, :);
        got = rows.type + " " + rows.from + "->" + rows.to;
        ok = ok && isequal(got', expectedOrder);
    end
    noBC = ~any((msgLog.from == "B" & msgLog.to == "C") | (msgLog.from == "C" & msgLog.to == "B"));
    ok = ok && noBC;
    tests = add(tests, "T08", "Messages per round: 2 UPDATE, 2 GLOBAL, 2 ACK; no B<->C", ok, ...
        sprintf("%d messages in %d rounds, B<->C messages = %d, all checksums verified on receipt", ...
        height(msgLog), R, ~noBC));

    %% T09: all rounds committed
    ok = isequal(sim.committed, repmat((1:R)', 1, 3));
    tests = add(tests, "T09", sprintf("%d rounds committed on A, B and C", R), ok, ...
        sprintf("last committed round A/B/C = %d/%d/%d", sim.committed(end, :)));

    %% T10: duality gap
    ok = all(isfinite(gap)) && all(gap >= 0) && all(diff(gap) < 0);
    tests = add(tests, "T10", "Duality gap P(w) - D(alpha) finite, >= 0, decreasing", ok, ...
        sprintf("round 1 = %.12f, round %d = %.12f", gap(1), R, gap(end)));

    %% T11: derived relation w = A*alpha/K
    ok = max(invErr) < 1e-10;
    tests = add(tests, "T11", "Derived relation w = A*alpha/K holds (math check)", ok, ...
        sprintf("max relative error = %.3g; mismatch term (1/2)||w - A*alpha||^2 = %.3g (%.2g of gap)", ...
        max(invErr), mismatch(end), mismatch(end) / gap(end)));

    %% T12: determinism
    sim2 = ddca3_simulateThreeNodes(cfg, ds);
    ok = isequal(sim2.w.A, sim.w.A) && isequal(sim2.alpha, sim.alpha);
    tests = add(tests, "T12", "Repeated run gives identical results", ok, "w and alpha bit-identical");

    %% T13: K = 2 reference vs saved two-node simulation (read only)
    twoNodeCsv = cfg.twoNodeSimCsv;
    if isfile(twoNodeCsv)
        prev = readtable(twoNodeCsv);
        ref2 = ddca3_reference(ds, 2, cfg.H, R, "perWorker", [cfg.rngSeed.A, cfg.rngSeed.B]);
        d2 = max(abs(ref2.gapTwoNode - prev.dualityGap(1:R)));
        ok = d2 < 1e-9;
        tests = add(tests, "T13", "K = 2 reference matches saved two-node simulation gaps", ok, ...
            sprintf("max |difference| = %.3g (two-node peer update is float32; gap formula of combine_results.m)", d2));
    else
        tests = add(tests, "T13", "K = 2 reference matches saved two-node simulation gaps", "SKIPPED", ...
            "two-node results file not found");
    end

    %% Outputs
    rounds = table((1:R)', gap, P, D, ref3.gap, abs(gap - ref3.gap), gapTwoNode, mismatch, invErr, ...
        sim.synced, sim.computeTime(:, 1), sim.computeTime(:, 2), sim.computeTime(:, 3), ...
        sim.aggTime, sim.commTime, sim.roundTime, sim.elapsed, sim.wallTime, ...
        'VariableNames', {'round', 'dualityGap', 'P', 'D', 'referenceGap', 'absDiffToReference', ...
        'gapTwoNodeFormula', 'mismatchTerm', 'invariantRelErr', 'modelsIdentical', ...
        'computeA_s', 'computeB_s', 'computeC_s', 'aggregationA_s', 'messaging_s', ...
        'roundTimeParallel_s', 'elapsedParallel_s', 'wallTimeSequential_s'});
    rounds = addvars(rounds, repmat("SOFTWARE_SIMULATION", R, 1), 'Before', 1, 'NewVariableNames', 'dataSource');

    writetable(rounds, fullfile(runDir, 'rounds.csv'));
    writetable(tests, fullfile(runDir, 'tests.csv'));
    writetable(msgLog, fullfile(runDir, 'messages.csv'));

    plotResults(runDir, rounds, R);

    simSaved = rmfield(sim, 'cfg');
    save(fullfile(runDir, 'result.mat'), 'simSaved', 'rounds', 'tests', 'cfg', 'gapProf', '-v7.3');

    passed = sum(tests.result == "PASS");
    failed = sum(tests.result == "FAIL");

    fprintf("\n================ VALIDATION RESULTS ================\n");
    for i = 1:height(tests)
        fprintf("%s  %-4s  %s\n        %s\n", tests.id(i), tests.result(i), tests.check(i), tests.detail(i));
    end
    fprintf("\nRound  duality gap         elapsed (s)\n");
    for T = 1:R
        fprintf("%5d  %.15f  %.4f\n", T, gap(T), sim.elapsed(T));
    end
    fprintf("\nPASS %d, FAIL %d, SKIPPED %d\n", passed, failed, height(tests) - passed - failed);
    if failed == 0
        fprintf("OVERALL: PASS\n");
    else
        fprintf("OVERALL: FAIL\n");
    end
    fprintf("Results: %s\n", runDir);

    report = struct('runDir', runDir, 'tests', tests, 'rounds', rounds, 'passed', failed == 0);
end

function tests = add(tests, id, check, ok, detail)
    if isstring(ok)
        result = ok;
    elseif ok
        result = "PASS";
    else
        result = "FAIL";
    end
    tests(end + 1, :) = {string(id), string(check), result, string(detail)};
end

function plotResults(runDir, rounds, R)
    fig = figure('Visible', 'off', 'Color', 'w', 'Position', [100 100 1100 420]);
    try
        theme(fig, "light");   % R2025a+ defaults to dark in batch mode
    catch
    end

    subplot(1, 2, 1);
    semilogy(rounds.round, rounds.referenceGap, '-k', 'LineWidth', 1.5); hold on;
    semilogy(rounds.round, rounds.dualityGap, 'or', 'MarkerSize', 8, 'LineWidth', 1.5);
    grid on; box on;
    xlabel('Round'); ylabel('Duality gap (log scale)');
    xticks(1:R);
    legend('K = 3 reference', 'Three-node A/B/C (software messages)', 'Location', 'northeast');
    title('Duality gap per round');

    subplot(1, 2, 2);
    semilogy(rounds.elapsedParallel_s, rounds.dualityGap, '-or', 'LineWidth', 1.5);
    grid on; box on;
    xlabel('Elapsed time, parallel model (s)'); ylabel('Duality gap (log scale)');
    title('Duality gap vs. time');

    exportgraphics(fig, fullfile(runDir, 'convergence.png'), 'Resolution', 150);
    savefig(fig, fullfile(runDir, 'convergence.fig'));
    close(fig);
end
