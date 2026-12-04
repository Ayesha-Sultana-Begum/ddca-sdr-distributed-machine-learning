function [state, out] = ddca2_nodeStep(state, event, local)
% ddca2_nodeStep  Protocol and DDCA logic of one node. No radio code.
%
%   [state, out] = ddca2_nodeStep(state, event, local)
%
% event.type : "start" | "packet" | "timeout"
%   "packet" also has event.sender, event.round, event.vector (54 x 1,
%   the float32 values from usrpReceiveVector, as double).
%
% out.transmit : [] or struct(vector, round, sender, copies, kind)
% out.listen   : [] or struct(acceptRounds, timeout)
% out.status   : "running" | "done" | "abort"
% The caller transmits first (if any), then listens (if any).
%
% PROTOCOL (stop-and-wait, acknowledgements carried by data packets,
% packet format of usrpSendVector unchanged):
%
%   A(T) = A's round-T update, B(T) = B's round-T update.
%   FIN  = A packet with round R+1 and a zero payload (R = last round).
%
%   A: computes its round-T update ONCE, sends A(T), waits for B(T).
%      B(T) received  -> commit round T (B(T) is the ACK of A(T)).
%      timeout        -> resend the SAME A(T); after maxAttempts stop
%                        safely (state is saved; resume later).
%      after round R  -> send FIN.
%
%   B: A(T) for a new round -> compute own update once, reply B(T),
%                              hold round T as TENTATIVE.
%      A(T) again (dup)     -> A missed B(T): resend the SAME B(T).
%      A(T+1) or FIN        -> A has committed T, so commit T
%                              (A(T+1) is the ACK of B(T)).
%
% SAFETY: A commits T only after receiving B(T), which B only sends after
% receiving A(T). B commits T only after A shows it committed T. So no
% node ever applies a round the other cannot apply. If the link fails,
% both nodes stop with saved states that differ by at most B's tentative
% round, which the next A packet resolves on resume.
%
% MATH (standard_CoCoA_2PC_usrp.m lines 265-274 and 493-496):
%   [alphaTri, wTri] = local_SVM(w, alphaLocal, m, lambda, ALocal, yLocal, H)
%   alphaLocal = alphaLocal + alphaTri
%   w = w + (wTri + peerWTri) / 2
% applied only at commit, so a lost round never half-updates a node.

    out = struct('transmit', [], 'listen', [], 'status', "running", 'message', "");

    if state.status ~= "running"
        out.status = state.status;
        return;
    end

    if state.role == "A"
        [state, out] = initiatorStep(state, event, local, out);
    else
        [state, out] = responderStep(state, event, local, out);
    end

    state.status = out.status;
    state.message = out.message;
end

%% ===================================================================
% Node A (initiator)
% ===================================================================

function [state, out] = initiatorStep(state, event, local, out)

    switch event.type

        case "start"

            if state.committedRound >= state.rounds
                [state, out] = sendFin(state, out);
                return;
            end

            if state.pending.round == 0
                state = beginRound(state, local, state.committedRound + 1);
            end

            [state, out] = sendUpdate(state, out);

        case "packet"

            if ~validPacket(state, event) || event.round ~= state.pending.round
                state.counters.ignoredPackets = state.counters.ignoredPackets + 1;
                out.listen = struct('acceptRounds', state.pending.round, ...
                    'timeout', state.protocol.replyTimeout);
                out.message = sprintf("ignored packet sender %s round %d", ...
                    event.sender, event.round);
                return;
            end

            state = commitRound(state, event.vector);

            if state.committedRound >= state.rounds
                [state, out] = sendFin(state, out);
                return;
            end

            state = beginRound(state, local, state.committedRound + 1);
            [state, out] = sendUpdate(state, out);

        case "timeout"

            state.counters.timeouts = state.counters.timeouts + 1;

            if state.pending.attempts >= state.protocol.maxAttempts
                out.status = "abort";
                out.message = sprintf(['No reply for round %d after %d attempts. ', ...
                    'Committed round: %d. Resume later with the saved state.'], ...
                    state.pending.round, state.pending.attempts, state.committedRound);
                return;
            end

            state.counters.retransmissions = state.counters.retransmissions + 1;
            [state, out] = sendUpdate(state, out);

        otherwise
            error("Unknown event type %s", event.type);
    end
end

function [state, out] = sendUpdate(state, out)
% Sends the stored update of the pending round (same values every time).

    state.pending.attempts = state.pending.attempts + 1;
    state.counters.updateTransmissions = state.counters.updateTransmissions + 1;

    if state.pending.attempts == 1
        kind = "update";
    else
        kind = "retransmit";
    end

    out.transmit = struct('vector', state.pending.wTri, ...
        'round', state.pending.round, 'sender', state.role, ...
        'copies', state.protocol.dataCopies, 'kind', kind);
    out.listen = struct('acceptRounds', state.pending.round, ...
        'timeout', state.protocol.replyTimeout);
    out.message = sprintf("send A(%d), attempt %d", ...
        state.pending.round, state.pending.attempts);
end

function [state, out] = sendFin(state, out)

    out.transmit = struct('vector', zeros(state.n, 1), ...
        'round', state.rounds + 1, 'sender', state.role, ...
        'copies', state.protocol.finCopies, 'kind', "fin");
    out.listen = [];
    out.status = "done";
    out.message = sprintf("all %d rounds committed; FIN sent", state.rounds);
