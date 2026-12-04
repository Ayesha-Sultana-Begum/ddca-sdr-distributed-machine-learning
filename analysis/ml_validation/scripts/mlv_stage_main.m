function mlv_stage_main(R)
% V2-V4 (held-out classification) and C1-C3 (convergence). Software only.
% The DDCA update (local_SVM + two-node aggregation), lambda, H and seeds are
% unchanged; only the data given to it (training split) differs in V3.

    if nargin < 1, R = 300; end
    P = mlv_paths();
    diary(fullfile(P.resDir, 'MAIN_log.txt')); cleanup = onCleanup(@() diary('off'));
    fprintf('MAIN started %s, rounds R = %d\n', string(datetime('now')), R);

    cfg = ddca2_config("A");
    lambda = cfg.lambda; H = cfg.H; seeds = [cfg.rngSeed.A, cfg.rngSeed.B];

    %% Raw data, same steps as ddca2_loadDataset / main.m
    [labels, feats] = ddca2_readDataset(cfg);
    y = (labels ~= 2) - 1 * (labels == 2);
    Xraw = full(feats);
    clear feats labels
    Xraw(end-3:end, :) = []; y(end-3:end) = [];       % original: Dataset(end-3:end,:) = []
    [m, n] = size(Xraw);
    if n ~= 54, error('Expected 54 features, got %d', n); end
    X0 = rowNormalize(Xraw);                          % original preprocessing

    ds = ddca2_loadDataset(cfg);
    A0 = (1 / (lambda * m)) * X0.'; A0 = A0 .* y.';
    fprintf('Check: A rebuilt from the dataset file equals the cached A used by all runs: %d (max abs diff %.3e)\n', ...
        isequal(A0, ds.A), max(abs(A0(:) - ds.A(:))));
    clear ds

    %% V2: stratified 80/20 split, fixed seed
    splitSeed = 20261111;
    rng(splitSeed, 'twister');
    cvp = cvpartition(y, 'HoldOut', 0.2, 'Stratify', true);
    tr = training(cvp); te = test(cvp);
    save(fullfile(P.resDir, 'V2_split_indices.mat'), 'tr', 'te', 'splitSeed');
    fprintf('Split: %d train, %d test, overlap %d\n', nnz(tr), nnz(te), nnz(tr & te));

    trIdx = find(tr);
    mtr = numel(trIdx); splitTr = round(mtr / 2);
    nodeA = trIdx(1:splitTr); nodeB = trIdx(splitTr + 1:end);
    groups = {'full dataset (581008)', true(m, 1); 'train', tr; 'test', te; ...
        'train, node A part (first half, file order)', ismember((1:m)', nodeA); ...
        'train, node B part (second half, file order)', ismember((1:m)', nodeB)};
    clsDist = table('Size', [0 4], 'VariableTypes', {'string', 'double', 'double', 'double'}, ...
        'VariableNames', {'set', 'n', 'positiveFraction', 'negativeFraction'});
    for k = 1:size(groups, 1)
        g = groups{k, 2};
        clsDist(end + 1, :) = {groups{k, 1}, nnz(g), mean(y(g) == 1), mean(y(g) == -1)}; %#ok<AGROW>
    end
    writetable(clsDist, fullfile(P.resDir, 'V2_class_distribution.csv')); disp(clsDist);

    %% V2: training-only preprocessing (P1) vs original (P0)
    mn = min(Xraw(tr, :), [], 1); mx = max(Xraw(tr, :), [], 1);
    span = mx - mn; constantOnTrain = span == 0; span(constantOnTrain) = 1;
    Z = (Xraw - mn) ./ span;
    X1 = rowNormalize(Z);
    pe = table((1:n)', mn', mx', constantOnTrain', ...
        min(Xraw(te, :), [], 1)', max(Xraw(te, :), [], 1)', ...
        'VariableNames', {'feature', 'trainMin', 'trainMax', 'constantOnTrain', 'testMin', 'testMax'});
    writetable(pe, fullfile(P.resDir, 'V2_preprocessing_parameters.csv'));
    zTe = Z(te, :);
    fprintf(['Training-only min-max (applied on top of the provider [0,1] scaling): features with train min ~= 0: %d, ' ...
        'train max ~= 1: %d, constant on train: %d; test entries outside [0,1]: %d of %d; ' ...
        'max |Z - provider-scaled| = %.4g; zero-norm rows: %d\n'], ...
        nnz(mn ~= 0), nnz(mx ~= 1), nnz(constantOnTrain), nnz(zTe < 0 | zTe > 1), numel(zTe), ...
        max(abs(Z(:) - Xraw(:))), nnz(all(X1 == 0, 2)));
    clear Z zTe

    %% V3: unchanged DDCA on the training split, both preprocessings
    variants = {'P1_trainOnlyMinMax', X1; 'P0_originalPreprocessing', X0};
    summary = {};
    for v = 1:size(variants, 1)
        name = variants{v, 1}; X = variants{v, 2};
        Xtr = X(tr, :); ytr = y(tr); Xte = X(te, :); yte = y(te);
        A = (1 / (lambda * mtr)) * Xtr.'; A = A .* ytr.';
        rec = struct('acc', zeros(R, 1), 'bal', zeros(R, 1), 'auc', zeros(R, 1), ...
            'trainAcc', zeros(R, 1), 'cm', zeros(R, 4), 'posFrac', zeros(R, 1), ...
            'D', zeros(R, 1), 'gapValid', zeros(R, 1), 'gapReported', zeros(R, 1), ...
            'gapBound', zeros(R, 1), 'visited', zeros(R, 1), 'normW', zeros(R, 1));
        drv = mlv_driverK2(A, ytr, lambda, H, R, splitTr, seeds, @perRound); %#ok<NASGU>

        aStar = ones(mtr, 1) / mtr; wStar = A * aStar / lambda;
        oStar = mlv_objectives(A, lambda, wStar, aStar);
        fprintf('[%s] closed-form optimum alpha*=1/m: max margin A''w* = %.3e (< 1 means every hinge active), P(w*) - D(alpha*) = %.3e, D* = %.15f\n', ...
            name, max(A' * wStar), oStar.gap_valid, oStar.D);

        T = table((1:R)', rec.acc, rec.bal, rec.auc, rec.trainAcc, rec.posFrac, ...
            rec.cm(:, 1), rec.cm(:, 2), rec.cm(:, 3), rec.cm(:, 4), ...
            rec.D, oStar.D - rec.D, rec.gapValid, rec.gapBound, rec.gapReported, rec.visited, rec.normW, ...
            'VariableNames', {'round', 'testAccuracy', 'testBalancedAccuracy', 'testAUC', 'trainAccuracy', ...
            'testPredictedPositiveFraction', 'TP', 'FN', 'FP', 'TN', 'D', 'Dstar_minus_D', ...
            'gapValid_PwAlpha_minus_D', 'gapBound_PwImpl_minus_D', 'gapReported_Ptilde_minus_D', ...
            'visitedFraction', 'normW_A'});
        writetable(T, fullfile(P.resDir, "V3_ddca_heldout_per_round_" + name + ".csv"));

        sStar = mlv_metrics(yte, signPlus(Xte * wStar), Xte * wStar);
        summary(end + 1, :) = {name, "DDCA two-node (unchanged), round " + R, sStar.n, ...
            rec.acc(R), rec.bal(R), rec.auc(R), rec.cm(R, 1), rec.cm(R, 2), rec.cm(R, 3), rec.cm(R, 4), ...
            rec.trainAcc(R), NaN}; %#ok<AGROW>
        for rr = [1 5 50]
            summary(end + 1, :) = {name, "DDCA two-node (unchanged), round " + rr, sStar.n, ...
                rec.acc(rr), rec.bal(rr), rec.auc(rr), rec.cm(rr, 1), rec.cm(rr, 2), rec.cm(rr, 3), rec.cm(rr, 4), ...
                rec.trainAcc(rr), NaN}; %#ok<AGROW>
        end
        summary(end + 1, :) = {name, "Closed-form optimum of the implemented problem (alpha_i = 1/m)", sStar.n, ...
            sStar.accuracy, sStar.balancedAccuracy, sStar.AUC, sStar.TP, sStar.FN, sStar.FP, sStar.TN, ...
            trainAccOf(Xtr, ytr, wStar), NaN}; %#ok<AGROW>

        if v == 1
            %% V4: majority class and reference SVM (P1 features, same split)
            maj = sign(sum(ytr)); if maj == 0, maj = 1; end
            sMaj = mlv_metrics(yte, repmat(maj, numel(yte), 1), []);
            summary(end + 1, :) = {name, sprintf("Majority class of training set (%+d)", maj), sMaj.n, ...
                sMaj.accuracy, sMaj.balancedAccuracy, sMaj.AUC, sMaj.TP, sMaj.FN, sMaj.FP, sMaj.TN, ...
                mean(ytr == maj), NaN}; %#ok<AGROW>

            grid = 10 .^ (-8:-2);
            rng(1, 'twister');
            solver = 'dual';
            try
                cvm = fitclinear(Xtr, ytr, 'Learner', 'svm', 'Regularization', 'ridge', ...
                    'Solver', solver, 'Lambda', grid, 'KFold', 5);
            catch e
                fprintf('dual solver failed (%s); using sgd\n', e.message);
                solver = 'sgd'; rng(1, 'twister');
                cvm = fitclinear(Xtr, ytr, 'Learner', 'svm', 'Regularization', 'ridge', ...
                    'Solver', solver, 'Lambda', grid, 'KFold', 5);
            end
            fprintf('Reference SVM solver: %s\n', solver);
            cvLoss = kfoldLoss(cvm);
            [~, best] = min(cvLoss);
            writetable(table(grid', cvLoss(:), 'VariableNames', {'lambda', 'cvErrorTrainOnly5fold'}), ...
                fullfile(P.resDir, 'V4_reference_svm_cv.csv'));
            fprintf('Reference SVM 5-fold CV error on TRAINING data: %s; chosen lambda = %g\n', ...
                mat2str(cvLoss, 4), grid(best));
            rng(1, 'twister');
            ref = fitclinear(Xtr, ytr, 'Learner', 'svm', 'Regularization', 'ridge', ...
                'Solver', solver, 'Lambda', grid(best));
            [sRef, trRef] = evalModel(ref, Xtr, ytr, Xte, yte);
            summary(end + 1, :) = {name, sprintf("Reference linear SVM (fitclinear, hinge, ridge, bias, lambda=%g by train-only 5-fold CV)", grid(best)), ...
                sRef.n, sRef.accuracy, sRef.balancedAccuracy, sRef.AUC, sRef.TP, sRef.FN, sRef.FP, sRef.TN, trRef, grid(best)}; %#ok<AGROW>

            lamImpl = lambda^3 * mtr^2;
            try
                rng(1, 'twister');
                refImpl = fitclinear(Xtr, ytr, 'Learner', 'svm', 'Regularization', 'ridge', ...
                    'Solver', solver, 'Lambda', lamImpl);
                [sImp, trImp] = evalModel(refImpl, Xtr, ytr, Xte, yte);
                summary(end + 1, :) = {name, sprintf("Reference SVM at the implemented effective regularization (lambda^3 m^2 = %.3g, with bias)", lamImpl), ...
                    sImp.n, sImp.accuracy, sImp.balancedAccuracy, sImp.AUC, sImp.TP, sImp.FN, sImp.FP, sImp.TN, trImp, lamImpl}; %#ok<AGROW>
            catch e
                fprintf('fitclinear at lambda %.3g failed: %s\n', lamImpl, e.message);
            end
            finalScores = struct('yte', yte, 'ddca', Xte * drv.wA(:, R), 'wStar', Xte * wStar);
            [~, sc] = predict(ref, Xte); finalScores.ref = sc(:, ref.ClassNames == 1);
            finalScores.refPred = predict(ref, Xte);
            save(fullfile(P.resDir, 'V4_final_test_scores.mat'), '-struct', 'finalScores');
        end
    end
    S = cell2table(summary, 'VariableNames', {'preprocessing', 'model', 'nTest', 'testAccuracy', ...
        'testBalancedAccuracy', 'testAUC', 'TP', 'FN', 'FP', 'TN', 'trainAccuracy', 'lambdaUsed'});
    writetable(S, fullfile(P.resDir, 'V4_classification_table.csv'));
    disp(S(:, [1 2 4 5 6 11]));

    %% C1/C2: original problem (all 581008 points, as in the thesis runs), K = 2, R rounds
    A = A0; clear X1
    c1 = struct('D', zeros(R, 1), 'Pw', zeros(R, 1), 'PwImpl', zeros(R, 1), 'PtImpl', zeros(R, 1), ...
        'gapValid', zeros(R, 1), 'gapBound', zeros(R, 1), 'gapReported', zeros(R, 1), ...
        'visited', zeros(R, 1), 'atBound', zeros(R, 1), 'normW', zeros(R, 1), 'feasible', true(R, 1));
    splitFull = round(m / 2);
    drvFull = mlv_driverK2(A, y, lambda, H, R, splitFull, seeds, @perRoundC1);
    aStar = ones(m, 1) / m; wStar = A * aStar / lambda;
    oStar = mlv_objectives(A, lambda, wStar, aStar);
    mk = [splitFull, m - splitFull];
    predicted = 1 - ((mk(1) * (1 - 1 / mk(1)) .^ (H * (1:R)')) + (mk(2) * (1 - 1 / mk(2)) .^ (H * (1:R)'))) / m;
    C1 = table((1:R)', c1.D, repmat(oStar.D, R, 1), oStar.D - c1.D, c1.Pw, c1.PwImpl, c1.PtImpl, ...
        c1.gapValid, c1.gapBound, c1.gapReported, c1.visited, predicted, c1.atBound, c1.normW, c1.feasible, ...
        'VariableNames', {'round', 'D', 'Dstar', 'Dstar_minus_D', 'P_wAlpha', 'P_wImplA', 'Ptilde_wImplA', ...
        'gapValid_PwAlpha_minus_D', 'gapBound_PwImpl_minus_D', 'gapReported_Ptilde_minus_D', ...
        'visitedFraction', 'predictedCoverage', 'fractionAtUpperBound', 'normW_A', 'alphaFeasible'});
    writetable(C1, fullfile(P.resDir, 'C1_objectives_full_data_K2.csv'));
    fprintf('C1 optimum check (full data): max margin %.3e, P(w*)-D(alpha*) = %.3e, D* = %.15f\n', ...
        max(A' * wStar), oStar.gap_valid, oStar.D);
    fprintf('C1 rounds 1-5 reported gap: %s\n', mat2str(c1.gapReported(1:5)', 15));
    fprintf('C1 round %d: valid gap %.6g, reported %.6g, D*-D %.6g, visited %.6f, predicted coverage %.6f\n', ...
        R, c1.gapValid(R), c1.gapReported(R), oStar.D - c1.D(R), c1.visited(R), predicted(R));

    %% C3: centralized (K = 1) vs distributed (K = 2, K = 8 professor standard_CoCoA unchanged)
    k1 = zeros(R, 1); k1valid = zeros(R, 1);
    rng(seeds(1), 'twister'); s1 = rng;
    w1 = zeros(n, 1); a1 = zeros(m, 1);
    for r = 1:R
        rng(s1); [d1, t1, ~] = local_SVM(w1, a1, m, lambda, A, y, 2 * H); s1 = rng;
        a1 = a1 + d1; w1 = w1 + t1;                % K = 1: w += sum(wTri)/K with K = 1
        o = mlv_objectives(A, lambda, w1, a1);
        k1(r) = o.gap_bound_wimpl; k1valid(r) = o.gap_valid;
    end
    Dataset = [X0, y]; clear X0 Xraw
    rng(1, 'twister');
    t8 = tic;
    [gap8, ~, T8] = standard_CoCoA(Dataset, R, 0, H);    % professor's function, unchanged (K = 8)
    fprintf('standard_CoCoA (K=8) ran %d rounds in %.1f s\n', T8, toc(t8));
    gap8 = [gap8; NaN(R - numel(gap8), 1)];
    C3 = table((1:R)', k1, k1valid, c1.gapBound, c1.gapValid, gap8, ...
        (1:R)' * 2 * H, (1:R)' * 2 * H, (1:R)' * 8 * H, ...
        'VariableNames', {'round', 'K1_PwImpl_minus_D', 'K1_gapValid', 'K2_PwImpl_minus_D', 'K2_gapValid', ...
        'K8_standardCoCoA_reportedGap', 'K1_totalLocalSteps', 'K2_totalLocalSteps', 'K8_totalLocalSteps'});
    writetable(C3, fullfile(P.resDir, 'C3_centralized_vs_distributed.csv'));
    fprintf('C3 round 5 / %d: K1 %.6g / %.6g, K2 %.6g / %.6g, K8 %.6g / %.6g\n', R, ...
        k1(5), k1(R), c1.gapBound(5), c1.gapBound(R), gap8(5), gap8(R));
    fprintf('MAIN finished %s\n', string(datetime('now')));

    %% nested per-round recorders
    function perRound(r, wA, ~, alphaFull)
        sc = Xte * wA;
        s = mlv_metrics(yte, signPlus(sc), sc);
        rec.acc(r) = s.accuracy; rec.bal(r) = s.balancedAccuracy; rec.auc(r) = s.AUC;
        rec.cm(r, :) = [s.TP s.FN s.FP s.TN]; rec.posFrac(r) = s.predictedPositiveFraction;
        rec.trainAcc(r) = trainAccOf(Xtr, ytr, wA);
        o = mlv_objectives(A, lambda, wA, alphaFull);
        rec.D(r) = o.D; rec.gapValid(r) = o.gap_valid; rec.gapReported(r) = o.gap_reported;
        rec.gapBound(r) = o.gap_bound_wimpl; rec.visited(r) = o.visitedFraction; rec.normW(r) = o.normW;
    end

    function perRoundC1(r, wA, ~, alphaFull)
        o = mlv_objectives(A, lambda, wA, alphaFull);
        c1.D(r) = o.D; c1.Pw(r) = o.P_walpha; c1.PwImpl(r) = o.P_wimpl; c1.PtImpl(r) = o.Ptilde_wimpl;
        c1.gapValid(r) = o.gap_valid; c1.gapBound(r) = o.gap_bound_wimpl; c1.gapReported(r) = o.gap_reported;
        c1.visited(r) = o.visitedFraction; c1.atBound(r) = o.atUpperBound; c1.normW(r) = o.normW;
        c1.feasible(r) = o.alphaFeasible;
    end
end

function X = rowNormalize(X)
% Same row loop as ddca2_loadDataset / main.m (norm(), then divide), so the
% result is bit-identical to the data used by the original runs.
    for i = 1:size(X, 1)
        featureNorm = norm(X(i, :));
        if featureNorm > 0
            X(i, :) = X(i, :) / featureNorm;
        end
    end
end

function p = signPlus(s)
    p = sign(s); p(p == 0) = 1;
end

function a = trainAccOf(Xtr, ytr, w)
    a = mean(signPlus(Xtr * w) == ytr);
end

function [s, trainAcc] = evalModel(mdl, Xtr, ytr, Xte, yte)
    [lab, sc] = predict(mdl, Xte);
    s = mlv_metrics(yte, lab, sc(:, mdl.ClassNames == 1));
    trainAcc = mean(predict(mdl, Xtr) == ytr);
end
