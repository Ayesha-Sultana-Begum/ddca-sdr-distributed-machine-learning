function [node, ack] = ddca3_childApplyGlobal(node, globalMsg, T)
% ddca3_childApplyGlobal  Child B or C adopts the global model from A,
% applies its own alpha update (standard_CoCoA.m alpha_k = alpha_k +
% alphaTri_k), commits round T and confirms with the model checksum.

    ddca3_checkMessage(globalMsg, "GLOBAL", "A", node.role, T, node.n);

    if node.pending.round ~= T
        error("Node %s has no local update for round %d.", node.role, T);
    end

    node.w = globalMsg.payload;
    node.alpha = node.alpha + node.pending.alphaTri;
    node.committedRound = T;

    ack = ddca3_makeMessage("ACK", node.role, "A", T, zeros(0, 1));
    ack.modelChecksum = ddca3_checksum(node.w);
end
