function mlv_stage_V0V1()
% V0: the stand-alone driver must reproduce the saved two-node results bit for bit.
% V1: evaluate the SAVED round-5 model of the 10-23 hardware baseline on the data the
%     original experiment trained on (NOT an independent held-out test).

    P = mlv_paths();
    logFile = fullfile(P.resDir, 'V0V1_log.txt');
    diary(logFile); cleanup = onCleanup(@() diary('off'));
    fprintf('V0/V1 started %s, MATLAB %s\n', string(datetime('now')), version);

    cfg = ddca2_config("A");
    ds = ddca2_loadDataset(cfg);          % reads the existing cache only
    A = ds.A; y = ds.y0; m = ds.m; lambda = cfg.lambda; H = cfg.H;
    seeds = [cfg.rngSeed.A, cfg.rngSeed.B];
    fprintf('Dataset: n=%d m=%d split=%d lambda=%g H=%d seeds=[%d %d]\n', ...
        ds.n, m, ds.splitPoint, lambda, H, seeds);

    %% V0
    drv = mlv_driverK2(A, y, lambda, H, 5, ds.splitPoint, seeds, []);
    simA = loadResult(P.simA); simB = loadResult(P.simB);
    rfA = loadResult(P.rfA);   rfB = loadResult(P.rfB);
    simGap = readtable(P.simCombined); rfGap = readtable(P.rfCombined);

    rows = {};
    for r = 1:5
        o = mlv_objectives(A, lambda, drv.wA(:, r), [drv.alphaA5{r}; drv.alphaB5{r}]);
        rows(end + 1, :) = {r, ...
            isequal(drv.wA(:, r), simA.history.w(:, r)), isequal(drv.wB(:, r), simB.history.w(:, r)), ...
            isequal(drv.alphaA5{r}, full(simA.history.alpha{r})), isequal(drv.alphaB5{r}, full(simB.history.alpha{r})), ...
            isequal(drv.wA(:, r), rfA.history.w(:, r)), isequal(drv.wB(:, r), rfB.history.w(:, r)), ...
            isequal(drv.alphaA5{r}, full(rfA.history.alpha{r})), isequal(drv.alphaB5{r}, full(rfB.history.alpha{r})), ...
            max(abs(drv.wA(:, r) - rfA.history.w(:, r))) / max(abs(rfA.history.w(:, r))), ...
            o.gap_reported, simGap.dualityGap(r), abs(o.gap_reported - simGap.dualityGap(r)), ...
            rfGap.dualityGap(r), abs(o.gap_reported - rfGap.dualityGap(r))}; %#ok<AGROW>
    end
    V0 = cell2table(rows, 'VariableNames', {'round', ...
        'wA_eq_SIM', 'wB_eq_SIM', 'alphaA_eq_SIM', 'alphaB_eq_SIM', ...
        'wA_eq_RF', 'wB_eq_RF', 'alphaA_eq_RF', 'alphaB_eq_RF', 'wA_maxRelDiff_RF', ...
        'reportedGap_driver', 'reportedGap_SIM_csv', 'absDiff_SIM', ...
        'reportedGap_RF_csv', 'absDiff_RF'});
    writetable(V0, fullfile(P.resDir, 'V0_bit_identity.csv'));
    disp(V0);
    simEqual = all(all(table2array(V0(:, 2:5))));
    rfExceptWA = all(all(table2array(V0(:, 7:9))));
    allEqual = simEqual && rfExceptWA && max(V0.wA_maxRelDiff_RF) < 1e-12;
    fprintf('V0 RESULT: bit-identical to saved Kali SIMULATION (wA, wB, alphaA, alphaB) in all 5 rounds: %d\n', simEqual);
    fprintf('V0 RESULT: bit-identical to 10-23 HARDWARE run for wB (Kali), alphaA, alphaB: %d\n', rfExceptWA);
    fprintf('V0 RESULT: hardware node A w (computed on Windows) differs by max relative %.3e (floating-point rounding)\n', max(V0.wA_maxRelDiff_RF));
    fprintf('V0 RESULT: max |reported gap - saved CSV| = %.3e (SIM), %.3e (RF)\n', ...
        max(V0.absDiff_SIM), max(V0.absDiff_RF));
    if ~allEqual
        error('V0 failed: driver does not reproduce the saved models. Stopping.');
    end

    %% V1  (training data of the original experiment)
    w5 = rfA.history.w(:, 5);
    alphaFull = [full(rfA.history.alpha{5}); full(rfB.history.alpha{5})];
    score = (A' * w5) * m .* y;           % = x_i' w  (lambda = 1; A_i = y_i x_i / (lambda m))
    pred = sign(score); pred(pred == 0) = 1;
    visited = alphaFull > 0;
    sets = {'all 581008 training points', true(m, 1); ...
            'visited points (alpha_i > 0)', visited; ...
            'unvisited points (alpha_i = 0)', ~visited};
    majority = sign(sum(y)); if majority == 0, majority = 1; end
    rows = {};
    for k = 1:size(sets, 1)
        idx = sets{k, 2};
        s = mlv_metrics(y(idx), pred(idx), score(idx));
        b = mlv_metrics(y(idx), repmat(majority, nnz(idx), 1), []);
        rows(end + 1, :) = {"TRAINING DATA of original experiment (not held-out)", sets{k, 1}, s.n, ...
            s.accuracy, s.balancedAccuracy, s.AUC, s.TP, s.FN, s.FP, s.TN, s.predictedPositiveFraction, ...
            mean(y(idx) == 1), b.accuracy}; %#ok<AGROW>
    end
    V1 = cell2table(rows, 'VariableNames', {'dataLabel', 'subset', 'n', 'accuracy', ...
        'balancedAccuracy', 'AUC', 'TP', 'FN', 'FP', 'TN', 'predictedPositiveFraction', ...
        'truePositiveFraction', 'majorityClassAccuracy'});
    writetable(V1, fullfile(P.resDir, 'V1_saved_model_eval.csv'));
    disp(V1);
    fprintf('V1 model: 10-23 hardware baseline, node A, round 5, ||w|| = %.4e, visited %d of %d\n', ...
        norm(w5), nnz(visited), m);
    fprintf('V0/V1 finished %s\n', string(datetime('now')));
end

function r = loadResult(file)
    S = load(file);
    f = fieldnames(S);
    r = S.(f{1});
end
