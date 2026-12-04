function report = ddca2_noiseStudyReport(studyDir)
% ddca2_noiseStudyReport  SOFTWARE ONLY. Comparison tables, figures and a
% Markdown report from one ddca2_noiseStudyOffline output folder. Reads
% study.mat only; no radio, no raw logs.
%
%   ddca2_noiseStudyReport("results/noise_experiments/noise_study_20261027_180000")
%
% Writes (refuses if either folder already exists):
%   <studyDir>/report_tables/T1_run_overview.csv
%                            T2a_capture_classes.csv
%                            T2b_attempt_causes.csv
%                            T3_convergence_by_round.csv
%                            T4_condition_summary.csv
%                            T5_limitations.csv
%   <studyDir>/figures/fig1..fig8 (.png and .fig)
%   <studyDir>/NOISE_STUDY_REPORT.md
%
% Every comparison carries the number of trials. Rounds a run never
% committed are shown as "not reached", never as a number.

    arguments
        studyDir (1, 1) string
    end

    matFile = fullfile(studyDir, "study.mat");
    if ~isfile(matFile)
        error("No study.mat in %s. Run ddca2_noiseStudyOffline first.", studyDir);
    end
    loaded = load(matFile, 'study');
    study = loaded.study;

    tableDir = fullfile(studyDir, "report_tables");
    figDir = fullfile(studyDir, "figures");
    if isfolder(tableDir) || isfolder(figDir)
        error("Report folders already exist in %s. Nothing was written.", studyDir);
    end
    mkdir(tableDir);
    mkdir(figDir);

    S = study.summary;
    R = study.rounds;
    C = study.captures;
    T = study.attempts;
    n = height(S);

    style = plotStyle(S);
    note = footnote(S);

    %% Tables

    T1 = runOverview(S);
    T2a = captureClassTable(study.classCounts, S);
    T2b = attemptCauseTable(S);
    T3 = convergenceTable(S, R);
    T4 = conditionSummary(S);
    T5 = limitationsTable(S);

    writetable(T1, fullfile(tableDir, "T1_run_overview.csv"));
    writetable(T2a, fullfile(tableDir, "T2a_capture_classes.csv"));
    writetable(T2b, fullfile(tableDir, "T2b_attempt_causes.csv"));
    writetable(T3, fullfile(tableDir, "T3_convergence_by_round.csv"));
    writetable(T4, fullfile(tableDir, "T4_condition_summary.csv"));
    writetable(T5, fullfile(tableDir, "T5_limitations.csv"));

    %% Figures

    figs = strings(0, 1);
    figs(end + 1) = figGapVsRound(S, R, style, note, figDir);
    figs(end + 1) = figGapVsTime(S, R, style, note, figDir);
    figs(end + 1) = figOutcomeVsEbN0(S, style, note, figDir);
    figs(end + 1) = figNoiseVsPower(S, C, style, note, figDir);
    figs(end + 1) = figAttemptCauses(S, T, note, figDir);
    figs(end + 1) = figPowerTimeline(S, C, style, note, figDir);
    figs(end + 1) = figCommTime(S, R, style, note, figDir);
    figs(end + 1) = figCaptureClasses(S, study.classCounts, note, figDir);

    %% Markdown report

    mdFile = fullfile(studyDir, "NOISE_STUDY_REPORT.md");
    writeMarkdown(mdFile, study, T1, T2b, T3, T4, T5, figs);

    report = struct('tableDir', tableDir, 'figDir', figDir, 'markdown', mdFile, ...
        'figures', figs, 'T1', T1, 'T2a', T2a, 'T2b', T2b, 'T3', T3, 'T4', T4, 'T5', T5);

    fprintf("Report for %d runs written to %s\n", n, studyDir);
end

%% ======================================================================
% Tables
% ======================================================================

