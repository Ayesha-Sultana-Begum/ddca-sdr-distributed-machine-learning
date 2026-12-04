function ref = ddca3_reference(ds, K, H, rounds, rngMode, seeds)
% ddca3_reference  Trusted single-process reference: the professor's
% standard_CoCoA.m loop written for any K. No nodes and no messages.
%
%   For each round T:
%       for k = 1..K   [alphaTri_k, wTri_k] = local_SVM(w, alpha_k, m, lambda, A_k, y_k, H)
%                      alpha_k = alpha_k + alphaTri_k
%       w = w + (wTri_1 + ... + wTri_K) / K
%       gap = P(w) - D([alpha_1; ...; alpha_K])
%
%   rngMode "global"    : one shared generator, workers called in order
%                         (how standard_CoCoA.m itself runs; caller seeds it).
%   rngMode "perWorker" : worker k has its own generator seeded with seeds(k)
%                         (how the distributed nodes run).

    A = ds.A;
    y0 = ds.y0;
    m = ds.m;
    lambda = ds.lambda;
    sets = ddca3_partition(m, K);

    w = zeros(ds.n, 1);
    alpha = cell(K, 1);
    rngStates = cell(K, 1);

    for k = 1:K
        alpha{k} = zeros(numel(sets{k}), 1);
        if rngMode == "perWorker"
            previous = rng;
            rng(seeds(k), 'twister');
            rngStates{k} = rng;
            rng(previous);
        end
    end

    ref = struct('K', K, 'H', H, 'rngMode', rngMode, ...
        'w', zeros(ds.n, rounds), 'alpha', {cell(K, rounds)}, ...
        'wTri', {cell(K, rounds)}, 'gap', zeros(rounds, 1), ...
        'gapTwoNode', zeros(rounds, 1), 'mismatch', zeros(rounds, 1), ...
        'invariantErr', zeros(rounds, 1));

    for T = 1:rounds
        wTri = cell(K, 1);

        for k = 1:K
            if rngMode == "perWorker"
                previous = rng;
                rng(rngStates{k});
            end

            [alphaTri, wTri{k}, ~] = local_SVM(w, alpha{k}, m, lambda, ...
                A(:, sets{k}), y0(sets{k}, 1), H);

            if rngMode == "perWorker"
                rngStates{k} = rng;
                rng(previous);
            end

            alpha{k} = alpha{k} + alphaTri;
        end

        % Same left-to-right summation as standard_CoCoA.m line 85.
        total = wTri{1};
        for k = 2:K
            total = total + wTri{k};
        end
        w = w + total / K;

        g = ddca3_dualityGap(A, vertcat(alpha{:}), w, lambda, K);

        ref.w(:, T) = w;
        ref.alpha(:, T) = alpha;
        ref.wTri(:, T) = wTri;
        ref.gap(T) = g.gap;
        ref.gapTwoNode(T) = g.gapTwoNode;
        ref.mismatch(T) = g.mismatch;
        ref.invariantErr(T) = g.invariantErr;
    end
end
