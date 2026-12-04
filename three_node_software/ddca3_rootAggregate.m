function [nodeA, globalMsgs, aggTime] = ddca3_rootAggregate(nodeA, updateB, updateC, T)
% ddca3_rootAggregate  Node A combines its own update with B's and C's
% using the professor's rule (standard_CoCoA.m line 85, K = 3):
%
%   w = w + (wTri_A + wTri_B + wTri_C) / 3
%   alpha_A = alpha_A + alphaTri_A         (standard_CoCoA.m line 47)
%
% and returns the updated global model for B and C.

    ddca3_checkMessage(updateB, "UPDATE", "B", "A", T, nodeA.n);
    ddca3_checkMessage(updateC, "UPDATE", "C", "A", T, nodeA.n);

    if nodeA.pending.round ~= T
        error("Node A has no local update for round %d.", T);
    end

    t0 = tic;
    total = nodeA.pending.wTri;          % order A, B, C = worker order 1, 2, 3
    total = total + updateB.payload;
    total = total + updateC.payload;
    nodeA.w = nodeA.w + total / nodeA.K;
    nodeA.alpha = nodeA.alpha + nodeA.pending.alphaTri;
    aggTime = toc(t0);

    % A commits once both children confirm the same model (ddca3_rootConfirm).
    globalMsgs = [ ...
        ddca3_makeMessage("GLOBAL", "A", "B", T, nodeA.w), ...
        ddca3_makeMessage("GLOBAL", "A", "C", T, nodeA.w)];
end
