function report = ddca2_simulateTwoNodes(rounds, lossProbability, ebn0Db, cfoHz)
% ddca2_simulateTwoNodes  SIMULATION, no radio. Runs node A and node B in
% one MATLAB session with the same code the hardware uses
% (ddca2_nodeStep + ddca2_processCapture) and a simulated channel:
%
%   usrpSendVector (unchanged, into ddca2_FakeTx)
%     -> packet placed at a random position in a 1 s capture
%     -> random phase + CFO + AWGN, or the whole packet dropped
%     -> usrpReceiveVector (unchanged, via ddca54_FakeRx)
%
%   report = ddca2_simulateTwoNodes()                 % 5 rounds, 30% loss
%   report = ddca2_simulateTwoNodes(5, 0.3, 15, 2500)
%
% Checks (PASS/FAIL printed):
%   1. Loss-free run: both nodes commit every round and finish.
%   2. Loss-free run equals an independent implementation of the
%      professor's update rule, bit for bit, on both nodes.
%   3. Lossy run: both nodes still commit every round.
%   4. Lossy run gives the SAME models as the loss-free run, bit for bit
%      (retransmissions never change the math).
%   5. Both nodes are in the same round at the end.
% Also reported: retransmissions, duplicate replies, decode failures and
% node-to-node model difference (float32 rounding of the peer update).
%
% Output: results/simulation/SIM_* files (CSV, MAT, plots via
% ddca2_combineResults).

    if nargin < 1 || isempty(rounds), rounds = 5; end
    if nargin < 2 || isempty(lossProbability), lossProbability = 0.3; end
    if nargin < 3 || isempty(ebn0Db), ebn0Db = 15; end
    if nargin < 4 || isempty(cfoHz), cfoHz = 2500; end

    cfgA = ddca2_config("A");
    cfgB = ddca2_config("B");
    cfgA.rounds = rounds;
    cfgB.rounds = rounds;

    ddca2_addPaths(cfgA);

    ds = ddca2_loadDataset(cfgA);
    localA = ddca2_localData(ds, "A");
    localB = ddca2_localData(ds, "B");
    ds = []; %#ok<NASGU>

    channel = struct('ebn0Db', ebn0Db, 'cfoHz', cfoHz);

    fprintf("=============================================\n");
    fprintf("SIMULATION: two DDCA nodes, %d rounds\n", rounds);
    fprintf("Channel: Eb/N0 %.1f dB, CFO %.0f Hz, packet loss %.0f%%\n", ...
        ebn0Db, cfoHz, 100 * lossProbability);
    fprintf("=============================================\n");

    fprintf("\n--- Reference (professor's update rule, direct) ---\n");
    ref = referenceRun(cfgA, cfgB, localA, localB, rounds);

    fprintf("\n--- Loss-free protocol run ---\n");
    clean = runPair(cfgA, cfgB, localA, localB, 0, channel, 1);

    fprintf("\n--- Lossy protocol run (%.0f%% loss) ---\n", 100 * lossProbability);
    lossy = runPair(cfgA, cfgB, localA, localB, lossProbability, channel, 2);

    %% Checks

    checks = {
        "1 loss-free: all rounds committed", ...
            allCommitted(clean, rounds)
        "2 loss-free == professor's rule (bit-exact, A and B)", ...
            isequal(clean.A.history.w, ref.wA) && isequal(clean.B.history.w, ref.wB)
        "3 lossy: all rounds committed", ...
            allCommitted(lossy, rounds)
        "4 lossy == loss-free (bit-exact, A and B)", ...
            isequal(lossy.A.history.w, clean.A.history.w) && ...
            isequal(lossy.B.history.w, clean.B.history.w)
        "5 lossy: nodes end in the same round", ...
            lossy.A.committedRound == lossy.B.committedRound
    };

    fprintf("\n=============================================\n");
    for k = 1:size(checks, 1)
        fprintf("%-55s %s\n", checks{k, 1}, passFail(checks{k, 2}));
    end

    syncError = vecnorm(lossy.A.history.w - lossy.B.history.w) ./ ...
        max(vecnorm(lossy.A.history.w), realmin);

    fprintf("---------------------------------------------\n");
    fprintf("Lossy run: packets sent %d, dropped %d, decode failures %d\n", ...
        lossy.counts.sent, lossy.counts.dropped, lossy.counts.decodeFailures);
    fprintf("A retransmissions %d, B duplicate replies %d, FIN resends %d\n", ...
        lossy.A.counters.retransmissions, lossy.B.counters.duplicateRequests, ...
        lossy.counts.finResends);
    fprintf("Max node-to-node model difference ||wA-wB||/||wA|| = %.3e\n", max(syncError));
    fprintf("(float32 rounding of the peer update; not zero by design)\n");
    fprintf("=============================================\n");

    %% Save

    stamp = string(datetime('now', 'Format', 'yyyyMMdd_HHmmss'));
    prefix = fullfile(cfgA.simResultsDir, "SIM_twoNode_" + stamp);

    files = strings(1, 2);
    roles = ["A", "B"];
    for k = 1:2
        nodeResult = toNodeResult(lossy.(roles(k)), localA, cfgA);
        files(k) = prefix + "_node" + roles(k) + "_result.mat";
        save(files(k), 'nodeResult');
    end

    if ~isempty(lossy.rows)
        writetable(struct2table(vertcat(lossy.rows{:})), prefix + "_captures.csv");
    end

    summary = table("SIMULATION", rounds, lossProbability, ebn0Db, cfoHz, ...
        lossy.counts.sent, lossy.counts.dropped, lossy.counts.decodeFailures, ...
        lossy.A.counters.retransmissions, lossy.B.counters.duplicateRequests, ...
        lossy.A.committedRound, lossy.B.committedRound, max(syncError), ...
        all([checks{:, 2}]), ...
        'VariableNames', {'dataSource', 'rounds', 'lossProbability', 'ebn0Db', ...
        'cfoHz', 'packetsSent', 'packetsDropped', 'decodeFailures', ...
        'retransmissionsA', 'duplicateRepliesB', 'committedA', 'committedB', ...
        'maxSyncError', 'allChecksPassed'});
    writetable(summary, prefix + "_summary.csv");

    fprintf("Saved %s_*\n", prefix);

    combined = ddca2_combineResults(files(1), files(2));

    report = struct('checks', {checks}, 'summary', summary, 'clean', clean, ...
        'lossy', lossy, 'reference', ref, 'combined', combined);
