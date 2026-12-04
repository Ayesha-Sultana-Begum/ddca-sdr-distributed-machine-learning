function ddca3_checkMessage(msg, type, from, to, T, payloadLength)
% ddca3_checkMessage  Stops with an error if a received message is not the
% expected one (type, sender, receiver, round, length, checksum).

    if msg.type ~= type || msg.from ~= from || msg.to ~= to
        error("Expected %s %s->%s, got %s %s->%s.", type, from, to, ...
            msg.type, msg.from, msg.to);
    end

    if msg.round ~= T
        error("%s %s->%s: expected round %d, got %d.", type, from, to, T, msg.round);
    end

    if numel(msg.payload) ~= payloadLength
        error("%s %s->%s: payload has %d values, expected %d.", type, from, to, ...
            numel(msg.payload), payloadLength);
    end

    if ddca3_checksum(msg.payload) ~= msg.checksum
        error("%s %s->%s round %d: checksum mismatch.", type, from, to, T);
    end
end
