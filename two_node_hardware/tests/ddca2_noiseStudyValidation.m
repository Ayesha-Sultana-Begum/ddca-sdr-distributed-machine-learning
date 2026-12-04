function v = ddca2_noiseStudyValidation(studyDir)
% ddca2_noiseStudyValidation  SOFTWARE ONLY. PASS/FAIL checks of one
% ddca2_noiseStudyOffline + ddca2_noiseStudyReport output folder against the
% verified 2026-10-26 analysis (N02_analysis_20261026, N03_analysis_20261026).
%
%   addpath("tests"); v = ddca2_noiseStudyValidation(studyDir)
%
% Writes <studyDir>/validation/VALIDATION_REPORT.md and validation_results.csv
% (refuses if that folder already exists). Reads everything else.

    arguments
        studyDir (1, 1) string
    end

    integrationDir = string(fileparts(fileparts(mfilename('fullpath'))));
    noiseDir = fullfile(integrationDir, "results", "noise_experiments");
    n02 = fullfile(noiseDir, "N02_analysis_20261026");
    n03 = fullfile(noiseDir, "N03_analysis_20261026");

    outDir = fullfile(studyDir, "validation");
    if isfolder(outDir)
        error("%s already exists. Nothing was written.", outDir);
    end

    loaded = load(fullfile(studyDir, "study.mat"), 'study');
    study = loaded.study;
    S = study.summary;
    R = study.rounds;
    C = study.captures;
    T = study.attempts;

    names = strings(0, 1);
    group = strings(0, 1);
    passed = false(0, 1);
    details = strings(0, 1);

    function record(g, name, ok, detail)
        group(end + 1, 1) = g;
        names(end + 1, 1) = name;
        passed(end + 1, 1) = logical(ok);
        detail = string(detail);
        detail(ismissing(detail)) = "<missing>";
        detail = strjoin(detail(:).', " ");
        details(end + 1, 1) = detail;
        fprintf("%-4s %-60s %s  %s\n", g, name, passFail(ok), detail);
    end

    fprintf("Noise-study validation (software only)  %s\n", string(datetime('now')));
    fprintf("Study: %s\n\n", studyDir);

    %% 1. Safety

    forbidden = ["comm." + "SDRu", "usrp" + "SendVector", "usrp" + "ReceiveVector", ...
        "ddca2_" + "radioSend", "ddca2_" + "radioListen", "ddca2_" + "runNode", ...
        "ddca2_" + "runNoiseNode", "find" + "sdru", "sdru" + "load", "ddca2_" + "FakeTx"];
    codeFiles = [fullfile(integrationDir, "ddca2_noiseStudyOffline.m"), ...
        fullfile(integrationDir, "ddca2_noiseStudyReport.m"), string(mfilename('fullpath')) + ".m"];
    for f = codeFiles
        txt = string(fileread(f));
        hits = forbidden(arrayfun(@(t) contains(txt, t), forbidden));
        [~, base] = fileparts(f);
        record("S", "no radio/protocol call in " + base, isempty(hits), ...
            "forbidden tokens found: " + listOrNone(hits));
    end

    record("S", "input files unchanged during offline analysis", study.inputsUnchanged, ...
        height(study.inputHashes) + " files, SHA-256 before = after");

    now = sha256Files(study.inputHashes.file);
    record("S", "input files unchanged after report + validation", ...
        all(now == study.inputHashes.sha256_before), "re-hashed " + numel(now) + " files");

    created = datetime(study.createdAt);
    stray = newerFiles(integrationDir, created, [string(studyDir), ...
        fullfile(integrationDir, "checkpoints")]);
    record("S", "nothing written outside the study folder", isempty(stray), ...
        "files modified after the study start outside it: " + listOrNone(stray));

    record("S", "saved cfg noise matches the run list (every run)", all(S.noiseMatchesRunList), ...
        strjoin(S.runId + "=" + string(S.addedNoiseA_dBFS_cfg), " "));

    %% 2. Outcome and convergence vs verified comparison table

    cmp = readStrings(fullfile(n03, "HARDWARE_NOISE_EXPERIMENT_COMPARISON.csv"));
    for k = 1:height(cmp)
        id = cmp.run(k);
        s = S(S.runId == id, :);
        if isempty(s)
            record("C", id + ": present in study", false, "run missing");
            continue;
        end
        ok = s.statusA == cmp.statusA(k) && s.statusB == cmp.statusB(k) && ...
            s.committedA == num(cmp.committedA(k)) && s.committedB == num(cmp.committedB(k)) && ...
            s.tentativeB == num(cmp.tentativeB(k));
        record("C", id + ": status and committed/tentative rounds", ok, sprintf( ...
            "A %s/%d, B %s/%d, tentB %d", s.statusA, s.committedA, s.statusB, s.committedB, s.tentativeB));

        refGap = num(cmp.finalDualityGap(k));
        if isnan(refGap)
            ok = isnan(s.finalDualityGap) && s.roundsWithGap == 0;
            record("C", id + ": no gap invented for a run without committed round", ok, ...
                "finalDualityGap = " + num2str(s.finalDualityGap) + ", rows = " + s.roundsWithGap);
        else
            record("C", id + ": final duality gap", abs(s.finalDualityGap - refGap) < 5e-9, ...
                sprintf("%.10f vs verified %.9f", s.finalDualityGap, refGap));
        end

        refDiff = num(cmp.maxModelDiffAB(k));
        if isnan(refDiff)
            record("C", id + ": max model difference A/B", isnan(s.maxModelDifferenceAB), "n/a both");
        else
            record("C", id + ": max model difference A/B", ...
                abs(s.maxModelDifferenceAB - refDiff) / refDiff < 1e-3, ...
                sprintf("%.5e vs %.4e", s.maxModelDifferenceAB, refDiff));
        end

        ok = s.retransmissionsA == num(cmp.retransmissionsA(k)) && ...
            s.timeoutsA == num(cmp.timeoutsA(k)) && s.duplicateRepliesB == num(cmp.duplicateRepliesB(k));
        record("C", id + ": retransmissions / timeouts / duplicate replies", ok, sprintf( ...
            "%d / %d / %d", s.retransmissionsA, s.timeoutsA, s.duplicateRepliesB));

        refComm = num(cmp.totalCommTimeA_s(k));
        if isnan(refComm)
            record("C", id + ": total comm time A", isnan(s.totalCommTimeA_s), "none committed");
        else
            record("C", id + ": total comm time A", abs(s.totalCommTimeA_s - refComm) < 0.01, ...
                sprintf("%.3f s vs %.3f s (%s)", s.totalCommTimeA_s, refComm, s.commTimeScope));
        end

        record("C", id + ": checksum rejects / accepted at A", ...
            s.checksumFailuresA == num(cmp.A_checksumRejects(k)) && ...
            s.acceptedA == num(cmp.A_acceptedCaptures(k)), ...
            sprintf("%d / %d", s.checksumFailuresA, s.acceptedA));
    end

    %% 3. Per-round convergence vs verified MATLAB recomputation

    ref = [readStrings(fullfile(n02, "tables", "MATLAB_recomputed_per_round.csv")); ...
        selectCols(readStrings(fullfile(n03, "tables", "C03_recomputed_per_round.csv")))];
    worst = 0; worstT = 0; matched = 0; missingRows = 0;
    for k = 1:height(ref)
        row = R(R.runId == ref.run(k) & R.round == num(ref.round(k)), :);
        if isempty(row)
            missingRows = missingRows + 1;
            continue;
        end
        matched = matched + 1;
        worst = max(worst, abs(row.dualityGap - num(ref.dualityGap_recomputed(k))));
        worst = max(worst, abs(row.modelDifferenceAB - num(ref.modelDifferenceAB(k))));
        worstT = max([worstT, abs(row.commTimeA_s - num(ref.commTimeA_s(k))), ...
            abs(row.elapsedA_s - num(ref.elapsedA_s(k)))]);
    end
    record("R", "per-round gap and model difference (16 verified rows)", ...
        matched == height(ref) && missingRows == 0 && worst < 1e-12, ...
        sprintf("%d/%d rows, max abs difference %.2e", matched, height(ref), worst));
    record("R", "per-round comm and elapsed time", worstT < 1e-6, sprintf("max abs difference %.2e s", worstT));
    record("R", "convergence rows only for committed rounds", ...
        height(R) == sum(min(S.committedA, S.committedB)) && ~any(isnan(R.dualityGap)), ...
        sprintf("%d rows = sum of min(committedA, committedB); no NaN gap rows", height(R)));

    ident = S.modelsBitIdenticalToReference;
    expected = ["true", "true", "true", "true", "n/a (no committed round)"];
    record("R", "bit-identity to baseline (baseline, N01, N02, C03 true; N03 n/a)", ...
        isequal(ident(:).', expected), strjoin(S.runId + "=" + ident, ", "));

    %% 4. Receiver logs vs verified receiver summary

    rs = readStrings(fullfile(n03, "tables", "receiver_summary_all_runs.csv"));
    for k = 1:height(rs)
        id = rs.run(k);
        a = C(C.runId == id & C.receiver == "A", :);
        b = C(C.runId == id & C.receiver == "B", :);
        s = S(S.runId == id, :);
        got = [height(a), sum(a.stage == "accepted"), sum(a.stage == "checksum_reject"), ...
            sum(ismember(a.stage, ["header_reject", "preamble_reject"])), sum(a.stage == "truncated"), ...
            sum(a.stage == "no_sync"), sum(a.stage == "no_sync" & a.cfoStrengthDb < 14), ...
            sum(a.stage == "no_sync" & a.cfoStrengthDb >= 15), height(b), sum(b.stage == "accepted"), ...
            sum(b.stage == "checksum_reject"), s.txUpdateEventsA + s.txRetransmitEventsA + s.txFinEventsA];
        want = num([rs.A_captures(k), rs.A_accepted(k), rs.A_checksum_reject(k), ...
            rs.A_header_or_preamble_reject(k), rs.A_truncated(k), rs.A_no_sync_total(k), ...
            rs.A_no_sync_empty_air(k), rs.A_no_sync_with_reply_energy(k), rs.B_captures(k), ...
            rs.B_accepted(k), rs.B_checksum_reject(k), rs.A_transmit_phases(k)]);
        record("P", id + ": capture stage counts (12 values)", isequal(got, want), ...
            "got " + mat2str(got));

        for d = ["A", "B"]
            refMed = num(rs.(d + "_packetPower_median_dBFS_est")(k));
            if d == "A"
                mine = s.BtoA_packetPower_median_dBFS_est;
            else
                mine = s.AtoB_packetPower_median_dBFS_est;
            end
            if isnan(refMed)
                ok = isnan(mine);
            else
                ok = abs(mine - refMed) <= 0.051;
            end
            record("P", id + ": median packet power at " + d + " (estimate)", ok, ...
                sprintf("%.2f vs verified %s dBFS", mine, rs.(d + "_packetPower_median_dBFS_est")(k)));
        end
    end

    pk = readStrings(fullfile(n03, "tables", "receiver_packets_all_runs.csv"));
    mine = C(C.stage == "accepted" | C.stage == "checksum_reject", :);
    worstP = 0; worstE = 0; found = 0;
    for k = 1:height(pk)
        m = mine(mine.runId == pk.run(k) & mine.receiver == pk.receiver(k) & ...
            mine.capturedAt == pk.capturedAt(k), :);
        if height(m) ~= 1
            continue;
        end
        found = found + 1;
        worstP = max(worstP, abs(m.packetPowerDbFs_est - num(pk.packetPowerDbFs_est(k))));
        if strlength(pk.ebn0Db_est(k)) > 0
            worstE = max(worstE, abs(m.EbN0_dB_est - num(pk.ebn0Db_est(k))));
        end
    end
    record("P", "every verified packet row reproduced", found == height(pk) && height(mine) == height(pk), ...
        sprintf("%d/%d matched; study has %d complete-packet captures", found, height(pk), height(mine)));
    record("P", "per-packet power and Eb/N0 estimates", worstP < 0.02 && worstE < 0.02, ...
        sprintf("max |diff| power %.3f dB, Eb/N0 %.3f dB (rounding 0.005 + floor-method change)", worstP, worstE));

    e1 = S.EbN0A_median_dB_est(S.runId == "N01");
    e2 = S.EbN0A_median_dB_est(S.runId == "N02");
    record("P", "estimated Eb/N0 medians N01 9.6 dB, N02 10.8 dB", ...
        abs(e1 - 9.6) < 0.05 && abs(e2 - 10.8) < 0.05, sprintf("%.2f, %.2f dB", e1, e2));
    ub = S.BtoA_packetPowerUpperBound_dBFS_est(S.runId == "N03");
    record("P", "N03 B->A upper bound close to verified ~ -32 dBFS", abs(ub - (-31.8)) < 0.5, ...
        sprintf("%.2f dBFS", ub));

    %% 5. Attempts vs verified per-attempt classification

    at = readStrings(fullfile(n03, "tables", "attempts_classified_all_runs.csv"));
    keyOf = @(c) extractBefore(c + ":", ":");
    legacyKey = containers.Map({'success', 'noise_checksum', 'switching_fragment', 'no_reply_energy'}, ...
        {'success', 'noise', 'timing', 'no reply energy detected at all (CFO tone < 15 dB in every capture)'});
    same = 0; sameCounts = 0;
    for k = 1:height(at)
        m = T(T.runId == at.run(k) & T.attempt == num(at.attempt(k)), :);
        if height(m) ~= 1 || ~isKey(legacyKey, char(m.causeLegacy))
            continue;
        end
        same = same + double(string(legacyKey(char(m.causeLegacy))) == keyOf(at.classification(k)));
        sameCounts = sameCounts + double( ...
            m.capturesWithReplyEnergyLegacy == num(at.capturesWithReplyEnergy(k)) && ...
            m.completeCopiesHeardLegacy == num(at.completeCopiesHeard(k)) && ...
            m.checksumRejects == num(at.checksumRejects(k)) && ...
            m.sentRound == num(at.sentRound(k)) && m.sentKind == at.sentKind(k));
    end
    record("A", "legacy cause of every verified attempt reproduced", ...
        same == height(at) && height(T) == height(at), sprintf("%d/%d attempts", same, height(at)));
    record("A", "energy captures / complete copies / checksum rejects per attempt", ...
        sameCounts == height(at), sprintf("%d/%d attempts", sameCounts, height(at)));

    % Failed attempts noise / switch-over / no reply, NOISE_VS_CONVERGENCE_SUMMARY.md section 1
    verified = containers.Map({'baseline', 'N01', 'N02', 'C03', 'N03'}, ...
        {[0 0 0], [4 2 0], [4 3 0], [0 3 0], [0 0 6]});
    for id = S.runId.'
        s = S(S.runId == id, :);
        got = [s.attemptsLegacy_noise_checksum, s.attemptsLegacy_switching_fragment, ...
            s.attemptsLegacy_no_reply_energy];
        record("A", id + ": failed attempts noise/switch/no-reply (legacy)", ...
            isequal(got, verified(char(id))), mat2str(got));
    end

    ok = all(S.txRetransmitEventsA == S.retransmissionsA) && ...
        all(S.txDuplicateReplyEventsB == S.duplicateRepliesB) && ...
        all(S.txUpdateEventsA + S.txRetransmitEventsA == S.updateTransmissionsA);
    record("A", "saved counters agree with the event logs", ok, ...
        "retransmissions, duplicate replies, update transmissions");
    record("A", "A attempts paired with B receptions by round sequence", ...
        all(S.attemptsBPairingVerified), strjoin(S.runId + "=" + string(S.attemptsBPairingVerified), " "));

    %% 6. Report outputs

    figs = dir(fullfile(studyDir, "figures", "*.png"));
    figf = dir(fullfile(studyDir, "figures", "*.fig"));
    tabs = dir(fullfile(studyDir, "report_tables", "*.csv"));
    record("O", "report: 8 PNG + 8 FIG figures, 6 tables, Markdown report", ...
        numel(figs) == 8 && numel(figf) == 8 && numel(tabs) == 6 && ...
        isfile(fullfile(studyDir, "NOISE_STUDY_REPORT.md")), ...
        sprintf("%d png, %d fig, %d tables", numel(figs), numel(figf), numel(tabs)));

    t3 = readStrings(fullfile(studyDir, "report_tables", "T3_convergence_by_round.csv"));
    record("O", "T3 shows 'not reached' / 'aborted' instead of numbers", ...
        t3.gap_N03(1) == "aborted in this round" && all(t3.gap_N03(2:end) == "not reached") && ...
        t3.gap_N01(2) == "aborted in this round", ...
        "N03: " + strjoin(t3.gap_N03.', " | "));

    t4 = readStrings(fullfile(studyDir, "report_tables", "T4_condition_summary.csv"));
    record("O", "T4 states the number of trials per condition", ...
        all(strlength(t4.trials) > 0) && any(contains(t4.note, "single trial")), ...
        strjoin(t4.condition + "=" + t4.trials, " "));

    %% Information only: where the auto detector differs from the legacy one

    diffRows = T(T.cause ~= T.causeLegacy, :);
    info = strings(0, 1);
    for k = 1:height(diffRows)
        info(end + 1) = diffRows.runId(k) + " attempt " + diffRows.attempt(k) + ": auto = " + ...
            diffRows.cause(k) + ", legacy = " + diffRows.causeLegacy(k) + ". " + ...
            diffRows.causeDescription(k); %#ok<AGROW>
    end

    %% Save

    mkdir(outDir);
    results = table(group, names, passed, details, ...
        'VariableNames', {'group', 'check', 'pass', 'detail'});
    writetable(results, fullfile(outDir, "validation_results.csv"));

    L = strings(0, 1);
    L(end + 1) = "# Noise-study software validation";
    L(end + 1) = "";
    L(end + 1) = "Run " + string(datetime('now')) + " with " + version + ". Software only: no radio object, nothing transmitted.";
    L(end + 1) = "Study folder: `" + studyDir + "`.";
    L(end + 1) = "References: `N02_analysis_20261026/` and `N03_analysis_20261026/` (verified 2026-10-26).";
    L(end + 1) = "";
    L(end + 1) = "**Result: " + sum(passed) + " PASS, " + sum(~passed) + " FAIL** (" + numel(passed) + " checks).";
    L(end + 1) = "";
    L(end + 1) = "Groups: S safety, C outcome vs comparison table, R per-round convergence, P receiver logs and power, A attempts, O report outputs.";
    L(end + 1) = "";
    L(end + 1) = "| # | Group | Check | Result | Detail |";
    L(end + 1) = "|---|---|---|---|---|";
    for k = 1:numel(names)
        L(end + 1) = "| " + k + " | " + group(k) + " | " + names(k) + " | " + passFail(passed(k)) + ...
            " | " + replace(details(k), "|", "/") + " |"; %#ok<AGROW>
    end
    L(end + 1) = "";
    L(end + 1) = "## Information (not pass/fail): detector differences";
    L(end + 1) = "";
    if isempty(info)
        L(end + 1) = "None.";
    else
        for k = 1:numel(info)
            L(end + 1) = "- " + info(k); %#ok<AGROW>
        end
    end
    L(end + 1) = "";
    fid = fopen(fullfile(outDir, "VALIDATION_REPORT.md"), 'w', 'n', 'UTF-8');
    fprintf(fid, "%s\n", L);
    fclose(fid);

    fprintf("\n%d PASS, %d FAIL. Saved %s\n", sum(passed), sum(~passed), outDir);
    for k = 1:numel(info)
        fprintf("INFO: %s\n", info(k));
    end

    v = struct('results', results, 'allPassed', all(passed), 'info', info, 'outDir', outDir);
end

%% Helpers

function t = listOrNone(x)
    if isempty(x)
        t = "none";
    else
        t = strjoin(x(:).', ", ");
    end
end

function s = passFail(ok)
    if ok
        s = "PASS";
    else
        s = "FAIL";
    end
end

function T = readStrings(file)
    o = detectImportOptions(file, 'Delimiter', ',', 'TextType', 'string');
    o = setvartype(o, o.VariableNames, 'string');
    T = readtable(file, o);
    for v = string(T.Properties.VariableNames)
        T.(v)(ismissing(T.(v))) = "";
    end
end

function T = selectCols(T)
    T = T(:, {'run', 'date', 'round', 'dualityGap_recomputed', 'modelDifferenceAB', ...
        'computeTimeA_s', 'commTimeA_s', 'elapsedA_s', 'attemptsA', 'retransmissionsA'});
    T.addedNoiseDbFs_A_RX = repmat("-Inf", height(T), 1);
    T = T(:, [1 2 11 3:10]);
end

function x = num(s)
% Leading number of a text cell ("0.966150208 (after round 1 only)" -> 0.966...).
    s = string(s);
    x = nan(size(s));
    for k = 1:numel(s)
        tok = regexp(s(k), '^\s*(-?[\d.]+(e[-+]?\d+)?)', 'tokens', 'once', 'ignorecase');
        if ~isempty(tok)
            x(k) = str2double(tok{1});
        end
    end
end

function files = newerFiles(root, since, excluded)
    list = dir(fullfile(root, "**", "*"));
    list = list(~[list.isdir]);
    files = strings(0, 1);
    for k = 1:numel(list)
        p = string(fullfile(list(k).folder, list(k).name));
        if any(startsWith(p, excluded))
            continue;
        end
        if datetime(list(k).datenum, 'ConvertFrom', 'datenum') > since
            files(end + 1, 1) = p; %#ok<AGROW>
        end
    end
end

function hashes = sha256Files(files)
    hashes = strings(numel(files), 1);
    for k = 1:numel(files)
        md = java.security.MessageDigest.getInstance('SHA-256');
        fid = fopen(files(k), 'r');
        bytes = fread(fid, Inf, '*uint8');
        fclose(fid);
        if ~isempty(bytes)
            md.update(bytes);
        end
        hashes(k) = lower(string(reshape(dec2hex(typecast(md.digest(), 'uint8'), 2).', 1, [])));
    end
end
