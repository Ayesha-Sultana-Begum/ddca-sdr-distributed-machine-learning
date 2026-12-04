function o = mlv_objectives(A, lambda, w, alpha)
% mlv_objectives  Objective values for the implemented problem.
%   D(alpha)  = sum(alpha) - ||A alpha||^2 / (2 lambda),  0 <= alpha_i <= 1/m
%   P(w)      = lambda/2 ||w||^2 + 1/m sum max(0, 1 - A_i' w)   (Fenchel pair of D;
%               professor's P in standard_CoCoA.m)
%   Ptilde(w) = lambda/2 ||w||^2 + 1/m sum max(0, 1 - lambda m A_i' w)
%               (the P used by combine_results.m / ddca2_combineResults; NOT the pair of D)
%   w(alpha)  = A alpha / lambda  (primal point matching alpha)
%   D* = P* reached at alpha* = 1/m (closed form; checked separately).

    m = size(A, 2);
    Aa = A * alpha;
    o.D = sum(alpha) - (Aa' * Aa) / (2 * lambda);
    walpha = Aa / lambda;
    o.P_walpha = primal(A, lambda, walpha, 1);
    o.P_wimpl = primal(A, lambda, w, 1);
    o.Ptilde_wimpl = primal(A, lambda, w, lambda * m);
    o.gap_valid = o.P_walpha - o.D;            % P(w(alpha)) - D(alpha)
    o.gap_bound_wimpl = o.P_wimpl - o.D;       % P(w_impl) - D(alpha): valid upper bound (weak duality)
    o.gap_reported = o.Ptilde_wimpl - o.D;     % formula used in the earlier reports
    o.visitedFraction = nnz(alpha) / m;
    o.atUpperBound = nnz(abs(alpha - 1 / m) <= 4 * eps(1 / m)) / m;
    o.alphaFeasible = all(alpha >= 0) && all(alpha <= 1 / m * (1 + 1e-12));
    o.normW = norm(w);
    o.normWalpha = norm(walpha);
end

function p = primal(A, lambda, w, scale)
    m = size(A, 2);
    p = lambda / 2 * (w' * w) + sum(max(0, 1 - scale * (A' * w))) / m;
end
