function mlv_verify()
% mlv_verify  Independent consistency checks of the saved results.
    P = mlv_paths();
    rd = @(f) readtable(fullfile(P.resDir, f), 'TextType', 'string');
    chk = {};
    function add(name, ok, detail)
        chk(end + 1, :) = {string(name), logical(ok), string(detail)};
        fprintf('%-80s %s  %s\n', name, string(pass(ok)), detail);
    end

    V0 = rd('V0_bit_identity.csv');
    add('V0: driver == saved Kali simulation (wA, wB, alphaA, alphaB), rounds 1-5', ...
        all(all(V0{:, ["wA_eq_SIM", "wB_eq_SIM", "alphaA_eq_SIM", "alphaB_eq_SIM"]} == 1)), '');
    add('V0: driver == 10-23 hardware wB (Kali), alphaA, alphaB; wA within 1e-12 rel', ...
        all(all(V0{:, ["wB_eq_RF", "alphaA_eq_RF", "alphaB_eq_RF"]} == 1)) && max(V0.wA_maxRelDiff_RF) < 1e-12, ...
        sprintf('max rel diff wA %.2e', max(V0.wA_maxRelDiff_RF)));

    V1 = rd('V1_saved_model_eval.csv');
    ok = all(abs(V1.accuracy - (V1.TP + V1.TN) ./ V1.n) < 1e-12) && all(V1.TP + V1.FN + V1.FP + V1.TN == V1.n);
    add('V1: accuracy = (TP+TN)/n and counts sum to n', ok, '');

    S = load(fullfile(P.resDir, 'V2_split_indices.mat'));
    cls = rd('V2_class_distribution.csv');
    add('V2: train/test disjoint and cover all rows', ~any(S.tr & S.te) && all(S.tr | S.te), ...
        sprintf('%d train, %d test', nnz(S.tr), nnz(S.te)));
    add('V2: stratified (train and test positive fractions within 1e-4)', ...
        abs(cls.positiveFraction(2) - cls.positiveFraction(3)) < 1e-4, ...
        sprintf('%.5f vs %.5f', cls.positiveFraction(2), cls.positiveFraction(3)));

    V4 = rd('V4_classification_table.csv');
    acc = (V4.TP + V4.TN) ./ V4.nTest;
    bal = (V4.TP ./ (V4.TP + V4.FN) + V4.TN ./ (V4.TN + V4.FP)) / 2;
    add('V4: accuracy and balanced accuracy recomputed from confusion counts', ...
        max(abs(acc - V4.testAccuracy)) < 1e-12 && max(abs(bal - V4.testBalancedAccuracy)) < 1e-12, '');
    add('V4: confusion counts sum to n_test for every model', all(V4.TP + V4.FN + V4.FP + V4.TN == V4.nTest), '');

    F = load(fullfile(P.resDir, 'V4_final_test_scores.mat'));
    sp = @(s) 2 * (s >= 0) - 1;
    V3 = rd('V3_ddca_heldout_per_round_P1_trainOnlyMinMax.csv');
    R = height(V3);
    rowD = V4(V4.preprocessing == "P1_trainOnlyMinMax" & V4.model == "DDCA two-node (unchanged), round " + R, :);
    add('V4: DDCA final accuracy recomputed from saved test scores', ...
        abs(mean(sp(F.ddca) == F.yte) - rowD.testAccuracy) < 1e-12, sprintf('%.6f', mean(sp(F.ddca) == F.yte)));
    rowR = V4(contains(V4.model, "train-only 5-fold CV"), :);
    add('V4: reference SVM accuracy recomputed from saved predictions', ...
        abs(mean(F.refPred == F.yte) - rowR.testAccuracy) < 1e-12, sprintf('%.6f', mean(F.refPred == F.yte)));
    add('V3: per-round confusion counts sum to n_test', all(V3.TP + V3.FN + V3.FP + V3.TN == rowD.nTest), '');
    add('V3: last-round row equals classification table', abs(V3.testAccuracy(end) - rowD.testAccuracy) < 1e-12, '');

    C1 = rd('C1_objectives_full_data_K2.csv');
    sim = readtable(P.simCombined);
    add('C1: rounds 1-5 reported gap equal the saved simulation gaps', ...
        max(abs(C1.gapReported_Ptilde_minus_D(1:5) - sim.dualityGap(1:5))) < 1e-15, ...
        sprintf('max diff %.2e', max(abs(C1.gapReported_Ptilde_minus_D(1:5) - sim.dualityGap(1:5)))));
    add('C1: weak duality, valid gap >= 0 every round', all(C1.gapValid_PwAlpha_minus_D >= -1e-12), ...
        sprintf('min %.3e', min(C1.gapValid_PwAlpha_minus_D)));
    add('C1: alpha feasible (0 <= alpha <= 1/m) every round', all(C1.alphaFeasible), '');
    add('C1: D(alpha) non-decreasing over rounds', all(diff(C1.D) >= -1e-15), '');
    add('C1: every visited coordinate sits at the upper bound 1/m', ...
        max(abs(C1.fractionAtUpperBound - C1.visitedFraction)) < 1e-12, '');
    d = max(abs(C1.gapValid_PwAlpha_minus_D - (1 - C1.visitedFraction)));
    add('C1: valid gap equals 1 - visited fraction (|diff| < 1e-6)', d < 1e-6, sprintf('max |diff| %.3e', d));
    d2 = max(abs(C1.visitedFraction - C1.predictedCoverage));
    add('C2: visited fraction matches coverage prediction (|diff| < 0.005)', d2 < 0.005, sprintf('max |diff| %.3e', d2));

    C3 = rd('C3_centralized_vs_distributed.csv');
    add('C3: K=2 column equals C1 values', max(abs(C3.K2_PwImpl_minus_D - C1.gapBound_PwImpl_minus_D)) == 0, '');

    T = cell2table(chk, 'VariableNames', {'check', 'pass', 'detail'});
    writetable(T, fullfile(P.resDir, 'VERIFY_results.csv'));
    fprintf('\n%d of %d checks passed\n', nnz(T.pass), height(T));
end

function s = pass(ok)
    if ok, s = "PASS"; else, s = "FAIL"; end
end
