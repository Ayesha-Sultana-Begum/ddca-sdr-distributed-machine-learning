function mlnc_extract_evaluate(outDir)
% mlnc_extract_evaluate  READ-ONLY extraction and evaluation of the saved
% hardware DDCA models (two USRP N210 nodes, Oct 23 - Nov 16, 2026).
%
% Reads (never writes): the run folders listed in inputs/run_list_all_valid_hardware_runs.csv,
% the training-matrix cache ddca2_covtype_A_matrix.mat, and the 11-11 split file.
% Writes only into outDir/data and outDir/logs.
%
% For every committed round r of every run it records:
%   - the elapsed time, defined exactly as the validated pipeline
%     (ddca2_noiseStudyOffline: cumsum(computeTime + commTime) of node A),
%     and the wall-clock time from the same zero (committedAt timestamps);
%   - the reported duality gap  P~(wA) - D(alpha), same formula as the pipeline;
%   - classification accuracy of node A's committed model w_r (and node B's)
%     on three evaluation sets (see EVALUATION SETS below);
%   - bit-identity of w_r with the 10-23 baseline.
% Round 0 is the initial state w = 0 (all scores 0, predicted +1 by convention).
%
% EVALUATION SETS
%   UNUSED_TEST : examples in the 11-11 software test split (te) whose dual variable
%                 alpha_i is 0 in every hardware run through round 5, so they never
%                 entered any hardware model (w is a combination of examples with alpha_i > 0).
%   TEST_SPLIT  : the full 11-11 test split (116,201). NOT held out for hardware runs,
%                 which trained on all 581,008 examples.
%   ALL         : all 581,008 training examples (training accuracy).

    runs = readtable(fullfile(outDir, 'inputs', 'run_list_all_valid_hardware_runs.csv'), ...
        'TextType', 'string', 'Delimiter', ',');
    % Public-repository layout: the cache is written by two_node_hardware/ddca2_loadDataset,
    % the split and score files by analysis/ml_validation (mlv_stage_main).
    publicRoot = fileparts(fileparts(fileparts(mfilename('fullpath'))));
    cacheFile = fullfile(publicRoot, 'two_node_hardware', 'data', 'ddca2_covtype_A_matrix.mat');
    splitFile = fullfile(publicRoot, 'analysis', 'ml_validation', 'results', 'V2_split_indices.mat');
    scoreFile = fullfile(publicRoot, 'analysis', 'ml_validation', 'results', 'V4_final_test_scores.mat');

    logFile = fullfile(outDir, 'logs', 'mlnc_extract_evaluate_log.txt');
    diary(logFile);
    cleanup = onCleanup(@() diary('off'));
    fprintf('mlnc_extract_evaluate started %s, MATLAB %s\n', string(datetime('now')), version);

    S = load(cacheFile, 'ds');
    ds = S.ds;
    A = ds.A; y = ds.y0; m = ds.m; lambda = ds.lambda; sp = ds.splitPoint;
    fprintf('dataset: n=%d m=%d lambda=%g splitPoint=%d, positive fraction %.6f\n', ...
        ds.n, m, lambda, sp, mean(y == 1));
    assert(lambda == 1 && m == 581008 && ds.n == 54);
    X = A .* y.' * (lambda * m);          % unit-norm feature rows x_i (columns here)
    rowNorm = sqrt(sum(X .^ 2, 1));
    fprintf('feature-vector norms: min %.15f max %.15f (expected 1)\n', min(rowNorm), max(rowNorm));

    dualFn = @(alpha) sum(alpha) - 1 / (2 * lambda) * norm(A * alpha)^2;
    primalFn = @(w) (lambda / 2) * (w' * w) + 1 / m * sum(max(0, 1 - lambda * m * (A' * w)));

    sp11 = load(splitFile, 'te', 'tr');
    te = sp11.te(:);
    assert(numel(te) == m && nnz(te) == 116201);

    %% Pass 1: load every run
    R = struct([]);
    for k = 1:height(runs)
        r = runs(k, :);
        fA = fullfile(r.dirA, r.prefixA + "_result.mat");
        fB = fullfile(r.dirB, r.prefixB + "_result.mat");
        nA = load(fA, 'nodeResult'); nA = nA.nodeResult;
        nB = load(fB, 'nodeResult'); nB = nB.nodeResult;
        hA = nA.history; hB = nB.history;
        kA = numel(hA.round); kB = numel(hB.round);
        kc = min(kA, kB);
        assert(isequal(hA.round(1:kc), hB.round(1:kc)) && isequal(hA.round(:)', 1:kA));
        Q = struct();
        Q.runId = r.runId; Q.condition = r.condition; Q.date = string(r.sessionDate);
        Q.statusA = string(nA.status); Q.statusB = string(nB.status);
        Q.msgA = string(nA.message);
        Q.committedA = kA; Q.committedB = kB; Q.common = kc;
        Q.wA = hA.w(:, 1:kc); Q.wB = hB.w(:, 1:kc);
        Q.alphaFull = cell(kc, 1);
        for j = 1:kc
            Q.alphaFull{j} = [full(hA.alpha{j}); full(hB.alpha{j})];
        end
        Q.compute = hA.computeTime(1:kc); Q.comm = hA.commTime(1:kc);
        Q.attempts = hA.attempts(1:kc);
        Q.committedAt = string(hA.committedAt(1:kc));
        % time zero = start of round-1 computation at node A (pipeline convention)
        if kA >= 1
            tc1 = datetime(Q.committedAt(1), 'InputFormat', 'yyyy-MM-dd HH:mm:ss.SSS');
            Q.t0 = tc1 - seconds(Q.comm(1) + Q.compute(1));
            Q.t0source = "committedAt(1) - commTime(1) - computeTime(1)";
        else
            st = load(fullfile(r.dirA, 'ddca2_state_A.mat'), 'state');
            pend = st.state.pending;
            assert(pend.round == 1, 'pending round is not 1');
            Q.t0 = pend.createdAt - seconds(pend.computeTime);
            Q.t0source = "state_A.pending.createdAt - pending.computeTime (round 1)";
        end
        % end of node A's protocol = end of its last logged phase
        ev = readtable(fullfile(r.dirA, r.prefixA + "_events.csv"), 'TextType', 'string', 'Delimiter', ',');
        evTime = ev.time(end);
        if isduration(evTime)
            tLast = datetime(Q.date, 'InputFormat', 'yyyy-MM-dd') + evTime;
        else
            tLast = datetime(Q.date + " " + string(evTime), 'InputFormat', 'yyyy-MM-dd HH:mm:ss.SSS');
        end
        Q.tEnd = seconds(tLast - Q.t0);
        Q.lastEvent = strjoin(fillmissing(string([ev.phase(end), ev.kind(end), ev.result(end)]), 'constant', ""), "/");
        Q.nEvents = height(ev);
        R = [R; Q]; %#ok<AGROW>
        fprintf('%-8s A:%-6s %d committed  B:%-6s %d committed  t0 %s  end %.2f s  last event %s\n', ...
            Q.runId, Q.statusA, kA, Q.statusB, kB, string(Q.t0, 'HH:mm:ss.SSS'), Q.tEnd, Q.lastEvent);
    end

    %% Evaluation sets
    base = R(strcmp([R.runId], "baseline"));
    visitedAny = false(m, 1);
    for k = 1:numel(R)
        for j = 1:R(k).common
            visitedAny = visitedAny | (R(k).alphaFull{j} > 0);
        end
    end
    unused = te & ~visitedAny;
    sets = struct('name', {"UNUSED_TEST", "TEST_SPLIT", "ALL"}, 'mask', {unused, te, true(m, 1)});
    fprintf('evaluation sets: UNUSED_TEST %d, TEST_SPLIT %d, ALL %d; examples used by any hardware model: %d\n', ...
        nnz(unused), nnz(te), m, nnz(visitedAny));
    setRows = {};
    for s = 1:numel(sets)
        msk = sets(s).mask;
        setRows(end + 1, :) = {sets(s).name, nnz(msk), mean(y(msk) == 1), nnz(msk & (1:m)' <= sp), nnz(msk & (1:m)' > sp)}; %#ok<AGROW>
    end
    % reference linear SVM of 11-11 (software, trained on the 80% train split) on the same subsets
    F = load(scoreFile, 'yte', 'refPred', 'ddca');
    teIdx = find(te);
    assert(isequal(F.yte, y(teIdx)), 'test labels differ from cache');
    inUnused = unused(teIdx);
    refAccUnused = mean(F.refPred(inUnused) == F.yte(inUnused));
    refAccTest = mean(F.refPred == F.yte);
    fprintf('reference SVM (11-11, software) accuracy: TEST_SPLIT %.6f, UNUSED_TEST subset %.6f\n', refAccTest, refAccUnused);
    setT = cell2table(setRows, 'VariableNames', {'evalSet', 'n', 'positiveFraction', 'nInNodeAPart', 'nInNodeBPart'});
    setT.majorityAccuracy = max(setT.positiveFraction, 1 - setT.positiveFraction);
    setT.referenceSVM_11_11_software = [refAccUnused; refAccTest; NaN];
    writetable(setT, fullfile(outDir, 'data', 'evaluation_sets.csv'));

    %% Pass 2: per round metrics
    rows = {};
    wRows = {};
    for k = 1:numel(R)
        Q = R(k);
        elapsed = cumsum(Q.compute + Q.comm);
        for j = 0:Q.common
            if j == 0
                wA = zeros(ds.n, 1); wB = wA; alphaFull = zeros(m, 1);
                tEl = 0; tWall = 0; att = NaN; gap = NaN; identA = NaN; relDiff = NaN;
                kind = "initial state (w = 0)";
            else
                wA = Q.wA(:, j); wB = Q.wB(:, j); alphaFull = Q.alphaFull{j};
                tEl = elapsed(j);
                tc = datetime(Q.committedAt(j), 'InputFormat', 'yyyy-MM-dd HH:mm:ss.SSS');
                tWall = seconds(tc - Q.t0);
                att = Q.attempts(j);
                gap = primalFn(wA) - dualFn(alphaFull);
                identA = isequal(wA, base.wA(:, j));
                relDiff = norm(wA - base.wA(:, j)) / norm(base.wA(:, j));
                kind = "committed round";
                wRows(end + 1, :) = [{Q.runId, j}, num2cell(wA')]; %#ok<AGROW>
            end
            sA = (A' * wA) * (lambda * m) .* y;     % = x_i' wA
            sB = (A' * wB) * (lambda * m) .* y;
            pA = sign(sA); pA(pA == 0) = 1;
            pB = sign(sB); pB(pB == 0) = 1;
            met = zeros(1, 0);
            for s = 1:numel(sets)
                msk = sets(s).mask;
                yy = y(msk); pp = pA(msk);
                acc = mean(pp == yy);
                bal = (mean(pp(yy == 1) == 1) + mean(pp(yy == -1) == -1)) / 2;
                met = [met, acc, bal]; %#ok<AGROW>
            end
            accB = mean(pB(unused) == y(unused));
            agree = mean(pA == pB);
            rows(end + 1, :) = [{Q.runId, Q.condition, Q.date, j, kind, tEl, tWall, att, att - 1, gap}, ...
                num2cell(met), {accB, agree, nnz(alphaFull > 0), identA, relDiff, norm(wA)}]; %#ok<AGROW>
        end
    end
    T = cell2table(rows, 'VariableNames', {'runId', 'condition', 'sessionDate', 'round', 'state', ...
        'elapsed_s', 'wallclock_s', 'attemptsA', 'retransmissionsA', 'reportedDualityGap', ...
        'acc_UNUSED_TEST', 'balAcc_UNUSED_TEST', 'acc_TEST_SPLIT', 'balAcc_TEST_SPLIT', ...
        'acc_ALL', 'balAcc_ALL', 'accNodeB_UNUSED_TEST', 'predictionAgreementAB_ALL', ...
        'examplesUsed_alphaPositive', 'wA_bitIdenticalToBaseline', 'wA_relDiffToBaseline', 'normWA'});
    writetable(T, fullfile(outDir, 'data', 'per_round_hardware_models.csv'));

    W = cell2table(wRows, 'VariableNames', [{'runId', 'round'}, compose('w%02d', 1:ds.n)]);
    writetable(W, fullfile(outDir, 'data', 'committed_model_weights_nodeA.csv'));

    %% Per-run endpoints
    eRows = {};
    for k = 1:numel(R)
        Q = R(k);
        eRows(end + 1, :) = {Q.runId, Q.condition, Q.date, Q.statusA, Q.statusB, Q.committedA, Q.committedB, ...
            Q.common, Q.tEnd, Q.lastEvent, Q.t0source, Q.msgA}; %#ok<AGROW>
    end
    E = cell2table(eRows, 'VariableNames', {'runId', 'condition', 'sessionDate', 'statusA', 'statusB', ...
        'committedA', 'committedB', 'committedBoth', 'nodeA_protocolEnd_s', 'nodeA_lastEvent', ...
        'timeZeroSource', 'nodeA_message'});
    writetable(E, fullfile(outDir, 'data', 'run_endpoints.csv'));

    %% Visited-set identity across runs
    vRows = {};
    for k = 1:numel(R)
        for j = 1:R(k).common
            vRows(end + 1, :) = {R(k).runId, j, isequal(R(k).alphaFull{j} > 0, base.alphaFull{j} > 0), ...
                max(abs(R(k).alphaFull{j} - base.alphaFull{j}))}; %#ok<AGROW>
        end
    end
    V = cell2table(vRows, 'VariableNames', {'runId', 'round', 'sameExamplesUsedAsBaseline', 'maxAbsAlphaDiffToBaseline'});
    writetable(V, fullfile(outDir, 'data', 'alpha_identity_vs_baseline.csv'));
    fprintf('all runs use exactly the baseline examples in every common round: %d\n', all(V.sameExamplesUsedAsBaseline));
    fprintf('mlnc_extract_evaluate finished %s\n', string(datetime('now')));
end
