function l02_run()
% l02_run  Isolated, software-only lambda sweep for two-node DDCA on Covtype (no radio).
%   C  = corrected DDCA: exact local step (l02_local_corrected) + CoCoA averaging (alpha += dAlpha/2, v += (dvA+dvB)/2),
%        which keeps v = A*alpha, so w = v/lambda is the primal model of the current alpha.
%   U  = professor's unchanged local_SVM.m + the hardware aggregation rule (reference only; reproduces earlier runs).
% lambda in {1, 0.1, 0.01, 1e-3, 1e-4, 1e-5}; seeds 101/202; H = 10000 per node per round; 100 rounds.
% Reads the dataset, the cached lambda=1 matrix, the 11-11 split and the 11-25 lambda=0.1 results (all read only).
here = fileparts(mfilename('fullpath')); root = fileparts(here);
res = fullfile(root, 'results'); per = fullfile(res, 'per_lambda');
% Public-repository layout (DDCA_UPSTREAM_DIR or external/; DDCA_PRIVATE_RESULTS_DIR for the
% earlier lambda = 0.1 run used only in the reproduction check).
publicRoot = fileparts(root);
repo = getenv('DDCA_UPSTREAM_DIR');
if isempty(repo), repo = fullfile(publicRoot, 'external', 'Distributed_Dual_Coordinate_Ascent_in_Tree_Networks'); end
prof = fullfile(repo, '02_Cov_classification'); integ = fullfile(publicRoot, 'two_node_hardware');
prev = getenv('DDCA_PRIVATE_RESULTS_DIR');
if isempty(prev), prev = fullfile(publicRoot, 'external', 'saved_results'); end
splitFile = fullfile(publicRoot, 'analysis', 'ml_validation', 'results', 'V2_split_indices.mat');
for d = {res, per, fullfile(root, 'figures')}, if ~isfolder(d{1}), mkdir(d{1}); end, end
addpath(prof); addpath(integ); addpath(here);
assert(startsWith(which('local_SVM'), prof));
diary(fullfile(res, 'run_log.txt')); fprintf('MATLAB %s started %s\n', version, datestr(now));

%% data (same steps as main.m / ddca2_loadDataset.m)
cfg.libsvmDir = fullfile(repo, 'libsvm-3.23', 'matlab');
cfg.datasetFile = fullfile(repo, '00_Dataset', 'cov', 'covtype.libsvm.binary.scale');
[lab, feat] = ddca2_readDataset(cfg);
lab = (lab ~= 2) - 1 * (lab == 2);
Ds = full([feat, lab]); clear feat
for r = 1:size(Ds, 1)
    nr = norm(Ds(r, 1:end-1)); if nr > 0, Ds(r, 1:end-1) = Ds(r, 1:end-1) / nr; end