end

%% ===================================================================
% Node B (responder)
% ===================================================================

function [state, out] = responderStep(state, event, local, out)

    switch event.type

        case "start"

            out.listen = responderListen(state);

            if state.pending.round > 0
                out.message = sprintf("waiting; round %d tentative", ...
                    state.pending.round);
            else
                out.message = sprintf("waiting for A(%d)", state.committedRound + 1);
            end

        case "packet"

            tentative = state.pending.round;
            r = event.round;

            if ~validPacket(state, event)
                state.counters.ignoredPackets = state.counters.ignoredPackets + 1;
                out.listen = responderListen(state);
                out.message = "ignored invalid packet";
                return;
            end

            if tentative > 0 && r == tentative

                % A did not receive our reply: resend the stored one.
                state.counters.duplicateRequests = state.counters.duplicateRequests + 1;
                state.pending.attempts = state.pending.attempts + 1;
                [state, out] = sendReply(state, out, "duplicate_reply");
                return;
            end

            isNext = (tentative > 0 && r == tentative + 1) || ...
                     (tentative == 0 && r == state.committedRound + 1);

            if ~isNext
                state.counters.ignoredPackets = state.counters.ignoredPackets + 1;
                out.listen = responderListen(state);
                out.message = sprintf("ignored A(%d)", r);
                return;
            end

            if tentative > 0
                % A(T+1) or FIN proves A committed round T.
                state = commitRound(state, state.pending.peerWTri);
            end

            if r > state.rounds
                out.status = "done";
                out.message = sprintf("FIN received; %d rounds committed", ...
                    state.committedRound);
                return;
            end

            state = beginRound(state, local, r);
            state.pending.peerWTri = event.vector(:);
            state.pending.attempts = 1;
            [state, out] = sendReply(state, out, "reply");

        case "timeout"

            state.counters.timeouts = state.counters.timeouts + 1;
            out.status = "abort";
            out.message = sprintf(['No packet from A for %g s. Committed round: %d, ', ...
                'tentative round: %d. Resume later with the saved state.'], ...
                state.protocol.responderIdleTimeout, state.committedRound, ...
                state.pending.round);

        otherwise
            error("Unknown event type %s", event.type);
    end
end

function listen = responderListen(state)

    if state.pending.round > 0
        acceptRounds = [state.pending.round, state.pending.round + 1];
    else
        acceptRounds = state.committedRound + 1;
    end

    listen = struct('acceptRounds', acceptRounds, ...
        'timeout', state.protocol.responderIdleTimeout);
end

function [state, out] = sendReply(state, out, kind)

    state.counters.repliesSent = state.counters.repliesSent + 1;

    out.transmit = struct('vector', state.pending.wTri, ...
        'round', state.pending.round, 'sender', state.role, ...
        'copies', state.protocol.replyCopies, 'kind', kind);
    out.listen = responderListen(state);
    out.message = sprintf("%s B(%d)", kind, state.pending.round);
end

%% ===================================================================
% Shared: local computation and commit (professor's algorithm)
% ===================================================================

function state = beginRound(state, local, roundNumber)

    previous = rng;
    rng(state.rngState);

    computationTimer = tic;

    [alphaTri, wTri, ~] = local_SVM( ...
        state.w, state.alpha, state.m, state.lambda, ...
        local.ALocal, local.yLocal, state.H);

    computeTime = toc(computationTimer);

    state.rngState = rng;
    rng(previous);

    pending = ddca2_emptyPending();
    pending.round = roundNumber;
    pending.alphaTri = alphaTri;
    pending.wTri = wTri;
    pending.computeTime = computeTime;
    pending.createdAt = datetime('now');
    state.pending = pending;
end

function state = commitRound(state, peerVector)

    p = state.pending;
    peerWTri = double(peerVector(:));

    ownWTri = p.wTri;

    if state.symmetricQuantization
        ownWTri = double(single(ownWTri));
    end

    state.alpha = state.alpha + p.alphaTri;

    globalUpdate = (ownWTri + peerWTri) / 2;
    state.w = state.w + globalUpdate;
    state.committedRound = p.round;

    h = state.history;
    h.round(end + 1, 1) = p.round;
    h.w(:, end + 1) = state.w;
    h.alpha{end + 1, 1} = sparse(state.alpha);
    h.computeTime(end + 1, 1) = p.computeTime;
    h.commTime(end + 1, 1) = seconds(datetime('now') - p.createdAt);
    h.attempts(end + 1, 1) = p.attempts;
    h.ownNorm(end + 1, 1) = norm(p.wTri);
    h.peerNorm(end + 1, 1) = norm(peerWTri);
    h.committedAt(end + 1, 1) = string(datetime('now', ...
        'Format', 'yyyy-MM-dd HH:mm:ss.SSS'));
    state.history = h;

    state.pending = ddca2_emptyPending();
end

function ok = validPacket(state, event)
% Same checks as standard_CoCoA_2PC_usrp.m lines 447-482.

    ok = isfield(event, 'vector') && numel(event.vector) == state.n && ...
        all(isfinite(event.vector)) && string(event.sender) == state.peerRole;
end