end

%% ===================================================================

function run = runPair(cfgA, cfgB, localA, localB, lossProbability, channel, seed)
% Event loop: the node that transmits, then the other node's reaction.
% After any transmission that gets no reply, A (the only node that ever
% waits for a reply) receives a timeout.

    stream = RandStream('mt19937ar', 'Seed', seed);
    counts = struct('sent', 0, 'dropped', 0, 'decodeFailures', 0, 'finResends', 0);
    rows = {};

    sA = ddca2_nodeInit(cfgA, localA);
    sB = ddca2_nodeInit(cfgB, localB);

    [sB, outB] = ddca2_nodeStep(sB, struct('type', "start"), localB);
    [sA, outA] = ddca2_nodeStep(sA, struct('type', "start"), localA);

    sender = "A";
    out = outA;

    for iteration = 1:1000

        if sender == "A"
            listenSpec = outB.listen;
            listenerCfg = cfgB;
        else
            listenSpec = outA.listen;
            listenerCfg = cfgA;
        end

        packet = [];

        if ~isempty(out.transmit) && ~isempty(listenSpec)
            [packet, row, dropped] = simulateChannel(listenerCfg, out.transmit, ...
                listenSpec.acceptRounds, lossProbability, channel, stream);
            counts.sent = counts.sent + 1;
            counts.dropped = counts.dropped + double(dropped);

            if ~dropped
                rows{end + 1, 1} = row; %#ok<AGROW>
                counts.decodeFailures = counts.decodeFailures + double(isempty(packet));
            end

            fprintf("  %s sends %s(%d) [%s] -> %s\n", sender, out.transmit.sender, ...
                out.transmit.round, out.transmit.kind, ...
                outcome(packet, dropped));
        end

        if sender == "A"

            if ~isempty(packet)
                [sB, outB] = ddca2_nodeStep(sB, packetEvent(packet), localB);

                if ~isempty(outB.transmit)
                    sender = "B";
                    out = outB;
                    continue;
                end
            end

            if outA.status ~= "running"
                % A has sent FIN. If B missed it, resume A (sends FIN again).
                if sB.status == "running" && counts.finResends < 5
                    counts.finResends = counts.finResends + 1;
                    sA.status = "running";
                    [sA, outA] = ddca2_nodeStep(sA, struct('type', "start"), localA);
                    out = outA;
                    continue;
                end
                break;
            end

            [sA, outA] = ddca2_nodeStep(sA, struct('type', "timeout"), localA);

        else
            if isempty(packet)
                [sA, outA] = ddca2_nodeStep(sA, struct('type', "timeout"), localA);
            else
                [sA, outA] = ddca2_nodeStep(sA, packetEvent(packet), localA);
            end
        end

        if outA.status == "abort"
            fprintf("  A stopped: %s\n", outA.message);
            break;
        end

        sender = "A";
        out = outA;
    end

    fprintf("  A: %s | %s\n", sA.status, sA.message);
    fprintf("  B: %s | %s\n", sB.status, sB.message);

    run = struct('A', sA, 'B', sB, 'counts', counts, 'rows', {rows});
end