function T = runOverview(S)
    n = height(S);
    outcome = strings(n, 1);
    ebn0Status = strings(n, 1);
    gapText = strings(n, 1);
    trial = strings(n, 1);

    for k = 1:n
        trial(k) = S.trialInCondition(k) + " of " + S.trialsInCondition(k);
        if S.completed(k)
            outcome(k) = "completed " + S.committedA(k) + "/" + S.roundsPlanned(k);
        elseif S.aborted(k)
            outcome(k) = "aborted in round " + S.abortedInRound(k) + ...
                " (" + S.committedA(k) + "/" + S.roundsPlanned(k) + " committed)";
        else
            outcome(k) = string(S.statusA(k)) + "/" + string(S.statusB(k));
        end

        if ~isfinite(S.addedNoiseA_dBFS_cfg(k))
            ebn0Status(k) = "n/a (no added noise)";
        elseif S.EbN0A_n(k) > 0
            ebn0Status(k) = "estimated from " + S.EbN0A_n(k) + " complete packet(s)";
        elseif isfinite(S.EbN0A_upperBound_dB_est(k))
            ebn0Status(k) = "no packet detected; upper bound only";
        else
            ebn0Status(k) = "not estimable";
        end

        if isnan(S.finalDualityGap(k))
            gapText(k) = "none (no committed round)";
        else
            gapText(k) = sprintf("%.9f", S.finalDualityGap(k)) + " after round " + S.lastCommonRound(k);
        end
    end

    T = table(S.runId, S.condition, trial, S.sessionDate, S.firstEventTimeA, ...
        S.addedNoiseA_dBFS_cfg, S.addedNoiseB_dBFS_cfg, ...
        S.BtoA_packetPower_median_dBFS_est, S.BtoA_packetPower_min_dBFS_est, ...
        S.BtoA_packetPower_max_dBFS_est, S.BtoA_packets_n, S.BtoA_packetPowerUpperBound_dBFS_est, ...
        S.AtoB_packetPower_median_dBFS_est, S.AtoB_packets_n, ...
        S.EbN0A_median_dB_est, S.EbN0A_min_dB_est, S.EbN0A_max_dB_est, ...
        S.EbN0A_upperBound_dB_est, ebn0Status, outcome, S.committedA, S.committedB, ...
        S.tentativeB, gapText, S.modelsBitIdenticalToReference, S.maxModelDifferenceAB, ...
        S.totalCommTimeA_s, S.commTimeScope, S.protocolDurationA_s, S.timeToAbortA_s, ...
        S.updateTransmissionsA, S.retransmissionsA, S.timeoutsA, S.duplicateRepliesB, ...
        S.timeoutsB, ...
        'VariableNames', {'runId', 'condition', 'trial', 'sessionDate', 'startTimeA_clockA', ...
        'addedNoiseA_dBFS_configured', 'addedNoiseB_dBFS_configured', ...
        'BtoA_packetPower_median_dBFS_ESTIMATE', 'BtoA_packetPower_min_dBFS_ESTIMATE', ...
        'BtoA_packetPower_max_dBFS_ESTIMATE', 'BtoA_completePackets', ...
        'BtoA_packetPower_upperBound_dBFS_ESTIMATE', ...
        'AtoB_packetPower_median_dBFS_ESTIMATE', 'AtoB_completePackets', ...
        'EbN0_atA_median_dB_ESTIMATE', 'EbN0_atA_min_dB_ESTIMATE', 'EbN0_atA_max_dB_ESTIMATE', ...
        'EbN0_atA_upperBound_dB_ESTIMATE', 'EbN0_status', 'outcome', 'committedA', 'committedB', ...
        'tentativeB', 'finalDualityGap', 'modelsBitIdenticalToBaseline', 'maxModelDifferenceAB', ...
        'totalCommTimeA_s', 'commTimeScope', 'protocolDurationA_s', 'timeToAbortA_s', ...
        'updateTransmissionsA', 'retransmissionsA', 'timeoutsA', 'duplicateRepliesB', 'timeoutsB'});
end

function T = captureClassTable(counts, S)
    T = counts;
    T.trialsInCondition = zeros(height(T), 1);
    T.addedNoiseAtReceiver_dBFS = zeros(height(T), 1);
    for k = 1:height(T)
        s = S(S.runId == T.runId(k), :);
        T.trialsInCondition(k) = s.trialsInCondition;
        if T.receiver(k) == "A"
            T.addedNoiseAtReceiver_dBFS(k) = s.addedNoiseA_dBFS_cfg;
        else
            T.addedNoiseAtReceiver_dBFS(k) = s.addedNoiseB_dBFS_cfg;
        end
    end
    T.failuresOnly = T.checksum_failure + T.sync_header_failure;
    T.note = repmat("empty_capture = no peer energy (not a failure); captures overlap by 0.4 s, " + ...
        "so one packet copy can appear in two captures", height(T), 1);
end

function T = attemptCauseTable(S)
    causes = ["success", "noise_checksum", "sync_header", "switching_fragment", ...
        "no_reply_energy", "AtoB_loss", "ambiguous_energy", "ambiguous_no_reference"];
    T = table(S.runId, S.condition, S.trialsInCondition, S.attemptsA, ...
        'VariableNames', {'runId', 'condition', 'trialsInCondition', 'attemptsA'});
    for c = causes
        T.(c) = S.("attempts_" + c);
    end
    for c = causes
        T.("legacy_" + c) = S.("attemptsLegacy_" + c);
    end
    T.failedAttempts = T.attemptsA - T.success;
    T.legacyDiffers = false(height(T), 1);
    for c = causes
        T.legacyDiffers = T.legacyDiffers | T.(c) ~= T.("legacy_" + c);
    end
    T.retransmissionsA = S.retransmissionsA;
    T.timeoutsA = S.timeoutsA;
    T.duplicateRepliesB = S.duplicateRepliesB;
    T.BpairingVerified = S.attemptsBPairingVerified;
end

