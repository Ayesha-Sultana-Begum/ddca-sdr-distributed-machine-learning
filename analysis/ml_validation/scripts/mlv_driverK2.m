function out = mlv_driverK2(A, y, lambda, H, R, split, seeds, perRoundFn)
% mlv_driverK2  The two-node DDCA update exactly as implemented in
% ddca2_nodeStep (beginRound / commitRound), without the radio:
%   each node: [dAlpha, wTri] = local_SVM(w_node, alpha_node, m, lambda, A_node, y_node, H)
%              with its own RNG state (seeds 101 / 202, 'twister', as ddca2_nodeInit)
%   alpha_node += dAlpha
%   w_node     += (own wTri (double) + peer wTri received as float32) / 2
% local_SVM is the professor's unchanged function. Nothing is rescaled.
% perRoundFn(r, wA, wB, alphaFull) is called after every round (may be []).

    [n, m] = size(A);
    idxA = 1:split;
    idxB = split + 1:m;
    AA = A(:, idxA); AB = A(:, idxB);
    yA = y(idxA);    yB = y(idxB);

    previous = rng;
    rng(seeds(1), 'twister'); sA = rng;
    rng(seeds(2), 'twister'); sB = rng;

    wA = zeros(n, 1); wB = zeros(n, 1);
    aA = zeros(numel(idxA), 1); aB = zeros(numel(idxB), 1);

    out.wA = zeros(n, R); out.wB = zeros(n, R);
    out.alphaA5 = {}; out.alphaB5 = {};

    for r = 1:R
        rng(sA); [dA, tA, ~] = local_SVM(wA, aA, m, lambda, AA, yA, H); sA = rng;
        rng(sB); [dB, tB, ~] = local_SVM(wB, aB, m, lambda, AB, yB, H); sB = rng;

        aA = aA + dA;
        aB = aB + dB;
        wA = wA + (tA + double(single(tB))) / 2;
        wB = wB + (tB + double(single(tA))) / 2;

        out.wA(:, r) = wA; out.wB(:, r) = wB;
        if r <= 5
            out.alphaA5{r, 1} = aA; out.alphaB5{r, 1} = aB;
        end
        if ~isempty(perRoundFn)
            perRoundFn(r, wA, wB, [aA; aB]);
        end
    end
    out.alphaA = aA; out.alphaB = aB;
    rng(previous);
end