function [packet, row, dropped] = simulateChannel(cfg, transmit, acceptRounds, ...
    lossProbability, channel, stream)

    packet = [];
    row = [];
    dropped = rand(stream) < lossProbability;

    if dropped
        return;
    end

    fakeTx = ddca2_FakeTx();
    usrpSendVector(fakeTx, transmit.vector, cfg.samplesPerSymbol, ...
        transmit.round, transmit.sender);
    waveform = fakeTx.lastWaveform();
    release(fakeTx);

    fs = cfg.basebandSampleRate;
    captureLength = round(fs);
    startIndex = randi(stream, captureLength - numel(waveform) + 1);

    capture = complex(zeros(captureLength, 1));
    capture(startIndex:startIndex + numel(waveform) - 1) = waveform;

    n = (0:captureLength - 1).';
    capture = capture .* exp(1j * (2 * pi * channel.cfoHz * n / fs + 2 * pi * rand(stream)));

    % Eb/N0 -> per-sample SNR: the receiver averages samplesPerSymbol samples.
    perSampleSnrDb = channel.ebn0Db - 10 * log10(cfg.samplesPerSymbol);
    noiseVariance = 0.55 ^ 2 / 10 ^ (perSampleSnrDb / 10);
    capture = capture + sqrt(noiseVariance / 2) * complex( ...
        randn(stream, captureLength, 1), randn(stream, captureLength, 1));

    [packet, row] = ddca2_processCapture(cfg, capture, false, ...
        transmit.sender, acceptRounds);
end

function ref = referenceRun(cfgA, cfgB, localA, localB, rounds)
% Professor's per-round update (standard_CoCoA_2PC_usrp.m), both nodes,
% written out directly, with the same per-node generator seeds.

    previous = rng;
    rng(cfgA.rngSeed.A, 'twister');  stateA = rng;
    rng(cfgB.rngSeed.B, 'twister');  stateB = rng;

    n = localA.n;
    wA = zeros(n, 1);  wB = zeros(n, 1);
    alphaA = zeros(numel(localA.localSet), 1);
    alphaB = zeros(numel(localB.localSet), 1);

    ref = struct('wA', zeros(n, rounds), 'wB', zeros(n, rounds));

    for T = 1:rounds
        rng(stateA);
        [alphaTriA, wTriA, ~] = local_SVM(wA, alphaA, localA.m, cfgA.lambda, ...
            localA.ALocal, localA.yLocal, cfgA.H);
        stateA = rng;

        rng(stateB);
        [alphaTriB, wTriB, ~] = local_SVM(wB, alphaB, localB.m, cfgB.lambda, ...
            localB.ALocal, localB.yLocal, cfgB.H);
        stateB = rng;

        alphaA = alphaA + alphaTriA;
        alphaB = alphaB + alphaTriB;

        % The peer update travels as float32 (usrpSendVector).
        wA = wA + (wTriA + double(single(wTriB))) / 2;
        wB = wB + (wTriB + double(single(wTriA))) / 2;

        ref.wA(:, T) = wA;
        ref.wB(:, T) = wB;
    end

    rng(previous);
    fprintf("  reference computed for %d rounds\n", rounds);
end

function nodeResult = toNodeResult(state, local, cfg)

    h = state.history;
    count = numel(h.round);

    nodeResult = struct();
    nodeResult.dataSource = "SIMULATION";
    nodeResult.role = state.role;
    nodeResult.splitPoint = local.splitPoint;
    nodeResult.m = local.m;
    nodeResult.n = local.n;
    nodeResult.lambda = cfg.lambda;
    nodeResult.history = h;
    nodeResult.counters = state.counters;
    nodeResult.status = state.status;
    nodeResult.message = state.message;
    nodeResult.committedRound = state.committedRound;
    nodeResult.tentativeRound = state.pending.round;
    nodeResult.roundTable = table(repmat("SIMULATION", count, 1), h.round, ...
        h.computeTime, h.commTime, h.attempts, ...
        'VariableNames', {'dataSource', 'round', 'computeTimeSec', ...
        'commTimeSec', 'attempts'});
end

function event = packetEvent(packet)
    event = struct('type', "packet", 'sender', packet.sender, ...
        'round', packet.round, 'vector', packet.vector);
end

function ok = allCommitted(run, rounds)
    ok = run.A.committedRound == rounds && run.B.committedRound == rounds && ...
        run.A.status == "done" && run.B.status == "done";
end

function text = outcome(packet, dropped)
    if dropped
        text = "DROPPED (simulated loss)";
    elseif isempty(packet)
        text = "not decoded / not accepted";
    else
        text = sprintf("decoded %s(%d)", packet.sender, packet.round);
    end
end

function text = passFail(ok)
    if ok
        text = "PASS";
    else
        text = "FAIL";
    end
end
