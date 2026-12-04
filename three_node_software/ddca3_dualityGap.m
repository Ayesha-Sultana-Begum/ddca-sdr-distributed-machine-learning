function g = ddca3_dualityGap(A, alpha, w, lambda, K)
% ddca3_dualityGap  Duality gap and diagnostics for one (w, alpha) pair.
%
%   g.gap         P(w) - D(alpha), the professor's original formulation
%                 (standard_CoCoA.m lines 34-35). Used for all results.
%   g.P, g.D      the two terms.
%   g.gapTwoNode  P2(w) - D(alpha) with the primal used by combine_results.m
%                 and ddca2_combineResults.m (hinge on lambda*m*A'*w).
%                 For comparison with the two-node results only.
%   g.mismatch    (lambda/2)*||w - A*alpha/lambda||^2: the part of the gap
%                 caused by w not equalling A*alpha/lambda.
%   g.invariantErr ||w - A*alpha/K|| / ||A*alpha/K||: checks the derived
%                 relation w = A*alpha/K of the professor's update rule.

    [~, m] = size(A);

    % standard_CoCoA.m lines 34-35, unchanged
    D = @(alpha) sum(alpha) - 1/(2*lambda)*norm(A*alpha)^2;
    P = @(w) (lambda/2)*(w'*w) + 1/m*sum(max(0, 1-(A'*w)));

    % combine_results.m lines 46-47 (two-node reporting)
    P2 = @(w) (lambda/2)*(w'*w) + 1/m*sum(max(0, 1 - lambda*m*(A'*w)));

    g = struct();
    g.P = P(w);
    g.D = D(alpha);
    g.gap = g.P - g.D;
    g.gapTwoNode = P2(w) - g.D;

    Aalpha = A * alpha;
    g.mismatch = (lambda/2) * norm(w - Aalpha/lambda)^2;
    g.invariantErr = norm(w - Aalpha/K) / max(norm(Aalpha/K), realmin);
end
