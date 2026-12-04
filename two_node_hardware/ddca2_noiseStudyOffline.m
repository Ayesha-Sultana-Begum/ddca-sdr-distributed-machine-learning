function study = ddca2_noiseStudyOffline(manifestFile, opts)
% ddca2_noiseStudyOffline  SOFTWARE ONLY. Analyses saved two-USRP DDCA runs
% (noise study) from their log files. No radio object is created and
% nothing is transmitted; the saved files are only read.
%
%   study = ddca2_noiseStudyOffline()
%   study = ddca2_noiseStudyOffline("results/noise_experiments/noise_study_runs.csv")
%   study = ddca2_noiseStudyOffline(manifest, "Tag", "rerun")
%
% INPUT: a run list (CSV, one row per run) that names, for node A and node B,
% the folder and file prefix of the saved RF_node<role>_<stamp>_* files.
% Folders are relative to the run list's own folder. See noise_study_runs.csv.
%
% OUTPUT: a NEW folder <run list folder>/noise_study_<yyyyMMdd_HHmmss>[_tag]/
%   tables/run_summary.csv          one row per run (outcome, counters, power)
%   tables/run_config.csv           saved cfg values per node (configured values)
%   tables/convergence_per_round.csv  recomputed duality gap per COMMITTED round
%   tables/captures_classified.csv  every 1 s capture, both receivers, classified
%   tables/capture_class_counts.csv counts per run, receiver and class
%   tables/attempts_classified.csv  every listen phase of node A, with its cause
%   tables/input_files_sha256.csv   SHA-256 of every input before and after
%   tables/analysis_parameters.csv  all thresholds used
%   study.mat, analysis_log.txt
% The function refuses to run if the output folder already exists.
%
% WHAT IS MEASURED AND WHAT IS ESTIMATED
%   Configured : added noise (cfg.addedNoiseDbFs, read from each node's
%                saved cfg), gains, copies, timeouts.
%   Measured   : status, committed rounds, counters, times, capture stage,
%                capture power (signal + real noise + ADDED noise),
%                CFO-tone strength.
%   Recomputed : duality gap P(w) - D(alpha) and ||wA - wB|| / ||wA|| from
%                the saved models, as ddca2_combineResults.
%   Estimated  : packet power = (capture power - receiver floor) x capture
%                length / packet length; Eb/N0 = packet power - added noise
%                + 10 log10(samples per symbol). Both assume the whole
%                packet lies inside the capture and that the added noise
%                dominates the real receiver noise (true for -12..-18 dBFS,
%                real floor about -82 dBFS). Eb/N0 is NOT given for clean
%                receivers.
%
% ABORTED RUNS: only committed rounds get a convergence row. A run with no
% committed round has no gap at all (finalDualityGap = NaN with a reason).
% No value is interpolated or carried forward.
%
% FAILURE CLASSES (per capture)
%   accepted, stale_valid_packet, checksum_failure (complete packet, bad
%   checksum), sync_header_failure (preamble/header rejected),
%   truncated_fragment (packet cut by the capture edge),
%   energy_fragment_no_sync (peer energy but no packet start found),
%   empty_capture (no peer energy; NOT a failure). Captures where the radio
%   returned no samples are not logged by the receive loop and cannot be
%   counted here.
%
% ATTEMPT CAUSES (per node-A listen phase, after one A transmission)
%   success, noise_checksum, sync_header, switching_fragment [ESTIMATE],
%   no_reply_energy, AtoB_loss, ambiguous_energy, ambiguous_no_reference.
%   Two peer-energy detectors are reported side by side:
%     legacy : CFO-tone strength >= 15 dB on every receiver. This is the
%              method of the verified 2026-10-26 analysis (all_runs_logs.py).
%     auto   : tone >= 15 dB on receivers WITH added noise; capture power
%              >= receiver floor + 6 dB on CLEAN receivers, where the tone
%              also fires on empty air.

    arguments
        manifestFile (1, 1) string = ""
        opts.OutputRoot (1, 1) string = ""
        opts.Tag (1, 1) string = ""
        opts.ToneThresholdDb (1, 1) double = 15
        opts.QuietToneDb (1, 1) double = 14
        opts.CleanEnergyRiseDb (1, 1) double = 6
        opts.FragmentCopyFraction (1, 1) double = 0.6
        opts.AssumedFloorDbFs (1, 1) double = -83
    end

    integrationDir = string(fileparts(mfilename('fullpath')));

    if manifestFile == ""
        manifestFile = fullfile(integrationDir, "results", "noise_experiments", ...
            "noise_study_runs.csv");
    end
    manifestFile = absolutePath(manifestFile, pwd);
    if ~isfile(manifestFile)
        error("Run list not found: %s", manifestFile);
    end
    manifestDir = string(fileparts(manifestFile));

    if opts.OutputRoot == ""
        opts.OutputRoot = manifestDir;
    end

    if opts.Tag ~= "" && ~matches(opts.Tag, regexpPattern('[A-Za-z0-9_+\-.]+'))
        error("Tag may contain only letters, digits, _ + - .");
    end

    %% New output folder (never reused)

    startedAt = datetime('now');
    stamp = string(datetime(startedAt, 'Format', 'yyyyMMdd_HHmmss'));
    folderName = "noise_study_" + stamp;
    if opts.Tag ~= ""
        folderName = folderName + "_" + opts.Tag;
    end
    outDir = fullfile(opts.OutputRoot, folderName);

    if isfolder(outDir) || isfile(outDir)
        error("Output folder %s already exists. Nothing was written.", outDir);
    end
    mkdir(outDir);
    tableDir = fullfile(outDir, "tables");
    mkdir(tableDir);

    diary(char(fullfile(outDir, "analysis_log.txt")));
    cleanupDiary = onCleanup(@() diary('off'));

    fprintf("=============================================================\n");
    fprintf("ddca2_noiseStudyOffline  SOFTWARE ONLY (saved files, no radio)\n");
    fprintf("Started  : %s\n", string(startedAt));
    fprintf("MATLAB   : %s\n", version);
    fprintf("Run list : %s\n", manifestFile);
    fprintf("Output   : %s\n", outDir);
    fprintf("=============================================================\n");

    %% Run list and input files

    runs = readManifest(manifestFile);
    runs = runs(runs.include, :);

    if isempty(runs)
        error("The run list has no included run.");
    end

    cfg = ddca2_config("A");

    if ~isfile(cfg.datasetCacheFile)
        % ddca2_loadDataset would rebuild and WRITE the cache; refuse instead.
        error("Dataset cache %s not found. This analysis only reads files.", ...
            cfg.datasetCacheFile);
    end

    inputFiles = string(manifestFile);
    inputFiles(end + 1, 1) = string(cfg.datasetCacheFile);
    nodeFiles = struct();

    for k = 1:height(runs)
        for role = ["A", "B"]
            folder = absolutePath(runs.("dir" + role)(k), manifestDir);
            prefix = fullfile(folder, runs.("prefix" + role)(k));
            f = struct('result', prefix + "_result.mat", ...
                'events', prefix + "_events.csv", ...
                'captures', prefix + "_captures.csv", ...
                'rounds', prefix + "_rounds.csv");

            for name = ["result", "events", "captures"]
                if ~isfile(f.(name))
                    error("Run %s node %s: required file missing: %s", ...
                        runs.runId(k), role, f.(name));
                end
                inputFiles(end + 1, 1) = f.(name); %#ok<AGROW>
            end

            if isfile(f.rounds)
                inputFiles(end + 1, 1) = f.rounds; %#ok<AGROW>
            end

            nodeFiles.(char(runs.runId(k) + "_" + role)) = f;
        end
    end

    inputFiles = unique(inputFiles, 'stable');
    fprintf("Input files: %d. Hashing (before)...\n", numel(inputFiles));
    hashBefore = sha256Files(inputFiles);

    %% Dataset and duality-gap functions (as ddca2_combineResults lines 44-49)

    ds = ddca2_loadDataset(cfg);
    lambda = ds.lambda;
    m = ds.m;
    A = ds.A;
    dualFn = @(alpha) sum(alpha) - 1 / (2 * lambda) * norm(A * alpha)^2;
    primalFn = @(w) (lambda / 2) * (w' * w) + ...
        1 / m * sum(max(0, 1 - lambda * m * (A' * w)));

    packetSamples = (64 + 64 + cfg.vectorLength * 32 + 32 + 1) * cfg.samplesPerSymbol;

    params = struct( ...
        'toneThresholdDb', opts.ToneThresholdDb, ...
        'quietToneDb', opts.QuietToneDb, ...
        'cleanEnergyRiseDb', opts.CleanEnergyRiseDb, ...
        'fragmentCopyFraction', opts.FragmentCopyFraction, ...
        'assumedFloorDbFs', opts.AssumedFloorDbFs, ...
        'packetSamples', packetSamples, ...
        'samplesPerSymbol', cfg.samplesPerSymbol, ...
        'ebn0OffsetDb', 10 * log10(cfg.samplesPerSymbol));

    %% Reference run (bit-identity check)

    refIndex = find(runs.isReference, 1);
    if isempty(refIndex)
        error("The run list needs one run with isReference = true.");
    end
    ref = struct();
    ref.runId = runs.runId(refIndex);
    ref.a = loadNode(nodeFiles.(char(ref.runId + "_A")).result);
    ref.b = loadNode(nodeFiles.(char(ref.runId + "_B")).result);

    %% Per run

    summaryRows = cell(height(runs), 1);
    configRows = cell(0, 1);
    roundTables = cell(height(runs), 1);
    captureTables = cell(height(runs), 1);
    attemptTables = cell(height(runs), 1);
    trialCount = containers.Map('KeyType', 'char', 'ValueType', 'double');

    for k = 1:height(runs)
        run = runs(k, :);
        fA = nodeFiles.(char(run.runId + "_A"));
        fB = nodeFiles.(char(run.runId + "_B"));

        conditionKey = char(run.condition);
        if isKey(trialCount, conditionKey)
            trialCount(conditionKey) = trialCount(conditionKey) + 1;
        else
            trialCount(conditionKey) = 1;
        end

        fprintf("\n--- %s (%s, trial %d of this condition) ---\n", run.runId, ...
            run.condition, trialCount(conditionKey));

        [S, cfgRows, roundT, capT, attT] = analyseRun(run, fA, fB, ref, ...
            primalFn, dualFn, ds, params);

        S.trialInCondition = trialCount(conditionKey);
        summaryRows{k} = S;
        configRows = [configRows; cfgRows]; %#ok<AGROW>
        roundTables{k} = roundT;
        captureTables{k} = capT;
        attemptTables{k} = attT;
    end

    summary = struct2table(vertcat(summaryRows{:}));

    % Trials per condition, on every row
    summary.trialsInCondition = zeros(height(summary), 1);
    for k = 1:height(summary)
        summary.trialsInCondition(k) = sum(summary.condition == summary.condition(k));
    end

    config = struct2table(vertcat(configRows{:}));
    rounds = vertcat(roundTables{:});
    captures = vertcat(captureTables{:});
    attempts = vertcat(attemptTables{:});
    classCounts = captureClassCounts(captures);

    %% Hashes after

    fprintf("\nHashing inputs (after)...\n");
    hashAfter = sha256Files(inputFiles);
    unchanged = hashBefore == hashAfter;
    hashTable = table(inputFiles, hashBefore, hashAfter, unchanged, ...
        'VariableNames', {'file', 'sha256_before', 'sha256_after', 'unchanged'});

    if all(unchanged)
        fprintf("All %d input files unchanged (SHA-256 before = after).\n", numel(inputFiles));
    else
        fprintf(2, "WARNING: %d input file(s) changed during the analysis!\n", sum(~unchanged));
    end

    %% Save

    paramTable = table(string(fieldnames(params)), ...
        string(struct2cell(params)), 'VariableNames', {'parameter', 'value'});

    writetable(summary, fullfile(tableDir, "run_summary.csv"));
    writetable(config, fullfile(tableDir, "run_config.csv"));
    writetable(rounds, fullfile(tableDir, "convergence_per_round.csv"));
    writetable(captures, fullfile(tableDir, "captures_classified.csv"));
    writetable(classCounts, fullfile(tableDir, "capture_class_counts.csv"));
    writetable(attempts, fullfile(tableDir, "attempts_classified.csv"));
    writetable(hashTable, fullfile(tableDir, "input_files_sha256.csv"));
    writetable(paramTable, fullfile(tableDir, "analysis_parameters.csv"));

    study = struct();
    study.createdAt = string(startedAt);
    study.matlabVersion = string(version);
    study.manifestFile = manifestFile;
    study.outDir = outDir;
    study.referenceRun = ref.runId;
    study.params = params;
    study.runs = runs;
    study.summary = summary;
    study.config = config;
    study.rounds = rounds;
    study.captures = captures;
    study.attempts = attempts;
    study.classCounts = classCounts;
    study.inputHashes = hashTable;
    study.inputsUnchanged = all(unchanged);

    save(fullfile(outDir, "study.mat"), 'study');

    fprintf("\nRuns analysed: %d. Committed-round rows: %d. Captures: %d. Attempts: %d.\n", ...
        height(summary), height(rounds), height(captures), height(attempts));
    fprintf("Saved %s\n", outDir);
end

%% ======================================================================
% One run
% ======================================================================

function [S, cfgRows, roundT, capT, attT] = analyseRun(run, fA, fB, ref, ...
        primalFn, dualFn, ds, params)

    a = loadNode(fA.result);
    b = loadNode(fB.result);

    if a.role ~= "A" || b.role ~= "B"
        error("Run %s: node files are not A and B.", run.runId);
    end
    if a.dataSource ~= "RF_MEASUREMENT" || b.dataSource ~= "RF_MEASUREMENT"
        error("Run %s: not an RF measurement (dataSource %s / %s).", ...
            run.runId, a.dataSource, b.dataSource);
    end
    if a.m ~= ds.m || a.splitPoint ~= ds.splitPoint || a.lambda ~= ds.lambda
        error("Run %s: dataset does not match the result files.", run.runId);
    end

    noiseA = cfgValue(a.cfg, 'addedNoiseDbFs', NaN);
    noiseB = cfgValue(b.cfg, 'addedNoiseDbFs', NaN);
    noiseMatches = sameNumber(noiseA, run.expectedNoiseA_dBFS) && ...
        sameNumber(noiseB, run.expectedNoiseB_dBFS);

    if ~noiseMatches
        fprintf(2, "  NOTE: saved cfg noise (A %g, B %g) differs from the run list (A %g, B %g).\n", ...
            noiseA, noiseB, run.expectedNoiseA_dBFS, run.expectedNoiseB_dBFS);
    end

    cfgRows = {configRow(run.runId, "A", a); configRow(run.runId, "B", b)};
    roundsPlanned = cfgValue(a.cfg, 'rounds', NaN);

    %% Convergence: committed rounds only

    hA = a.history;
    hB = b.history;
    [roundNumbers, ia, ib] = intersect(hA.round(:), hB.round(:));
    count = numel(roundNumbers);

    gap = nan(count, 1);
    modelDiff = nan(count, 1);
    identA = false(count, 1);
    identB = false(count, 1);

    for j = 1:count
        alphaFull = zeros(ds.m, 1);
        alphaFull(1:a.splitPoint) = full(hA.alpha{ia(j)});
        alphaFull(a.splitPoint + 1:ds.m) = full(hB.alpha{ib(j)});
        wA = hA.w(:, ia(j));
        wB = hB.w(:, ib(j));
        gap(j) = primalFn(wA) - dualFn(alphaFull);
        modelDiff(j) = norm(wA - wB) / max(norm(wA), realmin);

        rA = find(ref.a.history.round(:) == roundNumbers(j), 1);
        rB = find(ref.b.history.round(:) == roundNumbers(j), 1);
        identA(j) = ~isempty(rA) && isequal(wA, ref.a.history.w(:, rA));
        identB(j) = ~isempty(rB) && isequal(wB, ref.b.history.w(:, rB));
    end

    computeA = col(hA.computeTime);
    commA = col(hA.commTime);
    attemptsA = col(hA.attempts);
    attemptsB = col(hB.attempts);
    computeA = computeA(ia);
    commA = commA(ia);
    attemptsA = attemptsA(ia);
    attemptsB = attemptsB(ib);
    elapsed = cumsum(computeA + commA);

    roundT = table(repmat(run.runId, count, 1), repmat(run.condition, count, 1), ...
        repmat(noiseA, count, 1), roundNumbers(:), gap, modelDiff, computeA, commA, ...
        elapsed, attemptsA, attemptsA - 1, attemptsB, identA, identB, ...
        'VariableNames', {'runId', 'condition', 'addedNoiseA_dBFS_cfg', 'round', ...
        'dualityGap', 'modelDifferenceAB', 'computeTimeA_s', 'commTimeA_s', ...
        'elapsedA_s', 'attemptsA', 'retransmissionsA', 'repliesB', ...
        'modelABitIdenticalToReference', 'modelBBitIdenticalToReference'});

    onlyOneNode = numel(setxor(hA.round(:), hB.round(:)));

    %% Logs

    evA = readLog(fA.events, ["time", "phase", "kind", "result"]);
    evB = readLog(fB.events, ["time", "phase", "kind", "result"]);
    capA = readLog(fA.captures, ["capturedAt", "stage", "acceptRounds"]);
    capB = readLog(fB.captures, ["capturedAt", "stage", "acceptRounds"]);

    capA = assignListens(capA, evA, run.runId, "A");
    capB = assignListens(capB, evB, run.runId, "B");

    [capA, infoA] = classifyCaptures(capA, noiseA, params);
    [capB, infoB] = classifyCaptures(capB, noiseB, params);

    capT = [captureOutput(capA, run, "A", "B->A", noiseA); ...
            captureOutput(capB, run, "B", "A->B", noiseB)];

    attT = classifyAttempts(run, evA, evB, capA, infoA, params);

    %% Summary row

    S = struct();
    S.runId = run.runId;
    S.condition = run.condition;
    S.sessionDate = run.sessionDate;
    S.trialInCondition = NaN;
    S.addedNoiseA_dBFS_cfg = noiseA;
    S.addedNoiseB_dBFS_cfg = noiseB;
    S.noiseMatchesRunList = noiseMatches;
    S.statusA = string(a.status);
    S.statusB = string(b.status);
    S.roundsPlanned = roundsPlanned;
    S.committedA = a.committedRound;
    S.committedB = b.committedRound;
    S.tentativeB = b.tentativeRound;
    S.completed = a.committedRound >= roundsPlanned && b.committedRound >= roundsPlanned ...
        && a.status == "done" && b.status == "done";
    S.aborted = a.status == "abort" || b.status == "abort";
    S.abortedInRound = NaN;
    if a.status == "abort"
        S.abortedInRound = a.tentativeRound;
    end
    S.messageA = string(a.message);
    S.messageB = string(b.message);

    S.roundsWithGap = count;
    S.roundsCommittedByOneNodeOnly = onlyOneNode;
    if count > 0
        S.lastCommonRound = roundNumbers(end);
        S.finalDualityGap = gap(end);
        S.gapNote = "gap after round " + roundNumbers(end) + " (committed by both nodes)";
        S.maxModelDifferenceAB = max(modelDiff);
        S.modelsBitIdenticalToReference = string(all(identA) && all(identB));
        S.totalCommTimeA_s = sum(commA);
        S.totalComputeTimeA_s = sum(computeA);
        S.meanCommTimePerRoundA_s = mean(commA);
        S.commTimeScope = "committed rounds 1-" + roundNumbers(end);
    else
        S.lastCommonRound = NaN;
        S.finalDualityGap = NaN;
        S.gapNote = "no round committed by both nodes; no gap exists";
        S.maxModelDifferenceAB = NaN;
        S.modelsBitIdenticalToReference = "n/a (no committed round)";
        S.totalCommTimeA_s = NaN;
        S.totalComputeTimeA_s = NaN;
        S.meanCommTimePerRoundA_s = NaN;
        S.commTimeScope = "none committed";
    end

    S.protocolDurationA_s = protocolDuration(evA);
    S.protocolDurationB_s = protocolDuration(evB);
    S.timeToAbortA_s = NaN;
    if a.status == "abort"
        S.timeToAbortA_s = S.protocolDurationA_s;
    end

    % Counters (from the saved node state)
    S.updateTransmissionsA = a.counters.updateTransmissions;
    S.retransmissionsA = a.counters.retransmissions;
    S.timeoutsA = a.counters.timeouts;
    S.ignoredPacketsA = a.counters.ignoredPackets;
    S.repliesSentB = b.counters.repliesSent;
    S.duplicateRepliesB = b.counters.duplicateRequests;
    S.timeoutsB = b.counters.timeouts;
    S.ignoredPacketsB = b.counters.ignoredPackets;

    % Same quantities counted from the event logs (cross-check)
    S.txUpdateEventsA = sum(evA.phase == "transmit" & evA.kind == "update");
    S.txRetransmitEventsA = sum(evA.phase == "transmit" & evA.kind == "retransmit");
    S.txFinEventsA = sum(evA.phase == "transmit" & evA.kind == "fin");
    S.txReplyEventsB = sum(evB.phase == "transmit" & evB.kind == "reply");
    S.txDuplicateReplyEventsB = sum(evB.phase == "transmit" & evB.kind == "duplicate_reply");
    S.underrunsA = sum(evA.underruns(evA.phase == "transmit"));
    S.underrunsB = sum(evB.underruns(evB.phase == "transmit"));

    % Capture classes (auto detector)
    for role = ["A", "B"]
        if role == "A"
            c = capA;
        else
            c = capB;
        end
        S.("captures" + role) = height(c);
        S.("accepted" + role) = sum(c.captureClass == "accepted");
        S.("stale" + role) = sum(c.captureClass == "stale_valid_packet");
        S.("checksumFailures" + role) = sum(c.captureClass == "checksum_failure");
        S.("syncHeaderFailures" + role) = sum(c.captureClass == "sync_header_failure");
        S.("truncatedFragments" + role) = sum(c.captureClass == "truncated_fragment");
        S.("energyFragmentsNoSync" + role) = sum(c.captureClass == "energy_fragment_no_sync");
        S.("emptyCaptures" + role) = sum(c.captureClass == "empty_capture");
        S.("overflows" + role) = sum(c.overflow ~= 0);
        S.("zeroSampleCaptures" + role) = sum(c.samples <= 0);
    end

    % Attempt causes at node A (auto and legacy detector)
    causes = ["success", "noise_checksum", "sync_header", "switching_fragment", ...
        "no_reply_energy", "AtoB_loss", "ambiguous_energy", "ambiguous_no_reference"];
    S.attemptsA = height(attT);
    for cause = causes
        S.("attempts_" + cause) = sum(attT.cause == cause);
    end
    for cause = causes
        S.("attemptsLegacy_" + cause) = sum(attT.causeLegacy == cause);
    end
    S.attemptsBPairingVerified = all(attT.bPairingVerified);

    % Packet power and Eb/N0 (ESTIMATES)
    S.receiverFloorA_dBFS = infoA.floorDb;
    S.receiverFloorA_method = infoA.floorMethod;
    S.receiverFloorB_dBFS = infoB.floorDb;
    S.receiverFloorB_method = infoB.floorMethod;
    S = addPowerStats(S, "BtoA", capA);
    S = addPowerStats(S, "AtoB", capB);

    pp = capA.packetPowerDbFs_est(isPacket(capA));
    pp = pp(~isnan(pp));
    S.BtoA_packetPowerUpperBound_dBFS_est = NaN;
    S.BtoA_upperBoundNote = "";
    if isempty(pp)
        ub = max(capA.risePowerDbFs_est);
        if isfinite(ub)
            S.BtoA_packetPowerUpperBound_dBFS_est = ub;
            S.BtoA_upperBoundNote = "no complete packet at A; largest capture-power " + ...
                "rise above the floor, scaled to one packet (upper bound, includes noise fluctuation)";
        end
    end

    if isfinite(noiseA)
        e = capA.EbN0_dB_est(isPacket(capA));
        e = e(~isnan(e));
        S.EbN0A_n = numel(e);
        S.EbN0A_median_dB_est = medianOrNaN(e);
        S.EbN0A_min_dB_est = minOrNaN(e);
        S.EbN0A_max_dB_est = maxOrNaN(e);
        S.EbN0A_upperBound_dB_est = S.BtoA_packetPowerUpperBound_dBFS_est - noiseA + params.ebn0OffsetDb;
        S.EbN0A_note = "ESTIMATE: packet power - added noise + 10log10(sps)";
    else
        S.EbN0A_n = 0;
        S.EbN0A_median_dB_est = NaN;
        S.EbN0A_min_dB_est = NaN;
        S.EbN0A_max_dB_est = NaN;
        S.EbN0A_upperBound_dB_est = NaN;
        S.EbN0A_note = "n/a: no added noise at A (clean receiver, not noise-limited)";
    end

    S.firstEventTimeA = string(evA.time(1));
    S.runList_notes = run.notes;

    fprintf("  status A/B %s/%s, committed %d/%d, final gap %s, retx %d, dupB %d\n", ...
        S.statusA, S.statusB, S.committedA, S.committedB, num2str(S.finalDualityGap, 10), ...
        S.retransmissionsA, S.duplicateRepliesB);
    fprintf("  B->A packet power median %s dBFS (n=%d), A->B %s dBFS (n=%d)\n", ...
        num2str(S.BtoA_packetPower_median_dBFS_est, 4), S.BtoA_packets_n, ...
        num2str(S.AtoB_packetPower_median_dBFS_est, 4), S.AtoB_packets_n);
end

%% ======================================================================
% Captures
% ======================================================================

function cap = assignListens(cap, ev, runId, role)
% Captures are written in order; each listen event says how many it used.
    listenRows = find(ev.phase == "listen");
    n = ev.captures(listenRows);
    if sum(n) ~= height(cap)
        error("Run %s node %s: listen events count %d captures, file has %d.", ...
            runId, role, sum(n), height(cap));
    end
    cap.listenIndex = repelem((1:numel(n)).', n(:));
    cap.indexInListen = zeros(height(cap), 1);
    for k = 1:numel(n)
        rows = cap.listenIndex == k;
        cap.indexInListen(rows) = (1:sum(rows)).';
    end
    cap.captureIndex = (1:height(cap)).';
end

function [cap, info] = classifyCaptures(cap, noiseDb, p)

    noisy = isfinite(noiseDb);
    lin = @(db) 10 .^ (db / 10);
    noSync = cap.stage == "no_sync";

    % Receiver floor (for the packet-power estimate)
    if noisy
        empty = noSync & cap.cfoStrengthDb < p.quietToneDb;
        if any(empty)
            floorLin = mean(lin(cap.powerDbFs(empty)));
            info.floorMethod = "mean power of empty-air captures (tone < " + p.quietToneDb + " dB)";
        else
            floorLin = lin(p.assumedFloorDbFs);
            info.floorMethod = "assumed " + p.assumedFloorDbFs + " dBFS (no empty capture)";
        end
    else
        if any(noSync)
            floorLin = lin(median(cap.powerDbFs(noSync)));
            info.floorMethod = "median power of no_sync captures";
        else
            floorLin = lin(p.assumedFloorDbFs);
            info.floorMethod = "assumed " + p.assumedFloorDbFs + " dBFS (no no_sync capture)";
        end
    end
    info.floorDb = 10 * log10(floorLin);
    info.noisy = noisy;

    % Peer-energy detectors
    cap.energyLegacy = cap.cfoStrengthDb >= p.toneThresholdDb;
    if noisy
        cap.energyAuto = cap.energyLegacy;
    else
        cap.energyAuto = cap.powerDbFs >= info.floorDb + p.cleanEnergyRiseDb;
    end

    % Power rise above the floor, scaled to one packet length (ESTIMATE)
    rise = lin(cap.powerDbFs) - floorLin;
    risePower = nan(height(cap), 1);
    ok = rise > 0;
    risePower(ok) = 10 * log10(rise(ok) .* cap.samples(ok) / p.packetSamples);
    cap.risePowerDbFs_est = risePower;

    packet = isPacket(cap);
    cap.packetPowerDbFs_est = nan(height(cap), 1);
    cap.packetPowerDbFs_est(packet) = risePower(packet);

    cap.EbN0_dB_est = nan(height(cap), 1);
    if noisy
        cap.EbN0_dB_est(packet) = cap.packetPowerDbFs_est(packet) - noiseDb + p.ebn0OffsetDb;
    end

    % Energy relative to a typical complete copy at this receiver (1 = one copy)
    full = cap.packetPowerDbFs_est(packet);
    full = full(~isnan(full));
    info.fullCopyPowerDb = medianOrNaN(full);
    cap.copyFraction = zeros(height(cap), 1);
    if isnan(info.fullCopyPowerDb)
        cap.copyFraction(:) = NaN;
    else
        have = ~isnan(risePower);
        cap.copyFraction(have) = 10 .^ ((risePower(have) - info.fullCopyPowerDb) / 10);
    end

    cap.captureClass = captureClass(cap, cap.energyAuto);
    cap.captureClassLegacy = captureClass(cap, cap.energyLegacy);
end

function cls = captureClass(cap, energy)
    cls = "other:" + cap.stage;
    cls(cap.stage == "checksum_reject") = "checksum_failure";
    cls(ismember(cap.stage, ["preamble_reject", "header_reject"])) = "sync_header_failure";
    cls(cap.stage == "truncated") = "truncated_fragment";
    cls(cap.stage == "no_sync" & energy) = "energy_fragment_no_sync";
    cls(cap.stage == "no_sync" & ~energy) = "empty_capture";
    cls(cap.stale ~= 0) = "stale_valid_packet";
    cls(cap.accepted ~= 0) = "accepted";
end

function tf = isPacket(cap)
% A complete packet reached the checksum: accepted or checksum-rejected.
    tf = cap.stage == "accepted" | cap.stage == "checksum_reject";
end

function T = captureOutput(cap, run, receiver, direction, noiseDb)
    n = height(cap);
    T = table(repmat(run.runId, n, 1), repmat(run.condition, n, 1), ...
        repmat(run.sessionDate, n, 1), repmat(string(receiver), n, 1), ...
        repmat(string(direction), n, 1), repmat(noiseDb, n, 1), ...
        cap.captureIndex, cap.listenIndex, cap.indexInListen, cap.capturedAt, ...
        cap.samples, cap.overflow, cap.powerDbFs, cap.cfoEstimateHz, cap.cfoStrengthDb, ...
        cap.cfoAppliedHz, cap.stage, cap.bestScore, cap.checksumEvaluated, ...
        cap.checksumPassed, cap.accepted, cap.stale, cap.decodedRound, ...
        cap.energyAuto, cap.energyLegacy, cap.captureClass, cap.captureClassLegacy, ...
        cap.risePowerDbFs_est, cap.packetPowerDbFs_est, cap.EbN0_dB_est, cap.copyFraction, ...
        'VariableNames', {'runId', 'condition', 'sessionDate', 'receiver', 'linkDirection', ...
        'addedNoiseAtReceiver_dBFS_cfg', 'captureIndex', 'listenIndex', 'indexInListen', ...
        'capturedAt', 'samples', 'overflow', 'powerDbFs_measured', 'cfoEstimateHz', ...
        'cfoStrengthDb', 'cfoAppliedHz', 'stage', 'bestScore', 'checksumEvaluated', ...
        'checksumPassed', 'accepted', 'stale', 'decodedRound', 'peerEnergyAuto', ...
        'peerEnergyLegacy', 'captureClass', 'captureClassLegacy', 'risePowerDbFs_est', ...
        'packetPowerDbFs_est', 'EbN0_dB_est', 'copyFraction_est'});
end

function T = captureClassCounts(captures)
    classes = ["accepted", "stale_valid_packet", "checksum_failure", ...
        "sync_header_failure", "truncated_fragment", "energy_fragment_no_sync", ...
        "empty_capture"];
    keys = unique(captures(:, {'runId', 'receiver', 'linkDirection'}), 'stable');
    T = keys;
    T.captures = zeros(height(T), 1);
    for c = classes
        T.(c) = zeros(height(T), 1);
    end
    T.other = zeros(height(T), 1);
    for k = 1:height(T)
        rows = captures.runId == T.runId(k) & captures.receiver == T.receiver(k);
        T.captures(k) = sum(rows);
        for c = classes
            T.(c)(k) = sum(rows & captures.captureClass == c);
        end
        T.other(k) = sum(rows & startsWith(captures.captureClass, "other:"));
    end
end

%% ======================================================================
% Attempts (node A listen phases)
% ======================================================================

function T = classifyAttempts(run, evA, evB, capA, infoA, p)

    listenRows = find(evA.phase == "listen");
    txRowsA = find(evA.phase == "transmit");
    nAtt = numel(listenRows);

    % Pair A's transmissions with B's receptions by their round sequence.
    recvRowsB = find(evB.phase == "listen" & startsWith(evB.result, "received"));
    recvRoundB = nan(numel(recvRowsB), 1);
    for j = 1:numel(recvRowsB)
        tok = regexp(evB.result(recvRowsB(j)), "received\s+A\((\d+)\)", 'tokens', 'once');
        if ~isempty(tok)
            recvRoundB(j) = str2double(tok{1});
        end
    end
    txRoundA = evA.round(txRowsA);
    nB = numel(recvRoundB);
    paired = nB <= numel(txRoundA) && isequal(recvRoundB(:), txRoundA(1:nB));

    out = cell(nAtt, 1);
    for k = 1:nAtt
        li = listenRows(k);
        ti = txRowsA(find(txRowsA < li, 1, 'last'));
        txIndex = find(txRowsA == ti);
        rows = capA(capA.listenIndex == k, :);
        resultText = evA.result(li);

        r = struct();
        r.runId = run.runId;
        r.condition = run.condition;
        r.attempt = k;
        r.sentKind = evA.kind(ti);
        r.sentRound = evA.round(ti);
        r.listenResult = resultText;
        r.captures = height(rows);
        r.listenSeconds = evA.seconds(li);

        % B side of this attempt
        r.bPairingVerified = paired;
        r.bReceivedThisPacket = NaN;
        r.bReplyKind = "";
        r.bReplyCopies = NaN;
        if paired
            r.bReceivedThisPacket = double(txIndex <= nB);
            if txIndex <= nB
                after = find(evB.phase == "transmit" & (1:height(evB)).' > recvRowsB(txIndex), 1);
                if ~isempty(after)
                    r.bReplyKind = evB.kind(after);
                    r.bReplyCopies = evB.copies(after);
                end
            end
        end

        [r.cause, r.causeDescription, r.capturesWithReplyEnergy, r.completeCopiesHeard, ...
            r.checksumRejects, r.energyInCopies_est] = attemptCause(rows, rows.energyAuto, ...
            resultText, infoA, p, r);
        [r.causeLegacy, ~, r.capturesWithReplyEnergyLegacy, r.completeCopiesHeardLegacy, ...
            ~, r.energyInCopiesLegacy_est] = attemptCause(rows, rows.energyLegacy, ...
            resultText, infoA, p, r);
        out{k} = r;
    end

    if nAtt == 0
        T = table();
    else
        T = struct2table(vertcat(out{:}));
    end
end

function [cause, text, nEnergy, nFull, nChecksum, fracText] = attemptCause(rows, energy, ...
        resultText, info, p, r)

    full = energy & isPacket(rows);
    nEnergy = sum(energy);
    nFull = sum(full);
    nChecksum = sum(full & rows.stage == "checksum_reject");
    frac = rows.copyFraction(energy);
    if isempty(frac)
        fracText = "";
    else
        fracText = strjoin(compose("%.2f", frac(:).'), " ");
    end

    if startsWith(resultText, "received")
        cause = "success";
        text = "reply decoded";
    elseif any(rows.stage == "checksum_reject")
        cause = "noise_checksum";
        text = "complete reply copy(ies) heard, all failed the checksum";
    elseif any(ismember(rows.stage, ["preamble_reject", "header_reject"]))
        cause = "sync_header";
        text = "packet start found but preamble/header rejected";
    elseif nEnergy > 0 && nFull == 0 && ~isnan(info.fullCopyPowerDb) && ...
            all(frac < p.fragmentCopyFraction)
        cause = "switching_fragment";
        text = "ESTIMATE: only fragment(s) of a reply copy (< " + p.fragmentCopyFraction + ...
            " copy) reached A; consistent with TX-to-RX switch-over loss";
    elseif nEnergy > 0 && isnan(info.fullCopyPowerDb)
        cause = "ambiguous_no_reference";
        text = "reply energy, but no complete copy in this run to compare with";
    elseif nEnergy > 0
        cause = "ambiguous_energy";
        text = "reply energy >= " + p.fragmentCopyFraction + " copy but no packet decoded";
    elseif r.bPairingVerified && r.bReceivedThisPacket == 0
        cause = "AtoB_loss";
        text = "B never received this A packet, so no reply was sent";
    else
        cause = "no_reply_energy";
        if r.bPairingVerified && r.bReceivedThisPacket == 1
            text = "B sent " + r.bReplyKind + " (" + r.bReplyCopies + " copies) but A " + ...
                "detected no reply energy (whole burst missed: switch-over timing or " + ...
                "weak link; not distinguishable from the logs)";
        else
            text = "no reply energy at A";
        end
    end
end

%% ======================================================================
% Helpers
% ======================================================================

function runs = readManifest(file)
    o = detectImportOptions(file, 'Delimiter', ',', 'TextType', 'string');
    o = setvartype(o, o.VariableNames, 'string');
    raw = readtable(file, o);

    required = ["runId", "condition", "sessionDate", "expectedNoiseA_dBFS", ...
        "expectedNoiseB_dBFS", "dirA", "prefixA", "dirB", "prefixB", "isReference", ...
        "protocolVersion", "linkSetup", "include", "notes"];
    missingCols = setdiff(required, string(raw.Properties.VariableNames));
    if ~isempty(missingCols)
        error("Run list is missing column(s): %s", strjoin(missingCols, ", "));
    end

    runs = raw(:, required);
    runs.notes(ismissing(runs.notes)) = "";
    runs.expectedNoiseA_dBFS = str2double(runs.expectedNoiseA_dBFS);
    runs.expectedNoiseB_dBFS = str2double(runs.expectedNoiseB_dBFS);
    runs.isReference = lower(strtrim(runs.isReference)) == "true";
    runs.include = lower(strtrim(runs.include)) == "true";

    if numel(unique(runs.runId)) ~= height(runs)
        error("runId values in the run list must be unique.");
    end
end

function T = readLog(file, stringVars)
    o = detectImportOptions(file, 'Delimiter', ',', 'TextType', 'string');
    present = intersect(stringVars, string(o.VariableNames), 'stable');
    o = setvartype(o, present, 'string');
    T = readtable(file, o);
    for v = present
        T.(v)(ismissing(T.(v))) = "";
    end
end

function n = loadNode(file)
    s = load(file, 'nodeResult');
    n = s.nodeResult;
    n.role = string(n.role);
    n.dataSource = string(n.dataSource);
    n.status = string(n.status);
    h = n.history;
    h.round = col(h.round);
    n.history = h;
end

function row = configRow(runId, role, n)
    c = n.cfg;
    row = struct('runId', runId, 'node', role, ...
        'addedNoiseDbFs', cfgValue(c, 'addedNoiseDbFs', NaN), ...
        'impairmentSeed', cfgValue(c, 'impairmentSeed', NaN), ...
        'centerFrequency_Hz', cfgValue(c, 'centerFrequency', NaN), ...
        'basebandSampleRate_Hz', cfgValue(c, 'basebandSampleRate', NaN), ...
        'samplesPerSymbol', cfgValue(c, 'samplesPerSymbol', NaN), ...
        'txGain_dB', cfgValue(c, 'txGain', NaN), ...
        'rxGain_dB', cfgValue(c, 'rxGain', NaN), ...
        'receiveAntennaPort', string(cfgValue(c, 'receiveAntennaPort', "")), ...
        'cfoCorrection', string(cfgValue(c, 'cfoCorrection', "")), ...
        'rounds', cfgValue(c, 'rounds', NaN), ...
        'H', cfgValue(c, 'H', NaN), ...
        'dataCopies', cfgValue(c, 'dataCopies', NaN), ...
        'replyCopies', cfgValue(c, 'replyCopies', NaN), ...
        'finCopies', cfgValue(c, 'finCopies', NaN), ...
        'copyDelay_s', cfgValue(c, 'copyDelay', NaN), ...
        'radioSwitchDelay_s', cfgValue(c, 'radioSwitchDelay', NaN), ...
        'replyTimeout_s', cfgValue(c, 'replyTimeout', NaN), ...
        'maxAttempts', cfgValue(c, 'maxAttempts', NaN), ...
        'responderIdleTimeout_s', cfgValue(c, 'responderIdleTimeout', NaN), ...
        'symmetricQuantization', cfgValue(c, 'symmetricQuantization', NaN), ...
        'resultsDir', string(cfgValue(c, 'rfResultsDir', "")));
end

function v = cfgValue(c, name, default)
    if isstruct(c) && isfield(c, name)
        v = c.(name);
    else
        v = default;
    end
end

function tf = sameNumber(x, y)
    tf = (isnan(x) && isnan(y)) || x == y;
end

function S = addPowerStats(S, name, cap)
    v = cap.packetPowerDbFs_est(isPacket(cap));
    v = v(~isnan(v));
    S.(name + "_packets_n") = numel(v);
    S.(name + "_packetPower_median_dBFS_est") = medianOrNaN(v);
    S.(name + "_packetPower_min_dBFS_est") = minOrNaN(v);
    S.(name + "_packetPower_max_dBFS_est") = maxOrNaN(v);
end

function d = protocolDuration(ev)
% From the start of the first logged phase to the end of the last one
% (each event row is written when its phase ends).
    if isempty(ev)
        d = NaN;
        return;
    end
    t = timeOfDay(ev.time);
    d = t(end) - (t(1) - ev.seconds(1));
    if d < 0
        d = d + 86400;
    end
end

function s = timeOfDay(text)
    parts = split(string(text), ":");
    if isvector(parts) && isscalar(text)
        parts = parts(:).';
    end
    s = str2double(parts(:, 1)) * 3600 + str2double(parts(:, 2)) * 60 + ...
        str2double(parts(:, 3));
end

function hashes = sha256Files(files)
    hashes = strings(numel(files), 1);
    for k = 1:numel(files)
        md = java.security.MessageDigest.getInstance('SHA-256');
        fid = fopen(files(k), 'r');
        if fid < 0
            error("Cannot read %s", files(k));
        end
        closer = onCleanup(@() fclose(fid));
        bytes = fread(fid, Inf, '*uint8');
        clear closer
        if ~isempty(bytes)
            md.update(bytes);
        end
        digest = typecast(md.digest(), 'uint8');
        hashes(k) = lower(string(reshape(dec2hex(digest, 2).', 1, [])));
    end
end

function p = absolutePath(p, base)
    p = string(p);
    if ~(startsWith(p, "/") || startsWith(p, "\") || ~isempty(regexp(p, '^[A-Za-z]:', 'once')))
        p = fullfile(base, p);
    end
    p = string(char(java.io.File(char(p)).getCanonicalPath()));
end

function v = col(v)
    v = v(:);
end

function v = medianOrNaN(x)
    if isempty(x), v = NaN; else, v = median(x); end
end

function v = minOrNaN(x)
    if isempty(x), v = NaN; else, v = min(x); end
end

function v = maxOrNaN(x)
    if isempty(x), v = NaN; else, v = max(x); end
end
