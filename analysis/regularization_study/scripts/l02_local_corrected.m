function [dAlpha, dv, nUp, nLow] = l02_local_corrected(v, alpha, m, lambda, A, H)
% l02_local_corrected  Local dual coordinate ascent for the project's dual, exact for every lambda.
%   D(alpha) = sum(alpha) - ||A alpha||^2 / (2 lambda),  0 <= alpha_i <= 1/m,  A_i = y_i x_i / (lambda m)
%   v = A*alpha (the vector the professor's local_SVM tracks as "w"); primal model w = v / lambda.
% Exact coordinate maximiser (written in the same algebraic form as local_SVM.m line 14):
%   delta = (lambda^3 m^2 / ||x||^2) * (1 - x'v / (lambda^2 m)),  x = A_i * lambda * m = y_i x_i
% DIFFERENCE from local_SVM.m: lambda^4 -> lambda^3 and x'v/(lambda m) -> x'v/(lambda^2 m). Identical when lambda = 1.
% Clipping to [0, 1/m] is kept exactly as in local_SVM.m. Sampling and RNG use are identical (randperm(nk,1) per step).
% Extra outputs: number of steps clipped at the upper bound (1/m) and at the lower bound (0).
nk = size(A, 2);
dAlpha = zeros(nk, 1); nUp = 0; nLow = 0;
for h = 1:H
    ii = randperm(nk, 1);
    x = A(:, ii) * lambda * m;
    d = (lambda^3 * m^2) / norm(x)^2 * (1 - x' * v / (lambda^2 * m));
    if (alpha(ii) + d) > 1/m, d = 1/m - alpha(ii); nUp = nUp + 1; end
    if (alpha(ii) + d) < 0,   d = -alpha(ii);      nLow = nLow + 1; end
    alpha(ii) = alpha(ii) + d;
    dAlpha(ii) = dAlpha(ii) + d;
    v = v + x * d / (lambda * m);
end
dv = A * dAlpha;
end
