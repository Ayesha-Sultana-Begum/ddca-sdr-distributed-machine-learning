function summary = diag_analyze_tone(file, toneOffsetHz)
% diag_analyze_tone  OFFLINE, STANDALONE tone check of a raw capture
% saved by diag_rx_capture. Needs only this file and the MAT recording:
% no dataset, no professor code, no packet decoder, no radio.
%
%   diag_analyze_tone('DIAG_rx_capture_20261020_121657.mat')
%   diag_analyze_tone('DIAG_rx_capture_....mat', 20e3)
%
% Expected signal (diag_tx_tone): a tone at +toneOffsetHz (default 20 kHz)
% keyed 1 s ON / 1 s OFF for about 30 s.
%
% For every 0.1 s block it measures:
%   totalDbFs  total received power
%   toneDbFs   power within +-5 kHz of +toneOffsetHz (allows for CFO)
%   refDbFs    power in a 10 kHz band at +60 kHz (no signal expected),
%              scaled to the same bandwidth
%   toneOverRefDb = toneDbFs - refDbFs
% A block is "tone present" when toneOverRefDb >= 10 dB.
%
% TONE DETECTED requires all of:
%   1. a spectral line within +-15 kHz of +toneOffsetHz at least 20 dB
%      above the median of the averaged spectrum,
%   2. at least 10 tone-present blocks (1 s), and
%   3. tone-band power in tone-present blocks at least 10 dB above the
%      tone-absent blocks.
% Otherwise the result is NOT DETECTED, with each criterion's value.
%
% Output next to the recording:
%   <name>_tone.png          timeline, spectra, spectrogram
%   <name>_tone_blocks.csv   one row per 0.1 s block
%   <name>_tone_summary.csv  one row with the results

    if nargin < 2 || isempty(toneOffsetHz)
        toneOffsetHz = 20e3;
    end

    loaded = load(file);

    if ~isfield(loaded, 'iq')
        error("%s has no variable 'iq' (not a diag_rx_capture recording).", file);
    end

    x = double(loaded.iq(:));
    fs = getOr(loaded, 'sampleRate', 200e3);
    centerFrequency = getOr(loaded, 'centerFrequency', 915e6);
    startedAt = string(getOr(loaded, 'startedAt', "unknown"));
    overflowCount = sum(getOr(loaded, 'overflowFlags', 0));

    fprintf("=============================================\n");
    fprintf("STANDALONE TONE ANALYSIS (recorded RF samples)\n");
    fprintf("File            : %s\n", file);
    fprintf("Samples         : %d (%.1f s at %.0f S/s), recording started %s\n", ...
        numel(x), numel(x) / fs, fs, startedAt);
    fprintf("Overflows       : %d\n", overflowCount);
    fprintf("Expected tone   : %+.0f Hz from %.3f MHz (%.3f MHz)\n", toneOffsetHz, ...
        centerFrequency / 1e6, (centerFrequency + toneOffsetHz) / 1e6);
    fprintf("=============================================\n");

    %% Per-block measurements (0.1 s blocks, Hann-windowed FFT)

    blockLength = round(0.1 * fs);
    blockCount = floor(numel(x) / blockLength);

    if blockCount < 10
        error("Recording is shorter than 1 s; nothing to analyze.");
    end

    blocks = reshape(x(1:blockCount * blockLength), blockLength, blockCount);
    window = 0.5 - 0.5 * cos(2 * pi * (0:blockLength - 1).' / blockLength);
    windowPower = sum(window .^ 2);

    blockSpectra = abs(fft(blocks .* window)) .^ 2 / (windowPower * blockLength);
    f = (0:blockLength - 1).' * fs / blockLength;
    f(f >= fs / 2) = f(f >= fs / 2) - fs;

    toneBand = abs(f - toneOffsetHz) <= 5e3;
    refCenter = toneOffsetHz + 40e3;
    if refCenter + 5e3 >= fs / 2
        refCenter = -(fs / 4);
    end
    refBand = abs(f - refCenter) <= 5e3;

    totalDbFs = 10 * log10(mean(abs(blocks) .^ 2, 1).' + realmin);
    toneDbFs = 10 * log10(sum(blockSpectra(toneBand, :), 1).' + realmin);
    refDbFs = 10 * log10(sum(blockSpectra(refBand, :), 1).' * ...
        nnz(toneBand) / nnz(refBand) + realmin);
    toneOverRefDb = toneDbFs - refDbFs;

    present = toneOverRefDb >= 10;
    presentCount = nnz(present);
    absentCount = blockCount - presentCount;

    %% Averaged spectrum and strongest line near the expected offset

    averageSpectrum = mean(blockSpectra, 2);
    medianLevel = median(averageSpectrum(abs(f) > 3 * fs / blockLength));

    nearTone = abs(f - toneOffsetHz) <= 15e3;
    [linePower, lineIndex] = max(averageSpectrum .* nearTone);
    lineOverMedianDb = 10 * log10(linePower / medianLevel);
    lineHz = f(lineIndex);

    nearImage = abs(f + toneOffsetHz) <= 15e3;
    [imagePower, imageIndex] = max(averageSpectrum .* nearImage);
    imageOverMedianDb = 10 * log10(imagePower / medianLevel);

    usable = abs(f) > 3 * fs / blockLength;
    [anyPower, anyIndex] = max(averageSpectrum .* usable);
    anyLineHz = f(anyIndex);
    anyLineOverMedianDb = 10 * log10(anyPower / medianLevel);

    % Fine frequency estimate: long FFT over the tone-present blocks only.
    fineHz = NaN;
    if presentCount >= 10
        presentSamples = reshape(blocks(:, present), [], 1);
        nfft = 2 ^ nextpow2(4 * numel(presentSamples));
        longSpectrum = abs(fft(presentSamples, nfft)) .^ 2;
        fLong = (0:nfft - 1).' * fs / nfft;
        fLong(fLong >= fs / 2) = fLong(fLong >= fs / 2) - fs;
        [~, k] = max(longSpectrum .* (abs(fLong - lineHz) <= 2 * fs / blockLength));
        fineHz = fLong(k);
    end

    %% Tone-present vs tone-absent

    if presentCount > 0 && absentCount > 0
        presentToneDbFs = 10 * log10(mean(10 .^ (toneDbFs(present) / 10)));
        absentToneDbFs = 10 * log10(mean(10 .^ (toneDbFs(~present) / 10)));
        presentTotalDbFs = 10 * log10(mean(10 .^ (totalDbFs(present) / 10)));
        absentTotalDbFs = 10 * log10(mean(10 .^ (totalDbFs(~present) / 10)));
        contrastDb = presentToneDbFs - absentToneDbFs;
    else
        presentToneDbFs = NaN;
        absentToneDbFs = 10 * log10(mean(10 .^ (toneDbFs / 10)));
        presentTotalDbFs = NaN;
        absentTotalDbFs = 10 * log10(mean(10 .^ (totalDbFs / 10)));
        contrastDb = NaN;
    end

    % 1 s ON / 1 s OFF keying: count ON<->OFF switches of the present flag.
    transitions = nnz(diff(present));

    %% Verdict

    criterion1 = lineOverMedianDb >= 20;
    criterion2 = presentCount >= 10;
    criterion3 = ~isnan(contrastDb) && contrastDb >= 10;
    detected = criterion1 && criterion2 && criterion3;

    fprintf("\nTimeline ('#' = tone-band power >= 10 dB above reference band), 10 s per line:\n");
    marks = repmat('.', 1, blockCount);
    marks(present) = '#';
    for first = 1:100:blockCount
        last = min(first + 99, blockCount);
        fprintf("%5.0f s  %s\n", (first - 1) * 0.1, marks(first:last));
    end

    fprintf("\nTotal power (median over blocks)   : %.1f dBFS\n", median(totalDbFs));
    fprintf("Strongest line within +-15 kHz of %+.0f kHz: %+.1f Hz, %.1f dB over median\n", ...
        toneOffsetHz / 1e3, lineHz, lineOverMedianDb);
    fprintf("Strongest line anywhere            : %+.1f Hz, %.1f dB over median\n", ...
        anyLineHz, anyLineOverMedianDb);
    fprintf("Line near the mirror (%+.0f kHz)     : %+.1f Hz, %.1f dB over median\n", ...
        -toneOffsetHz / 1e3, f(imageIndex), imageOverMedianDb);
    fprintf("Tone-present blocks                : %d of %d (%.1f s), ON/OFF switches %d\n", ...
        presentCount, blockCount, presentCount * 0.1, transitions);
    fprintf("Tone-band power present / absent   : %.1f / %.1f dBFS (contrast %.1f dB)\n", ...
        presentToneDbFs, absentToneDbFs, contrastDb);
    fprintf("Total power present / absent       : %.1f / %.1f dBFS\n", ...
        presentTotalDbFs, absentTotalDbFs);

    fprintf("\nCriteria: line >= 20 dB [%s], >= 10 present blocks [%s], contrast >= 10 dB [%s]\n", ...
        yesNo(criterion1), yesNo(criterion2), yesNo(criterion3));

    if detected
        cfoHz = fineHz - toneOffsetHz;
        fprintf("RESULT: TONE DETECTED at %+.1f Hz -> CFO %+.1f Hz (%.2f ppm at %.0f MHz)\n", ...
            fineHz, cfoHz, cfoHz / centerFrequency * 1e6, centerFrequency / 1e6);
        if transitions >= 10
            fprintf("        The ON/OFF keying is visible (%d switches).\n", transitions);
        end
    else
        cfoHz = NaN;
        fprintf("RESULT: TONE NOT DETECTED.\n");
        if imageOverMedianDb >= 20 && imageOverMedianDb > lineOverMedianDb
            fprintf("        A line near the mirror frequency is strong: check for I/Q " + ...
                "swap or a negative offset at the transmitter.\n");
        end
    end

    %% Save CSV files

    [folder, base] = fileparts(char(file));
    if isempty(folder)
        folder = pwd;
    end
    prefix = fullfile(folder, base);

    blockTable = table((0:blockCount - 1).' * 0.1, totalDbFs, toneDbFs, refDbFs, ...
        toneOverRefDb, present, ...
        'VariableNames', {'timeSec', 'totalDbFs', 'toneBandDbFs', 'refBandDbFs', ...
        'toneOverRefDb', 'tonePresent'});
    writetable(blockTable, [prefix '_tone_blocks.csv']);

    summary = table("RF_DIAGNOSTIC_RAW_IQ", string(file), startedAt, numel(x) / fs, ...
        overflowCount, toneOffsetHz, lineHz, fineHz, cfoHz, lineOverMedianDb, ...
        imageOverMedianDb, anyLineHz, anyLineOverMedianDb, presentCount, blockCount, ...
        transitions, presentToneDbFs, absentToneDbFs, contrastDb, ...
        presentTotalDbFs, absentTotalDbFs, detected, ...
        'VariableNames', {'dataSource', 'file', 'recordingStartedAt', 'seconds', ...
        'overflows', 'expectedOffsetHz', 'lineHz', 'fineLineHz', 'cfoHz', ...
        'lineOverMedianDb', 'mirrorOverMedianDb', 'strongestAnyHz', ...
        'strongestAnyOverMedianDb', 'tonePresentBlocks', 'blocks', 'onOffSwitches', ...
        'presentToneBandDbFs', 'absentToneBandDbFs', 'contrastDb', ...
        'presentTotalDbFs', 'absentTotalDbFs', 'toneDetected'});
    writetable(summary, [prefix '_tone_summary.csv']);

    %% Save PNG

    t = (0:blockCount - 1) * 0.1;
    fig = figure('Color', 'w', 'Position', [100 100 1100 800], 'Visible', 'off');
    layout = tiledlayout(fig, 3, 1, 'TileSpacing', 'compact');
    title(layout, sprintf("Recorded RF capture %s - tone %s", base, ...
        yesNo(detected, "DETECTED", "NOT DETECTED")), 'Interpreter', 'none');

    ax = nexttile(layout);
    plot(ax, t, totalDbFs, 'Color', [0 0 0]);
    hold(ax, 'on');
    plot(ax, t, toneDbFs, 'Color', [0 0.45 0.74]);
    plot(ax, t, refDbFs, 'Color', [0.65 0.65 0.65]);
    hold(ax, 'off');
    grid(ax, 'on');
    legend(ax, 'Total', sprintf('Tone band (%+.0f \\pm 5 kHz)', toneOffsetHz / 1e3), ...
        'Reference band (same width)', 'Location', 'best');
    xlabel(ax, 'Time (s)');
    ylabel(ax, 'Power (dBFS)');

    ax = nexttile(layout);
    plot(ax, f / 1e3, 10 * log10(averageSpectrum + realmin), 'Color', [0.6 0.6 0.6]);
    hold(ax, 'on');
    if presentCount > 0
        plot(ax, f / 1e3, 10 * log10(mean(blockSpectra(:, present), 2) + realmin), 'b');
    end
    xline(ax, toneOffsetHz / 1e3, '--r');
    hold(ax, 'off');
    grid(ax, 'on');
    xlim(ax, [-fs / 2, fs / 2] / 1e3);
    xlabel(ax, 'Offset from center frequency (kHz)');
    ylabel(ax, 'Power per bin (dBFS)');
    if presentCount > 0
        legend(ax, 'All blocks', 'Tone-present blocks', 'Expected offset', 'Location', 'best');
    else
        legend(ax, 'All blocks', 'Expected offset', 'Location', 'best');
    end

    ax = nexttile(layout);
    % Sum into 500 Hz bins so a narrow tone stays visible on screen.
    order = [find(f < 0); find(f >= 0)];
    binsPerRow = max(1, round(500 / (fs / blockLength)));
    rows = floor(numel(order) / binsPerRow);
    coarse = squeeze(sum(reshape(blockSpectra(order(1:rows * binsPerRow), :), ...
        binsPerRow, rows, blockCount), 1));
    fCoarse = mean(reshape(f(order(1:rows * binsPerRow)), binsPerRow, rows), 1);
    imagesc(ax, t, fCoarse / 1e3, 10 * log10(coarse + realmin));
    axis(ax, 'xy');
    colorbar(ax);
    xlabel(ax, 'Time (s)');
    ylabel(ax, 'Offset (kHz)');

    exportgraphics(fig, [prefix '_tone.png'], 'Resolution', 150);
    close(fig);

    fprintf("\nSaved %s_tone.png, %s_tone_blocks.csv, %s_tone_summary.csv\n", ...
        prefix, prefix, prefix);
end

function value = getOr(s, name, default)
    if isfield(s, name)
        value = s.(name);
    else
        value = default;
    end
end

function text = yesNo(condition, a, b)
    if nargin < 2
        a = "yes";
        b = "no";
    end
    if condition
        text = a;
    else
        text = b;
    end
end
