function msg = ddca3_makeMessage(type, from, to, T, payload)
% ddca3_makeMessage  One logical message between two nodes.
%
%   UPDATE  child -> A : the child's local model update wTri (54 values)
%   GLOBAL  A -> child : the updated global model w (54 values)
%   ACK     child -> A : checksum of the child's committed w (payload empty)
%
% The 54-value payload has the same shape as the two-node RF packet, so a
% radio layer can carry it later without changing the learning code.

    payload = double(payload(:));

    msg = struct();
    msg.type = string(type);
    msg.from = string(from);
    msg.to = string(to);
    msg.round = T;
    msg.payload = payload;
    msg.checksum = ddca3_checksum(payload);
    msg.modelChecksum = NaN;   % set for ACK
end