function T = convergenceTable(S, R)
    maxRound = max(S.roundsPlanned);
    T = table((1:maxRound).', 'VariableNames', {'round'});
    for k = 1:height(S)
        id = S.runId(k);
        gapCol = repmat("not reached", maxRound, 1);
        timeCol = repmat("not reached", maxRound, 1);
        rows = R(R.runId == id, :);
        for j = 1:height(rows)
            gapCol(rows.round(j)) = sprintf("%.9f", rows.dualityGap(j));
            timeCol(rows.round(j)) = sprintf("%.3f", rows.elapsedA_s(j));
        end
        if S.aborted(k) && ~isnan(S.abortedInRound(k)) && S.abortedInRound(k) <= maxRound
            gapCol(S.abortedInRound(k)) = "aborted in this round";
            timeCol(S.abortedInRound(k)) = "aborted in this round";
        end
        T.("gap_" + id) = gapCol;
        T.("elapsedA_s_" + id) = timeCol;
    end
end

function T = conditionSummary(S)
    conds = unique(S.condition, 'stable');
    rows = cell(numel(conds), 1);
    for k = 1:numel(conds)
        s = S(S.condition == conds(k), :);
        nt = height(s);
        done = sum(s.completed);
        [lo, hi] = wilson(done, nt);
        comm = s.totalCommTimeA_s(s.completed);

        r = struct();
        r.condition = conds(k);
        r.addedNoiseA_dBFS_configured = s.addedNoiseA_dBFS_cfg(1);
        r.trials = nt;
        r.runIds = strjoin(s.runId.', " ");
        r.sessions = strjoin(unique(s.sessionDate).', " ");
        r.completed = done;
        r.completionRate = done / nt;
        r.completionRate_Wilson95_low = lo;
        r.completionRate_Wilson95_high = hi;
        r.commTimeCompleted_median_s = medianOrNaN(comm);
        r.commTimeCompleted_min_s = minOrNaN(comm);
        r.commTimeCompleted_max_s = maxOrNaN(comm);
        r.retransmissionsA_median = median(s.retransmissionsA);
        r.BtoA_packetPower_median_dBFS_ESTIMATE = medianOrNaN(rmnan(s.BtoA_packetPower_median_dBFS_est));
        r.BtoA_packetPower_range_dB = rangeOrNaN(rmnan(s.BtoA_packetPower_median_dBFS_est));
        r.EbN0_atA_median_dB_ESTIMATE = medianOrNaN(rmnan(s.EbN0A_median_dB_est));
        if nt < 2
            r.note = "single trial: no variability estimate, no trend claim";
        else
            r.note = nt + " trials; check session and link power before pooling";
        end
        rows{k} = r;
    end
    T = struct2table(vertcat(rows{:}));
end

function T = limitationsTable(S)
    nNoise = sum(isfinite(S.addedNoiseA_dBFS_cfg));
    nClean = sum(~isfinite(S.addedNoiseA_dBFS_cfg));
    items = [
        "trials", sprintf("%d noisy run(s) at %d distinct level(s), %d clean run(s); one trial per noise level", ...
            nNoise, numel(unique(S.addedNoiseA_dBFS_cfg(isfinite(S.addedNoiseA_dBFS_cfg)))), nClean)
        "noise is a setting", "added noise is software AWGN in dBFS on node A's received I/Q only; it is not Eb/N0 and does not impair the A->B direction"
        "link drift", sprintf("estimated B->A packet power ranged %.1f to %.1f dBFS across runs with the same TX/RX gains, so the dBFS setting alone does not control signal-to-noise", ...
            min(S.BtoA_packetPower_median_dBFS_est, [], 'omitnan'), max(S.BtoA_packetPower_median_dBFS_est, [], 'omitnan'))
        "not only noise", "failed attempts include TX-to-RX switch-over losses (fragments) and whole replies missed even with no added noise (clean runs); noise is not the only cause"
        "estimates", "packet power assumes the whole packet is inside one capture; Eb/N0 assumes added noise dominates the real receiver noise; both are estimates, not measurements"
        "detector", "two peer-energy detectors are reported (legacy CFO-tone and auto power-rise for clean receivers); they can classify a clean-run attempt differently"
        "unlogged", "captures in which the radio returned no samples are not logged and cannot be counted"
        "clocks", "the two PCs' clocks were not synchronised; cross-node timing uses order and intervals only"
        "aborted runs", "aborted runs contribute convergence values only for committed rounds; nothing is interpolated"
        "code version", "Windows code that produced node A's 10-26 logs was not archived with those runs"
        ];
    T = table(items(:, 1), items(:, 2), 'VariableNames', {'topic', 'limitation'});
end

%% ======================================================================
% Figures
% ======================================================================

function style = plotStyle(S)
    % Reference categorical palette, fixed slot order (dataviz palette.md),
    % plus a distinct marker per run so colour is never the only cue.
    palette = [ ...
        0.165 0.471 0.839;   % 1 blue    #2a78d6
        0.922 0.408 0.204;   % 2 orange  #eb6834
        0.106 0.686 0.478;   % 3 aqua    #1baf7a
        0.929 0.631 0.000;   % 4 yellow  #eda100
        0.910 0.482 0.643;   % 5 magenta #e87ba4
        0.000 0.514 0.000;   % 6 green   #008300
        0.384 0.314 0.839;   % 7 violet  #6250d6
        0.890 0.286 0.282];  % 8 red     #e34948
    markers = {'o', 's', '^', 'd', 'v', 'p', 'h', '>'};
    n = height(S);
    style.color = palette(mod((1:n) - 1, 8) + 1, :);
    style.marker = markers(mod((1:n) - 1, 8) + 1);
    style.palette = palette;
    style.ink = [0.043 0.043 0.043];
    style.muted = [0.322 0.318 0.306];
    style.label = S.runId + " (" + noiseLabel(S.addedNoiseA_dBFS_cfg) + ")";
end

function txt = noiseLabel(x)
    txt = strings(size(x));
    for k = 1:numel(x)
        if isfinite(x(k))
            txt(k) = sprintf("%g dBFS", x(k));
        else
            txt(k) = "clean";
        end
    end
end

function note = footnote(S)
    nNoise = sum(isfinite(S.addedNoiseA_dBFS_cfg));
    nClean = sum(~isfinite(S.addedNoiseA_dBFS_cfg));
    note = [ ...
        sprintf("Real USRP N210 hardware, 915 MHz. %d noisy run(s), 1 trial per noise level; %d clean run(s) on different days.", nNoise, nClean), ...
        "Added noise = software AWGN on node A's received I/Q (dBFS setting, not Eb/N0). Packet power and Eb/N0 are estimates. Link power drifted between runs."];
end

function [fig, ax] = newFigure(titleText, note)
    fig = newLightFigure([100 100 1100 600]);
    ax = axes(fig);
    hold(ax, 'on');
    grid(ax, 'on');
    ax.GridAlpha = 0.12;
    ax.Box = 'off';
    ax.FontSize = 11;
    title(ax, titleText, 'FontWeight', 'bold', 'FontSize', 13);
    subtitle(ax, note, 'FontSize', 9, 'Color', [0.32 0.32 0.31]);
end

function fig = newLightFigure(position)
% Light theme, white background: batch MATLAB R2025a+ may default to dark.
    fig = figure('Visible', 'off', 'Color', 'w', 'Position', position);
    try
        theme(fig, "light");
    catch
        % older MATLAB: figures are light already
    end
end

function name = saveFigure(fig, figDir, name)
    exportgraphics(fig, fullfile(figDir, name + ".png"), 'Resolution', 200);
    savefig(fig, fullfile(figDir, name + ".fig"));
    close(fig);
end

function name = figGapVsRound(S, R, style, note, figDir)
    [fig, ax] = newFigure("Duality gap vs. communication round (committed rounds only)", note);
    h = gobjects(0);
    labels = strings(0);
    for k = 1:height(S)
        r = R(R.runId == S.runId(k), :);
        if isempty(r)
            h(end + 1) = plot(ax, NaN, NaN, 'LineStyle', 'none', 'Marker', style.marker{k}, ...
                'Color', style.color(k, :), 'MarkerSize', 9); %#ok<AGROW>
            labels(end + 1) = style.label(k) + ": no committed round"; %#ok<AGROW>
            continue;
        end
        h(end + 1) = plot(ax, r.round, r.dualityGap, '-', 'Marker', style.marker{k}, ...
            'Color', style.color(k, :), 'MarkerFaceColor', style.color(k, :), ...
            'LineWidth', 2, 'MarkerSize', 8); %#ok<AGROW>
        lab = style.label(k);
        if S.aborted(k)
            plot(ax, r.round(end), r.dualityGap(end), 'x', 'Color', style.ink, ...
                'MarkerSize', 16, 'LineWidth', 2, 'HandleVisibility', 'off');
            lab = lab + ": aborted after round " + r.round(end);
        end
        labels(end + 1) = lab; %#ok<AGROW>
    end
    xlabel(ax, 'Committed communication round');
    ylabel(ax, 'Duality gap P(w) - D(\alpha)');
    xlim(ax, [0.5, max(S.roundsPlanned) + 0.5]);
    xticks(ax, 1:max(S.roundsPlanned));
    legend(ax, h, labels, 'Location', 'northeast', 'Interpreter', 'none');
    text(ax, 0.02, 0.05, "Committed models are bit-identical to the baseline, so completed runs overlap. " + ...
        "x = last committed round of an aborted run.", 'Units', 'normalized', ...
        'FontSize', 9, 'Color', style.muted);
    name = saveFigure(fig, figDir, "fig1_gap_vs_round");
end

function name = figGapVsTime(S, R, style, note, figDir)
    [fig, ax] = newFigure("Duality gap vs. elapsed time at node A (compute + communication)", note);
    h = gobjects(0);
    labels = strings(0);
    for k = 1:height(S)
        r = R(R.runId == S.runId(k), :);
        if isempty(r)
            h(end + 1) = plot(ax, NaN, NaN, 'LineStyle', 'none', 'Marker', style.marker{k}, ...
                'Color', style.color(k, :), 'MarkerSize', 9); %#ok<AGROW>
            labels(end + 1) = style.label(k) + ": no committed round (aborted after " + ...
                sprintf("%.0f", S.timeToAbortA_s(k)) + " s)"; %#ok<AGROW>
            continue;
        end
        h(end + 1) = plot(ax, r.elapsedA_s, r.dualityGap, '-', 'Marker', style.marker{k}, ...
            'Color', style.color(k, :), 'MarkerFaceColor', style.color(k, :), ...
            'LineWidth', 2, 'MarkerSize', 8); %#ok<AGROW>
        lab = style.label(k);
        if S.aborted(k)
            plot(ax, r.elapsedA_s(end), r.dualityGap(end), 'x', 'Color', style.ink, ...
                'MarkerSize', 16, 'LineWidth', 2, 'HandleVisibility', 'off');
            lab = lab + ": aborted (protocol stopped after " + ...
                sprintf("%.0f", S.timeToAbortA_s(k)) + " s)";
        else
            lab = lab + sprintf(": %.0f s", r.elapsedA_s(end));
        end
        labels(end + 1) = lab; %#ok<AGROW>
    end
    xlabel(ax, 'Elapsed time at node A (s)');
    ylabel(ax, 'Duality gap P(w) - D(\alpha)');
    xlim(ax, [0, inf]);
    legend(ax, h, labels, 'Location', 'northeast', 'Interpreter', 'none');
    name = saveFigure(fig, figDir, "fig2_gap_vs_elapsed_time");
end

function name = figOutcomeVsEbN0(S, style, note, figDir)
    [fig, ax] = newFigure("Committed rounds vs. estimated Eb/N0 at node A (noisy runs only)", note);
    h = gobjects(0);
    labels = strings(0);
    for k = find(isfinite(S.addedNoiseA_dBFS_cfg)).'
        y = S.committedA(k);
        if S.EbN0A_n(k) > 0
            x = S.EbN0A_median_dB_est(k);
            h(end + 1) = errorbar(ax, x, y, 0, 0, x - S.EbN0A_min_dB_est(k), ...
                S.EbN0A_max_dB_est(k) - x, 'LineStyle', 'none', 'Marker', style.marker{k}, ...
                'Color', style.color(k, :), 'MarkerFaceColor', style.color(k, :), ...
                'MarkerSize', 10, 'LineWidth', 1.5, 'CapSize', 8); %#ok<AGROW>
            labels(end + 1) = style.label(k) + sprintf(": median %.1f dB (n=%d packets)", ...
                x, S.EbN0A_n(k)); %#ok<AGROW>
            text(ax, x, y + 0.25, S.runId(k), 'HorizontalAlignment', 'center', 'Color', style.ink);
        elseif isfinite(S.EbN0A_upperBound_dB_est(k))
            x = S.EbN0A_upperBound_dB_est(k);
            h(end + 1) = plot(ax, x, y, '<', 'Color', style.color(k, :), ...
                'MarkerFaceColor', style.color(k, :), 'MarkerSize', 12); %#ok<AGROW>
            labels(end + 1) = style.label(k) + sprintf(": no packet detected, Eb/N0 <= %.1f dB (upper bound)", x); %#ok<AGROW>
            text(ax, x, y + 0.25, S.runId(k) + " (<=)", 'HorizontalAlignment', 'center', 'Color', style.ink);
        end
    end
    xlabel(ax, 'Estimated Eb/N0 at node A (dB): packet power - added noise + 10 log_{10}(40)');
    ylabel(ax, 'Committed rounds (of planned)');
    ylim(ax, [-0.5, max(S.roundsPlanned) + 1]);
    xlim(ax, 'padded');
    if ~isempty(h)
        legend(ax, h, labels, 'Location', 'northwest', 'Interpreter', 'none');
    end
    text(ax, 0.98, 0.05, "Each point is one run (n = 1). Bars = min-max over complete packets. " + ...
        "Clean runs have no Eb/N0 estimate.", 'Units', 'normalized', ...
        'HorizontalAlignment', 'right', 'FontSize', 9, 'Color', style.muted);
    name = saveFigure(fig, figDir, "fig3_committed_rounds_vs_estimated_ebn0");
end

function name = figNoiseVsPower(S, C, style, note, figDir)
    [fig, ax] = newFigure("Configured added noise vs. estimated received packet power, per run", note);
    x = 1:height(S);
    dirColor = style.palette([1 2], :);
    hNoise = plot(ax, x(isfinite(S.addedNoiseA_dBFS_cfg)), ...
        S.addedNoiseA_dBFS_cfg(isfinite(S.addedNoiseA_dBFS_cfg)), 'LineStyle', 'none', ...
        'Marker', '_', 'MarkerSize', 28, 'LineWidth', 3, 'Color', style.muted);
    h = hNoise;
    labels = "Added noise at node A (configured, dBFS)";
    dirs = ["A", "B"];
    names = ["B->A packet power at node A (estimate)", "A->B packet power at node B (estimate)"];
    marks = {'s', 'o'};
    offs = [-0.1, 0.1];
    for d = 1:2
        med = nan(1, height(S)); lo = med; hi = med;
        for k = 1:height(S)
            v = C.packetPowerDbFs_est(C.runId == S.runId(k) & C.receiver == dirs(d));
            v = v(~isnan(v));
            if ~isempty(v)
                med(k) = median(v); lo(k) = min(v); hi(k) = max(v);
            end
        end
        h(end + 1) = errorbar(ax, x + offs(d), med, med - lo, hi - med, 'LineStyle', 'none', ...
            'Marker', marks{d}, 'Color', dirColor(d, :), 'MarkerFaceColor', dirColor(d, :), ...
            'MarkerSize', 9, 'LineWidth', 2, 'CapSize', 8); %#ok<AGROW>
        labels(end + 1) = names(d); %#ok<AGROW>
        for k = find(~isnan(med))
            if offs(d) < 0
                text(ax, x(k) + offs(d) - 0.08, med(k), sprintf('%.1f', med(k)), 'FontSize', 9, ...
                    'Color', style.ink, 'HorizontalAlignment', 'right');
            else
                text(ax, x(k) + offs(d) + 0.08, med(k), sprintf('%.1f', med(k)), 'FontSize', 9, ...
                    'Color', style.ink);
            end
        end
    end
    ub = S.BtoA_packetPowerUpperBound_dBFS_est;
    if any(isfinite(ub))
        h(end + 1) = plot(ax, x(isfinite(ub)) - 0.1, ub(isfinite(ub)), 'v', ...
            'Color', dirColor(1, :), 'MarkerSize', 11, 'LineWidth', 2);
        labels(end + 1) = "B->A: no packet detected (upper bound)";
    end
    xticks(ax, x);
    xticklabels(ax, S.runId + " " + S.sessionDate);
    xlim(ax, [0.4, height(S) + 0.6]);
    ylabel(ax, 'dBFS');
    legend(ax, h, labels, 'Location', 'southwest', 'Interpreter', 'none');
    text(ax, 0.98, 0.95, "Same TX 5 dB / RX 12 dB in every run. Markers = median, bars = min-max.", ...
        'Units', 'normalized', 'HorizontalAlignment', 'right', 'FontSize', 9, 'Color', style.muted);
    name = saveFigure(fig, figDir, "fig4_added_noise_vs_packet_power");
end

function name = figAttemptCauses(S, T, note, figDir)
    causes = ["success", "noise_checksum", "switching_fragment", "no_reply_energy", ...
        "sync_header", "AtoB_loss", "ambiguous_energy", "ambiguous_no_reference"];
    names = ["success", "noise: complete copy failed checksum", ...
        "switch-over: fragment only (estimate)", "no reply energy at A", ...
        "sync/header rejected", "A->B loss", "ambiguous", "ambiguous (no reference)"];
    palette = [0.165 0.471 0.839; 0.922 0.408 0.204; 0.106 0.686 0.478; ...
        0.929 0.631 0.000; 0.910 0.482 0.643; 0.000 0.514 0.000; ...
        0.384 0.314 0.839; 0.890 0.286 0.282];

    fig = newLightFigure([100 100 1200 620]);
    tl = tiledlayout(fig, 1, 2, 'TileSpacing', 'compact');
    title(tl, "Node A listen attempts by cause (one attempt = one A transmission + 25 s listen)", ...
        'FontWeight', 'bold');
    subtitle(tl, note, 'FontSize', 9, 'Color', [0.32 0.32 0.31]);

    for panel = 1:2
        ax = nexttile(tl);
        hold(ax, 'on'); grid(ax, 'on'); ax.GridAlpha = 0.12; ax.Box = 'off';
        if panel == 1
            col = "cause"; t = "Auto detector (power rise on clean receivers)";
        else
            col = "causeLegacy"; t = "Legacy detector (CFO tone, as 2026-10-26 analysis)";
        end
        M = zeros(height(S), numel(causes));
        for k = 1:height(S)
            for c = 1:numel(causes)
                M(k, c) = sum(T.runId == S.runId(k) & T.(col) == causes(c));
            end
        end
        used = any(M > 0, 1);
        b = bar(ax, M(:, used), 'stacked', 'EdgeColor', 'w', 'LineWidth', 1.5, 'BarWidth', 0.6);
        idx = find(used);
        for j = 1:numel(b)
            b(j).FaceColor = palette(idx(j), :);
        end
        for k = 1:height(S)
            text(ax, k, sum(M(k, :)) + 0.3, string(sum(M(k, :))), 'HorizontalAlignment', 'center');
        end
        xticks(ax, 1:height(S));
        xticklabels(ax, S.runId + " (n=1)");
        ylabel(ax, 'Attempts');
        title(ax, t, 'FontWeight', 'normal');
        legend(ax, b, names(used), 'Location', 'northwest');
        ylim(ax, [0, ceil(max(sum(M, 2)) * 1.6) + 1]);
    end
    name = saveFigure(fig, figDir, "fig5_attempts_by_cause");
end

function name = figPowerTimeline(S, C, style, note, figDir)
    dates = unique(S.sessionDate, 'stable');
    fig = newLightFigure([100 100 1200 600]);
    tl = tiledlayout(fig, 1, numel(dates), 'TileSpacing', 'compact');
    title(tl, "Estimated packet power of every complete packet, in session time order", ...
        'FontWeight', 'bold');
    subtitle(tl, note, 'FontSize', 9, 'Color', [0.32 0.32 0.31]);
    dirColor = style.palette([1 2], :);
    dirs = ["A", "B"];
    names = ["B->A (at node A)", "A->B (at node B)"];
    marks = {'s', 'o'};
    for d = 1:numel(dates)
        ax = nexttile(tl);
        hold(ax, 'on'); grid(ax, 'on'); ax.GridAlpha = 0.12; ax.Box = 'off';
        h = gobjects(0);
        for r = 1:2
            rows = C.sessionDate == dates(d) & C.receiver == dirs(r) & ~isnan(C.packetPowerDbFs_est);
            t = datetime(dates(d)) + duration(C.capturedAt(rows), 'InputFormat', 'hh:mm:ss.SSS');
            h(r) = plot(ax, t, C.packetPowerDbFs_est(rows), 'LineStyle', 'none', ...
                'Marker', marks{r}, 'Color', dirColor(r, :), 'MarkerFaceColor', dirColor(r, :), ...
                'MarkerSize', 7);
        end
        runsHere = S(S.sessionDate == dates(d), :);
        yl = ylim(ax);
        for k = 1:height(runsHere)
            rows = C.runId == runsHere.runId(k);
            t0 = min(datetime(dates(d)) + duration(C.capturedAt(rows), 'InputFormat', 'hh:mm:ss.SSS'));
            xline(ax, t0, ':', runsHere.runId(k), 'Color', style.muted, ...
                'LabelVerticalAlignment', 'bottom', 'FontSize', 9);
        end
        ylim(ax, yl);
        title(ax, "Session " + dates(d) + " (each PC's own clock)", 'FontWeight', 'normal');
        ylabel(ax, 'Packet power (dBFS, estimate)');
        legend(ax, h, names, 'Location', 'northeast');
    end
    name = saveFigure(fig, figDir, "fig6_packet_power_timeline");
end

function name = figCommTime(S, R, style, note, figDir)
    [fig, ax] = newFigure("Communication time per committed round at node A", note);
    have = arrayfun(@(id) any(R.runId == id), S.runId);
    ids = S.runId(have);
    maxRound = max(S.roundsPlanned);
    M = nan(maxRound, numel(ids));
    for k = 1:numel(ids)
        r = R(R.runId == ids(k), :);
        M(r.round, k) = r.commTimeA_s;
    end
    b = bar(ax, 1:maxRound, M, 'grouped', 'EdgeColor', 'w', 'LineWidth', 1.5);
    idx = find(have);
    for k = 1:numel(b)
        b(k).FaceColor = style.color(idx(k), :);
    end
    labels = style.label(have);
    for k = 1:numel(ids)
        if S.aborted(S.runId == ids(k))
            labels(k) = labels(k) + " (aborted; later rounds not reached)";
        end
    end
    legend(ax, b, labels, 'Location', 'northwest', 'Interpreter', 'none');
    xlabel(ax, 'Committed round');
    ylabel(ax, 'Communication time at node A (s)');
    xticks(ax, 1:maxRound);
    ylim(ax, [0, max(M(:), [], 'omitnan') * 1.35]);
    if any(~have)
        text(ax, 0.98, 0.95, "No committed round: " + strjoin(S.runId(~have).', ", "), ...
            'Units', 'normalized', 'HorizontalAlignment', 'right', 'FontSize', 9, 'Color', style.muted);
    end
    text(ax, 0.98, 0.89, "About 18-21 s = one exchange; each failed exchange adds about 39-40 s.", ...
        'Units', 'normalized', 'HorizontalAlignment', 'right', 'FontSize', 9, 'Color', style.muted);
    name = saveFigure(fig, figDir, "fig7_commtime_per_round");
end

function name = figCaptureClasses(S, counts, note, figDir)
    classes = ["accepted", "checksum_failure", "energy_fragment_no_sync", ...
        "truncated_fragment", "sync_header_failure", "stale_valid_packet"];
    names = ["accepted", "checksum failure", "energy fragment (no sync)", ...
        "truncated fragment", "sync/header failure", "stale valid packet"];
    palette = [0.165 0.471 0.839; 0.922 0.408 0.204; 0.106 0.686 0.478; ...
        0.929 0.631 0.000; 0.910 0.482 0.643; 0.000 0.514 0.000];

    fig = newLightFigure([100 100 1200 620]);
    tl = tiledlayout(fig, 1, 2, 'TileSpacing', 'compact');
    title(tl, "Captures with peer energy, by decoder outcome (empty captures counted above each bar)", ...
        'FontWeight', 'bold');
    subtitle(tl, note, 'FontSize', 9, 'Color', [0.32 0.32 0.31]);
    recv = ["A", "B"];
    ttl = ["Node A receiver (B->A link; noise added here in noisy runs)", ...
        "Node B receiver (A->B link; never any added noise)"];
    for p = 1:2
        ax = nexttile(tl);
        hold(ax, 'on'); grid(ax, 'on'); ax.GridAlpha = 0.12; ax.Box = 'off';
        M = zeros(height(S), numel(classes));
        empty = zeros(height(S), 1);
        for k = 1:height(S)
            row = counts(counts.runId == S.runId(k) & counts.receiver == recv(p), :);
            for c = 1:numel(classes)
                M(k, c) = row.(classes(c));
            end
            empty(k) = row.empty_capture;
        end
        used = any(M > 0, 1);
        b = bar(ax, M(:, used), 'stacked', 'EdgeColor', 'w', 'LineWidth', 1.5, 'BarWidth', 0.6);
        idx = find(used);
        for j = 1:numel(b)
            b(j).FaceColor = palette(idx(j), :);
        end
        top = max(sum(M, 2));
        for k = 1:height(S)
            text(ax, k, sum(M(k, :)) + 0.03 * top + 0.3, "empty " + empty(k), ...
                'HorizontalAlignment', 'center', 'FontSize', 9);
        end
        xticks(ax, 1:height(S));
        xticklabels(ax, S.runId);
        ylabel(ax, 'Captures (1 s each, 0.4 s overlap)');
        title(ax, ttl(p), 'FontWeight', 'normal');
        legend(ax, b, names(used), 'Location', 'northwest');
        ylim(ax, [0, top * 1.25 + 1]);
    end
    name = saveFigure(fig, figDir, "fig8_capture_classes");
end

%% ======================================================================
% Markdown
% ======================================================================

function writeMarkdown(file, study, T1, T2b, T3, T4, T5, figs)
    S = study.summary;
    L = strings(0, 1);
    L(end + 1) = "# Noise-study offline report";
    L(end + 1) = "";
    L(end + 1) = "Generated " + string(datetime('now')) + " by `ddca2_noiseStudyReport` from `study.mat` (" + ...
        study.createdAt + ", " + study.matlabVersion + "). Software only: saved files, no radio.";
    L(end + 1) = "";
    L(end + 1) = "Input files: " + height(study.inputHashes) + "; unchanged during analysis (SHA-256 before = after): **" + ...
        string(study.inputsUnchanged) + "**. Reference run for bit-identity: `" + study.referenceRun + "`.";
    L(end + 1) = "";
    L(end + 1) = "## 1. Runs";
    L(end + 1) = "";
    L(end + 1) = "| Run | Condition | Trial | Added noise A (configured) | B→A packet power (est.) | A→B packet power (est.) | Eb/N0 at A (est.) | Outcome | Final gap | Comm. time A | Retx A | Dup. replies B |";
    L(end + 1) = "|---|---|---|---|---|---|---|---|---|---|---|---|";
    for k = 1:height(T1)
        L(end + 1) = "| " + T1.runId(k) + " | " + T1.condition(k) + " | " + T1.trial(k) + " | " + ...
            noiseText(T1.addedNoiseA_dBFS_configured(k)) + " | " + powerText(S, k, "BtoA") + " | " + ...
            powerText(S, k, "AtoB") + " | " + ebn0Text(S, k) + " | " + T1.outcome(k) + " | " + ...
            T1.finalDualityGap(k) + " | " + commText(S, k) + " | " + T1.retransmissionsA(k) + ...
            " | " + T1.duplicateRepliesB(k) + " |"; %#ok<AGROW>
    end
    L(end + 1) = "";
    L(end + 1) = "## 2. Failed node-A attempts by cause";
    L(end + 1) = "";
    L(end + 1) = "| Run | Attempts | Success | Noise (checksum) | Switch-over fragment (est.) | No reply energy | Other | Legacy: noise / switch / no energy |";
    L(end + 1) = "|---|---|---|---|---|---|---|---|";
    for k = 1:height(T2b)
        other = T2b.sync_header(k) + T2b.AtoB_loss(k) + T2b.ambiguous_energy(k) + T2b.ambiguous_no_reference(k);
        L(end + 1) = "| " + T2b.runId(k) + " | " + T2b.attemptsA(k) + " | " + T2b.success(k) + " | " + ...
            T2b.noise_checksum(k) + " | " + T2b.switching_fragment(k) + " | " + T2b.no_reply_energy(k) + ...
            " | " + other + " | " + T2b.legacy_noise_checksum(k) + " / " + T2b.legacy_switching_fragment(k) + ...
            " / " + T2b.legacy_no_reply_energy(k) + " |"; %#ok<AGROW>
    end
    L(end + 1) = "";
    L(end + 1) = "## 3. Duality gap per committed round";
    L(end + 1) = "";
    gapCols = string(T3.Properties.VariableNames(startsWith(T3.Properties.VariableNames, "gap_")));
    L(end + 1) = "| Round | " + strjoin(extractAfter(gapCols, "gap_"), " | ") + " |";
    L(end + 1) = "|---" + join(repmat("|---", 1, numel(gapCols)), "") + "|";
    for r = 1:height(T3)
        vals = strings(1, numel(gapCols));
        for c = 1:numel(gapCols)
            vals(c) = T3.(gapCols(c))(r);
        end
        L(end + 1) = "| " + r + " | " + strjoin(vals, " | ") + " |"; %#ok<AGROW>
    end
    L(end + 1) = "";
    L(end + 1) = "## 4. By condition";
    L(end + 1) = "";
    L(end + 1) = "| Condition | Trials | Completed | 95% CI (Wilson) | Comm. time, completed (median, range) | Note |";
    L(end + 1) = "|---|---|---|---|---|---|";
    for k = 1:height(T4)
        L(end + 1) = "| " + T4.condition(k) + " | " + T4.trials(k) + " (" + T4.runIds(k) + ") | " + ...
            T4.completed(k) + "/" + T4.trials(k) + " | " + sprintf("%.2f-%.2f", ...
            T4.completionRate_Wilson95_low(k), T4.completionRate_Wilson95_high(k)) + " | " + ...
            rangeText(T4, k) + " | " + T4.note(k) + " |"; %#ok<AGROW>
    end
    L(end + 1) = "";
    L(end + 1) = "## 5. Limitations";
    L(end + 1) = "";
    for k = 1:height(T5)
        L(end + 1) = "- **" + T5.topic(k) + ":** " + T5.limitation(k); %#ok<AGROW>
    end
    L(end + 1) = "";
    L(end + 1) = "## 6. Figures";
    L(end + 1) = "";
    for f = figs(:).'
        L(end + 1) = "- `figures/" + f + ".png` (and `.fig`)"; %#ok<AGROW>
    end
    L(end + 1) = "";

    fid = fopen(file, 'w', 'n', 'UTF-8');
    fprintf(fid, "%s\n", L);
    fclose(fid);
end

function t = noiseText(x)
    if isfinite(x)
        t = sprintf("%g dBFS", x);
    else
        t = "none";
    end
end

function t = powerText(S, k, d)
    n = S.(d + "_packets_n")(k);
    if n > 0
        t = sprintf("%.1f dBFS (%.1f..%.1f, n=%d)", S.(d + "_packetPower_median_dBFS_est")(k), ...
            S.(d + "_packetPower_min_dBFS_est")(k), S.(d + "_packetPower_max_dBFS_est")(k), n);
    elseif d == "BtoA" && isfinite(S.BtoA_packetPowerUpperBound_dBFS_est(k))
        t = sprintf("not detected (<= %.1f dBFS)", S.BtoA_packetPowerUpperBound_dBFS_est(k));
    else
        t = "not detected";
    end
end

function t = ebn0Text(S, k)
    if ~isfinite(S.addedNoiseA_dBFS_cfg(k))
        t = "n/a (clean)";
    elseif S.EbN0A_n(k) > 0
        t = sprintf("%.1f dB (%.1f..%.1f)", S.EbN0A_median_dB_est(k), S.EbN0A_min_dB_est(k), ...
            S.EbN0A_max_dB_est(k));
    elseif isfinite(S.EbN0A_upperBound_dB_est(k))
        t = sprintf("<= %.1f dB (upper bound)", S.EbN0A_upperBound_dB_est(k));
    else
        t = "not estimable";
    end
end

function t = commText(S, k)
    if isnan(S.totalCommTimeA_s(k))
        t = sprintf("none committed (stopped after %.0f s)", S.timeToAbortA_s(k));
    elseif S.aborted(k)
        t = sprintf("%.1f s (%s; aborted after %.0f s)", S.totalCommTimeA_s(k), S.commTimeScope(k), ...
            S.timeToAbortA_s(k));
    else
        t = sprintf("%.1f s", S.totalCommTimeA_s(k));
    end
end

function t = rangeText(T4, k)
    if isnan(T4.commTimeCompleted_median_s(k))
        t = "none completed";
    else
        t = sprintf("%.1f s (%.1f..%.1f)", T4.commTimeCompleted_median_s(k), ...
            T4.commTimeCompleted_min_s(k), T4.commTimeCompleted_max_s(k));
    end
end

%% ======================================================================
% Small helpers
% ======================================================================

function [lo, hi] = wilson(k, n)
    z = 1.959963984540054;
    if n == 0
        lo = NaN; hi = NaN; return;
    end
    p = k / n;
    d = 1 + z^2 / n;
    c = (p + z^2 / (2 * n)) / d;
    h = z * sqrt(p * (1 - p) / n + z^2 / (4 * n^2)) / d;
    lo = max(0, c - h);
    hi = min(1, c + h);
end

function x = rmnan(x)
    x = x(~isnan(x));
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

function v = rangeOrNaN(x)
    if isempty(x), v = NaN; else, v = max(x) - min(x); end
end
