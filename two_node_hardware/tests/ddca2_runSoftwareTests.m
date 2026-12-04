function results = ddca2_runSoftwareTests(simulationRounds)
% ddca2_runSoftwareTests  SOFTWARE ONLY. No USRP object is created and
% nothing is transmitted.
%
%   results = ddca2_runSoftwareTests()     % includes the 5-round simulation
%   results = ddca2_runSoftwareTests(0)    % packet and node tests only
%
% Output: results/validation/VALIDATION_<time>.log / .csv

    if nargin < 1 || isempty(simulationRounds)
        simulationRounds = 5;
    end

    cfg = ddca2_config("A");
    ddca2_addPaths(cfg);

    outDir = fullfile(cfg.integrationDir, 'results', 'validation');
    if ~isfolder(outDir)
        mkdir(outDir);
    end

    stamp = string(datetime('now', 'Format', 'yyyyMMdd_HHmmss'));
    logFile = fullfile(outDir, "VALIDATION_" + stamp + ".log");
    diary(char(logFile));
    cleanupDiary = onCleanup(@() diary('off'));

    names = strings(0, 1);
    passed = false(0, 1);
    details = strings(0, 1);

    function record(name, ok, detail)
        names(end + 1, 1) = name;
        passed(end + 1, 1) = logical(ok);
        details(end + 1, 1) = string(detail);
        fprintf("%-62s %s  %s\n", name, passFail(ok), detail);
    end

    fprintf("SOFTWARE-ONLY VALIDATION (no radio)  %s\n", stamp);
    fprintf("MATLAB %s\n\n", version);

    wtri = load(cfg.wTriFile, 'data');
    wtri = wtri.data;
    fs = cfg.basebandSampleRate;
    sps = cfg.samplesPerSymbol;

    %% P1: usrpSendVector waveform == packet builder, all 200 real packets

    mismatches = 0;
    for role = ["A", "B"]
        for T = 1:size(wtri.wTri.(role), 2)
            v = wtri.wTri.(role)(:, T);
            wf = sendViaFakeTx(v, sps, T, role);
            ref = ddca54_buildPacket(v, sps, T, role);
            mismatches = mismatches + double(~isequal(wf, ref.txWaveform));
        end
    end
    record("P1 usrpSendVector waveform == builder (200 real packets)", ...
        mismatches == 0, sprintf("%d mismatches", mismatches));

    %% P2: checksum of the reference packet

    p1 = ddca54_buildPacket(wtri.wTri.A(:, 1), sps, 1, "A");
    record("P2 checksum round 1 / sender A == 0xFBA05972", ...
        p1.checksumValue == uint32(hex2dec('FBA05972')), ...
        sprintf("0x%08X, %d bits", p1.checksumValue, numel(p1.frameBits)));

    %% P3: noise-free decode, all 200 packets, through ddca2_processCapture

    cfgOff = cfg;
    cfgOff.cfoCorrection = "off";
    bad = 0;
    for role = ["A", "B"]
        for T = 1:size(wtri.wTri.(role), 2)
            v = wtri.wTri.(role)(:, T);
            capture = placeInCapture(sendViaFakeTx(v, sps, T, role), fs, 30000 + 97 * T);
            [pkt, ~] = ddca2_processCapture(cfgOff, capture, false, role, T);
            ok = ~isempty(pkt) && pkt.sender == role && pkt.round == T && ...
                isequal(typecast(single(pkt.vector(:).'), 'uint32'), ...
                        typecast(single(v(:).'), 'uint32'));
            bad = bad + double(~ok);
        end
    end
    record("P3 noise-free decode: 54 float32 bit-exact, sender, round", ...
        bad == 0, sprintf("%d of 200 failed", bad));

    %% P4-P6: rejections

    v = wtri.wTri.A(:, 3);
    capture = placeInCapture(sendViaFakeTx(v, sps, 3, "A"), fs, 50000);

    [pkt, row] = ddca2_processCapture(cfgOff, capture, false, "B", 3);
    record("P4 wrong sender rejected (A packet, expecting B)", ...
        isempty(pkt) && row.stage == "header_reject", "stage " + row.stage);

    [pkt, row] = ddca2_processCapture(cfgOff, capture, false, "A", [4 5]);
    record("P5 wrong round rejected and flagged stale", ...
        isempty(pkt) && row.stale && row.decodedRound == 3, ...
        sprintf("stale=%d decodedRound=%g", row.stale, row.decodedRound));

    packet = ddca54_buildPacket(v, sps, 3, "A");
    fmt = packet.format;
    corruptBits = packet.frameBits;
    flipAt = fmt.payloadRange(1) + 100;
    corruptBits(flipAt) = ~corruptBits(flipAt);
    corruptWave = ddca54_modulateFrame(corruptBits, sps);
    [pkt, row] = ddca2_processCapture(cfgOff, placeInCapture(corruptWave, fs, 50000), ...
        false, "A", 3);
    record("P6 one flipped payload bit -> checksum reject, not accepted", ...
        isempty(pkt) && row.stage == "checksum_reject", "stage " + row.stage);

    %% P7: noise + random phase + CFO, with and without CFO correction

    rng(7, 'twister');
    for cfoHz = [0 1500 3000 4500]
        okAuto = 0;
        okOff = 0;
        trials = 10;
        for k = 1:trials
            T = k;
            v = wtri.wTri.B(:, T);
            capture = placeInCapture(sendViaFakeTx(v, sps, T, "B"), fs, randi(100000));
            capture = impair(capture, fs, cfoHz, 12, sps);
            pktAuto = ddca2_processCapture(cfg, capture, false, "B", T);
            pktOff = ddca2_processCapture(cfgOff, capture, false, "B", T);
            okAuto = okAuto + double(~isempty(pktAuto));
            okOff = okOff + double(~isempty(pktOff));
        end
        detail = sprintf("auto %d/%d, off %d/%d", okAuto, trials, okOff, trials);
        record(sprintf("P7 Eb/N0 12 dB, CFO %4d Hz: auto-CFO decodes all", cfoHz), ...
            okAuto == trials, detail);
    end

    %% P8: packet split across two 1 s captures is decoded after the join

    v = wtri.wTri.A(:, 2);
    wf = sendViaFakeTx(v, sps, 2, "A");
    stream = complex(zeros(2 * fs, 1));
    splitStart = fs - 30000;
    stream(splitStart:splitStart + numel(wf) - 1) = wf;
    first = stream(1:fs);
    second = stream(fs + 1:end);
    alone = ddca2_processCapture(cfgOff, second, false, "A", 2);
    joined = ddca2_processCapture(cfgOff, ...
        [first(end - cfg.captureOverlapSamples + 1:end); second], false, "A", 2);
    record("P8 split packet: lost alone, decoded with capture overlap", ...
        isempty(alone) && ~isempty(joined), ...
        sprintf("alone=%d joined=%d", ~isempty(alone), ~isempty(joined)));

    %% N1-N3: node computation and aggregation (needs the dataset)

    ds = ddca2_loadDataset(cfg);
    localA = ddca2_localData(ds, "A");
    localB = ddca2_localData(ds, "B");

    record("N0 dataset: 54 x 581008, split 290504 / 290504", ...
        ds.n == 54 && ds.m == 581008 && numel(localA.localSet) == 290504 && ...
        numel(localB.localSet) == 290504, sprintf("n=%d m=%d", ds.n, ds.m));

    cfgB = ddca2_config("B");
    sA = ddca2_nodeInit(cfg, localA);
    sB = ddca2_nodeInit(cfgB, localB);

    [sA, outA] = ddca2_nodeStep(sA, struct('type', "start"), localA);
    wTriA = sA.pending.wTri;
    alphaTriA = sA.pending.alphaTri;
    record("N1 A computes a 54-element update with local_SVM", ...
        numel(wTriA) == 54 && all(isfinite(wTriA)) && norm(wTriA) > 0 && ...
        ~isempty(outA.transmit) && outA.transmit.round == 1 && ...
        outA.transmit.sender == "A" && numel(outA.transmit.vector) == 54, ...
        sprintf("norm %.6e, nonzero alpha %d", norm(wTriA), nnz(alphaTriA)));

    record("N2 wTri == ALocal * alphaTri and 0 <= alpha <= 1/m", ...
        norm(wTriA - localA.ALocal * alphaTriA) <= 1e-12 * max(norm(wTriA), 1) && ...
        all(alphaTriA >= 0) && all(alphaTriA <= 1 / localA.m + eps), ...
        sprintf("residual %.2e", norm(wTriA - localA.ALocal * alphaTriA)));

    [sB, outB] = ddca2_nodeStep(sB, struct('type', "start"), localB);
    eventA = struct('type', "packet", 'sender', "A", 'round', 1, ...
        'vector', double(single(wTriA)));
    [sB, outB] = ddca2_nodeStep(sB, eventA, localB);
    wTriB = sB.pending.wTri;
    eventB = struct('type', "packet", 'sender', "B", 'round', 1, ...
        'vector', double(single(wTriB)));
    [sA, outA] = ddca2_nodeStep(sA, eventB, localA);

    expectedA = (wTriA + double(single(wTriB))) / 2;
    record("N3 A commits round 1: w = (wTriA + single(wTriB))/2, A(2) sent", ...
        sA.committedRound == 1 && isequal(sA.w, expectedA) && ...
        outA.transmit.round == 2, sprintf("committed %d", sA.committedRound));

    record("N4 B holds round 1 tentative until A(2)", ...
        sB.committedRound == 0 && sB.pending.round == 1 && ...
        outB.transmit.kind == "reply", ...
        sprintf("committed %d tentative %d", sB.committedRound, sB.pending.round));

    [sB2, outDup] = ddca2_nodeStep(sB, eventA, localB);
    record("N5 duplicate A(1): B resends the SAME reply, no recompute", ...
        isequal(outDup.transmit.vector, wTriB) && sB2.committedRound == 0 && ...
        sB2.counters.duplicateRequests == 1 && isequal(sB2.rngState, sB.rngState), ...
        "kind " + outDup.transmit.kind);

    eventA2 = struct('type', "packet", 'sender', "A", 'round', 2, ...
        'vector', double(single(outA.transmit.vector)));
    [sB, ~] = ddca2_nodeStep(sB, eventA2, localB);
    expectedB = (wTriB + double(single(wTriA))) / 2;
    record("N6 A(2) commits B's round 1 with the professor's rule", ...
        sB.committedRound == 1 && isequal(sB.history.w(:, 1), expectedB) && ...
        sB.pending.round == 2, sprintf("committed %d", sB.committedRound));

    record("N7 node models agree to float32 rounding after round 1", ...
        norm(sA.w - sB.history.w(:, 1)) / norm(sA.w) < 1e-6, ...
        sprintf("relative difference %.2e", norm(sA.w - sB.history.w(:, 1)) / norm(sA.w)));

    sAt = sA;
    for k = 1:sAt.protocol.maxAttempts
        [sAt, outT] = ddca2_nodeStep(sAt, struct('type', "timeout"), localA);
    end
    record("N8 A gives up after maxAttempts with its committed round intact", ...
        outT.status == "abort" && sAt.committedRound == 1 && ...
        sAt.counters.retransmissions == sAt.protocol.maxAttempts - 1, ...
        sprintf("attempts %d, status %s", sAt.pending.attempts, outT.status));

    ds = []; localA = []; localB = []; %#ok<NASGU>

    %% S1: five-round two-node simulation (real waveform path, loss, CFO)

    if simulationRounds > 0
        report = ddca2_simulateTwoNodes(simulationRounds, 0.3, 15, 2500);
        for k = 1:size(report.checks, 1)
            record("S" + report.checks{k, 1}, report.checks{k, 2}, "");
        end
        record("S6 lossy run exercised retransmission or duplicate handling", ...
            report.summary.retransmissionsA > 0 || report.summary.duplicateRepliesB > 0, ...
            sprintf("retransmissions %d, duplicate replies %d", ...
            report.summary.retransmissionsA, report.summary.duplicateRepliesB));
    end

    %% Summary

    results = table(names, passed, details, 'VariableNames', {'check', 'passed', 'detail'});
    writetable(results, fullfile(outDir, "VALIDATION_" + stamp + ".csv"));

    fprintf("\n%d of %d checks passed. Saved %s\n", sum(passed), numel(passed), ...
        fullfile(outDir, "VALIDATION_" + stamp + ".*"));
end

%% Helpers

function wf = sendViaFakeTx(vector, sps, roundNumber, sender)
    fakeTx = ddca2_FakeTx();
    usrpSendVector(fakeTx, vector, sps, roundNumber, sender);
    wf = fakeTx.lastWaveform();
    release(fakeTx);
end

function capture = placeInCapture(waveform, fs, startIndex)
    capture = complex(zeros(fs, 1));
    capture(startIndex:startIndex + numel(waveform) - 1) = waveform;
end

function x = impair(x, fs, cfoHz, ebn0Db, sps)
    n = (0:numel(x) - 1).';
    x = x .* exp(1j * (2 * pi * cfoHz * n / fs + 2 * pi * rand));
    noiseVariance = 0.55 ^ 2 / 10 ^ ((ebn0Db - 10 * log10(sps)) / 10);
    x = x + sqrt(noiseVariance / 2) * complex(randn(size(x)), randn(size(x)));
end

function text = passFail(ok)
    if ok
        text = "PASS";
    else
        text = "FAIL";
    end
end
