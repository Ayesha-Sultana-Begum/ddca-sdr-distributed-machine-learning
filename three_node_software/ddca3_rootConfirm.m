function [nodeA, synced] = ddca3_rootConfirm(nodeA, ackB, ackC, T)
% ddca3_rootConfirm  Node A commits round T only when B and C report the
% same model checksum as A's own w.

    ddca3_checkMessage(ackB, "ACK", "B", "A", T, 0);
    ddca3_checkMessage(ackC, "ACK", "C", "A", T, 0);

    own = ddca3_checksum(nodeA.w);
    synced = (ackB.modelChecksum == own) && (ackC.modelChecksum == own);

    if ~synced
        error("Round %d: model checksums differ (A %d, B %d, C %d).", T, own, ...
            ackB.modelChecksum, ackC.modelChecksum);
    end

    nodeA.committedRound = T;
end