end
Ds(end-3:end, :) = [];
y = Ds(:, end); X = Ds(:, 1:end-1).'; clear Ds
[~, m] = size(X);
Z = X .* y.';                                   % columns y_i x_i
c = load(fullfile(integ, 'data', 'ddca2_covtype_A_matrix.mat'), 'ds');
assert(isequal(((1 / m) * X) .* y.', c.ds.A)); clear c
fprintf('Data OK: m = %d; rebuilt lambda=1 A is bit-identical to the hardware cache.\n', m);
u = mean(Z, 2); lamStar = max(Z' * u);
fprintf('Degenerate threshold (alpha = 1/m optimal iff lambda^3 m^2 >= lambdaStar): lambdaStar = %.6f\n', lamStar);

H = 10000; R = 100; seeds = [101 202]; split = round(m / 2);
lams = [1 0.1 0.01 1e-3 1e-4 1e-5];
checks = table('Size', [0 3], 'VariableTypes', {'string', 'string', 'string'}, 'VariableNames', {'check', 'result', 'detail'});

%% Check 1: corrected local step == local_SVM bit for bit at lambda = 1 (same inputs, same RNG)
A1 = ((1 / m) * X) .* y.';
rng(101, 'twister'); [dP, wP] = local_SVM(zeros(54, 1), zeros(split, 1), m, 1, A1(:, 1:split), y(1:split), H);
rng(101, 'twister'); [dC, vC] = l02_local_corrected(zeros(54, 1), zeros(split, 1), m, 1, A1(:, 1:split), H);
ok = isequal(dP, dC) && isequal(wP, vC);
checks(end + 1, :) = {"corrected local step equals local_SVM.m at lambda=1 (bit for bit)", pf(ok), ""};

summ = table();
for L = lams
    A = ((1 / (L * m)) * X) .* y.';
    for variant = ["C", "U"]
        t0 = tic;
        T = driver(A, y, m, L, H, R, split, seeds, variant, []);
        writetable(T, fullfile(per, sprintf('%s_lambda_%s.csv', variant, tag(L))));
        acc = T.trainAcc; [mx, im] = max(acc);
        summ = [summ; table(variant, L, L^3 * m^2, acc(1), acc(5), acc(10), acc(20), acc(50), acc(100), mx, im, ...
            T.gap(1), T.gap(100), T.fracUpper(100), T.fracInterior(100), T.clipRate(1), T.clipRate(100), T.visited(100), ...
            'VariableNames', {'variant', 'lambda', 'lambdaEff', 'acc_r1', 'acc_r5', 'acc_r10', 'acc_r20', 'acc_r50', 'acc_r100', ...
            'acc_max', 'round_of_max', 'gap_r1', 'gap_r100', 'fracAlphaAtUpper_r100', 'fracAlphaInterior_r100', ...
            'clipRate_r1', 'clipRate_r100', 'visited_r100'})]; %#ok<AGROW>
        fprintf('%s lambda=%-7g acc r1 %.4f r5 %.4f r10 %.4f r20 %.4f r50 %.4f r100 %.4f max %.4f@r%d gap %.3e->%.3e upper %.3f interior %.3f clip %.3f->%.3f (%.0fs)\n', ...
            variant, L, acc([1 5 10 20 50 100]), mx, im, T.gap(1), T.gap(100), T.fracUpper(100), T.fracInterior(100), ...
            T.clipRate(1), T.clipRate(100), toc(t0));
        if variant == "C"
            checks(end + 1, :) = {sprintf("C lambda=%g: alpha feasible, gap >= 0, D non-decreasing, v = A*alpha", L), ...
                pf(all(T.feasible) && all(T.gap >= -1e-12 * max(1, abs(T.primal))) && all(diff(T.dual) >= -1e-12 * max(1, abs(T.dual(2:end)))) ...
                   && max(T.vRelErr) < 1e-9 && all(T.predAgree == 1)), ...
                sprintf('min gap %.3e, max v rel err %.2e, min prediction agreement %.6f', min(T.gap), max(T.vRelErr), min(T.predAgree))};
        elseif any(L == [1 0.1])
            P0 = readtable(fullfile(prev, sprintf('R%d_ORIG_L%s_per_round.csv', 1 + (L == 0.1), strrep(num2str(L), '0.', '0'))));
            checks(end + 1, :) = {sprintf("U lambda=%g reproduces the 11-25 baseline accuracy in all 100 rounds", L), ...
                pf(isequal(T.trainAcc, P0.trainAccA)), ""};
        end
    end
end
writetable(summ, fullfile(res, 'SUMMARY_TABLE_train.csv'));

%% Check: independent centralized solver (K = 1, exact SDCA, 40 epochs) for the corrected problem
cen = table();
for L = [1e-3 1e-4 1e-5]
    A = ((1 / (L * m)) * X) .* y.';
    t0 = tic; [al, v, gapHist] = centralized(A, m, L, 40, 7);
    o = objectives(A, m, L, al);
    cen = [cen; table(L, 40, o.gap, mean(A' * v > 0), mean(al >= (1 - 1e-9) / m), mean(al > 0 & al < (1 - 1e-9) / m), ...
        'VariableNames', {'lambda', 'epochs', 'gap', 'trainAcc', 'fracUpper', 'fracInterior'})]; %#ok<AGROW>
    writetable(table((1:numel(gapHist))', gapHist, 'VariableNames', {'epoch', 'gap'}), fullfile(per, sprintf('CENTRAL_lambda_%s_gap_per_epoch.csv', tag(L))));
    fprintf('Centralized lambda=%g: 40 epochs gap %.3e train acc %.4f (%.0fs)\n', L, o.gap, mean(A' * v > 0), toc(t0));
end
writetable(cen, fullfile(res, 'CENTRALIZED_REFERENCE.csv'));

%% Software-only held-out validation (11-11 stratified 80/20 split, original preprocessing)
S = load(splitFile, 'tr', 'te'); tr = find(S.tr); te = find(S.te);
mtr = numel(tr); splitTr = round(mtr / 2); Xte = X(:, te); yte = y(te);
ho = table();
for L = lams
    A = ((1 / (L * mtr)) * X(:, tr)) .* y(tr).';
    T = driver(A, y(tr), mtr, L, H, R, splitTr, seeds, "C", @(v) mean(sign(Xte' * v) == yte));
    writetable(T, fullfile(per, sprintf('HELDOUT_C_lambda_%s.csv', tag(L))));
    [mx, im] = max(T.testAcc);
    ho = [ho; table(L, L^3 * mtr^2, T.trainAcc(100), T.testAcc(1), T.testAcc(5), T.testAcc(10), T.testAcc(20), T.testAcc(50), T.testAcc(100), mx, im, ...
        'VariableNames', {'lambda', 'lambdaEff_mtrain', 'trainAcc_r100', 'test_r1', 'test_r5', 'test_r10', 'test_r20', 'test_r50', 'test_r100', 'test_max', 'round_of_max'})]; %#ok<AGROW>
    fprintf('HELD-OUT C lambda=%-7g train r100 %.4f test r1 %.4f r10 %.4f r100 %.4f\n', L, T.trainAcc(100), T.testAcc([1 10 100]));
end
writetable(ho, fullfile(res, 'SUMMARY_TABLE_heldout_software_only.csv'));
writetable(checks, fullfile(res, 'VALIDATION_CHECKS.csv')); disp(checks);
fprintf('finished %s\n', datestr(now)); diary off
end

function s = pf(ok), if ok, s = "PASS"; else, s = "FAIL"; end, end
function s = tag(L), s = strrep(sprintf('%g', L), '.', 'p'); end

function o = objectives(A, m, L, al)
v = A * al; w = v / L;
o.dual = sum(al) - (v' * v) / (2 * L);
o.primal = L / 2 * (w' * w) + mean(max(0, 1 - A' * w));   % exact Fenchel pair of the dual (TECHNICAL_REPORT 11-11)
o.gap = o.primal - o.dual;
end

function T = driver(A, y, m, L, H, R, split, seeds, variant, testFn)
idxA = 1:split; idxB = split + 1:m; AA = A(:, idxA); AB = A(:, idxB);
prev = rng; rng(seeds(1), 'twister'); sA = rng; rng(seeds(2), 'twister'); sB = rng;
n = size(A, 1); vA = zeros(n, 1); vB = vA; aA = zeros(numel(idxA), 1); aB = zeros(numel(idxB), 1);
z = zeros(R, 1);
T = table((1:R)', z, z, z, z, z, z, z, z, z, z, z, z, z, z, true(R, 1), z, ...
    'VariableNames', {'round', 'trainAcc', 'predPlusFrac', 'primal', 'dual', 'gap', 'fracUpper', 'fracZero', 'fracInterior', ...
    'visited', 'clipRate', 'clipUpRate', 'vRelErr', 'predAgree', 'normW', 'feasible', 'testAcc'});
for r = 1:R
    if variant == "C"
        rng(sA); [dA, tA, uA, lA] = l02_local_corrected(vA, aA, m, L, AA, H); sA = rng;
        rng(sB); [dB, tB, uB, lB] = l02_local_corrected(vA, aB, m, L, AB, H); sB = rng;
        aA = aA + dA / 2; aB = aB + dB / 2; vA = vA + (tA + tB) / 2; vB = vA;
        T.clipRate(r) = (uA + uB + lA + lB) / (2 * H); T.clipUpRate(r) = (uA + uB) / (2 * H);
    else
        rng(sA); [dA, tA] = local_SVM(vA, aA, m, L, AA, y(idxA), H); sA = rng;
        rng(sB); [dB, tB] = local_SVM(vB, aB, m, L, AB, y(idxB), H); sB = rng;
        aA = aA + dA; aB = aB + dB;
        vA = vA + (tA + double(single(tB))) / 2; vB = vB + (tB + double(single(tA))) / 2;
        T.clipRate(r) = NaN; T.clipUpRate(r) = NaN;
    end
    al = [aA; aB]; mg = A' * vA;
    T.trainAcc(r) = mean(mg > 0); T.predPlusFrac(r) = mean(sign(mg) .* y > 0);
    o = objectives(A, m, L, al); T.primal(r) = o.primal; T.dual(r) = o.dual; T.gap(r) = o.gap;
    up = 1 / m;
    T.fracUpper(r) = mean(al >= up * (1 - 1e-9)); T.fracZero(r) = mean(al == 0);
    T.fracInterior(r) = 1 - T.fracUpper(r) - T.fracZero(r); T.visited(r) = mean(al ~= 0);
    T.feasible(r) = all(al >= 0) && all(al <= up * (1 + 1e-12));
    vt = A * al; T.vRelErr(r) = norm(vA - vt) / max(norm(vt), realmin);
    T.predAgree(r) = mean((mg > 0) == (A' * vt > 0));
    T.normW(r) = norm(vA) / L;
    if ~isempty(testFn), T.testAcc(r) = testFn(vA); else, T.testAcc(r) = NaN; end
end
rng(prev);
end

function [al, v, gapHist] = centralized(A, m, L, E, seed)
% Exact SDCA on all m coordinates (K = 1), random coordinate order each epoch. Independent of the two-node code path.
rng(seed, 'twister'); al = zeros(m, 1); v = zeros(size(A, 1), 1); up = 1 / m; gapHist = zeros(E, 1);
q = sum(A .^ 2, 1)';
for e = 1:E
    for i = randperm(m)
        a = A(:, i);
        d = (L - a' * v) / q(i);
        d = min(max(al(i) + d, 0), up) - al(i);
        if d ~= 0, al(i) = al(i) + d; v = v + a * d; end
    end
    o = objectives(A, m, L, al); gapHist(e) = o.gap;
end
v = A * al;
end
