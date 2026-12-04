function sets = ddca3_partition(m, K)
% ddca3_partition  Contiguous worker index sets using the professor's
% pattern from standard_CoCoA.m (lines 45-74):
%
%   worker k < K :  (k-1)*round(m/K)+1 : k*round(m/K)
%   worker K     :  (K-1)*round(m/K)+1 : m
%
% For m = 581008, K = 3:  A 1-193669, B 193670-387338, C 387339-581008.

    blockSize = round(m / K);
    sets = cell(K, 1);

    for k = 1:K-1
        sets{k} = (k-1) * blockSize + 1 : k * blockSize;
    end

    sets{K} = (K-1) * blockSize + 1 : m;
end
