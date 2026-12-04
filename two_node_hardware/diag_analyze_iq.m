function report = diag_analyze_iq(file, toneOffsetHz)
% diag_analyze_iq  OFFLINE. Analyzes a raw capture from diag_rx_capture.
% No radio needed, so it also runs at home on copied files.
%
%   diag_analyze_iq("results/diagnostics/DIAG_rx_capture_....mat")
%
% Prints:
%   1. Power timeline, one character per 0.1 s
%      ('#' = more than 6 dB above the quietest 10%, '.' = not).
%      A 1 s ON / 1 s OFF tone shows as ##########..........
%   2. Strongest spectral line near +20 kHz -> carrier-frequency offset
%      (CFO) between the two radios, and the loss it causes for the
%      40-sample DBPSK symbols.
%   3. Packet decoding of every 1 s window (0.5 s steps) with
%      ddca54_diagnosticDecode, with and without CFO correction.
% Saves a spectrogram PNG and a summary CSV next to the capture.

    if nargin < 2 || isempty(toneOffsetHz)
        toneOffsetHz = 20e3;
    end

    cfg = ddca2_config("B");
    ddca2_addPaths(cfg);

    loaded = load(file, 'iq', 'sampleRate', 'startedAt');
    x = double(loaded.iq(:));
    fs = loaded.sampleRate;

    fprintf("=============================================\n");
    fprintf("Analysis of %s\n", file);
    fprintf("%.1f s of samples, recording started %s\n", numel(x) / fs, ...
        string(loaded.startedAt));

    %% 1. Power timeline

    blockLength = round(0.1 * fs);
    blockCount = floor(numel(x) / blockLength);
    blocks = reshape(x(1:blockCount * blockLength), blockLength, blockCount);
    blockDb = 10 * log10(mean(abs(blocks) .^ 2, 1) + realmin);

    sortedDb = sort(blockDb);
    floorDb = sortedDb(max(1, round(0.1 * blockCount)));
    active = blockDb > floorDb + 6;

    fprintf("\nNoise floor (10th percentile) %.1f dBFS, maximum %.1f dBFS\n", ...
        floorDb, max(blockDb));
    fprintf("Power timeline ('#' > floor + 6 dB), 10 s per line:\n");

    marks = repmat('.', 1, blockCount);
    marks(active) = '#';

    for first = 1:100:blockCount
        last = min(first + 99, blockCount);
        fprintf("%5.0f s  %s\n", (first - 1) * 0.1, marks(first:last));
    end

    %% 2. Spectrum and tone / CFO

    nfft = 4096;
    if any(active)
        source = blocks(:, active);
    else
        source = blocks;
    end

    segmentsPerBlock = floor(blockLength / nfft);
    window = 0.5 - 0.5 * cos(2 * pi * (0:nfft - 1).' / nfft);
    segments = reshape(source(1:segmentsPerBlock * nfft, :), nfft, []);
    spectrum = fftshift(mean(abs(fft(segments .* window)) .^ 2, 2));
    f = (-nfft / 2:nfft / 2 - 1).' * fs / nfft;

    usable = abs(f) > 3 * fs / nfft;
    medianLevel = median(spectrum(usable));
    near = abs(f - toneOffsetHz) < 15e3;
    [tonePeak, toneIndex] = max(spectrum .* near);
    toneDb = 10 * log10(tonePeak / medianLevel);
    imageNear = abs(f + toneOffsetHz) < 15e3;
    imageDb = 10 * log10(max(spectrum .* imageNear) / medianLevel);

    cfoHz = NaN;

    if toneDb >= 20
        % Refine with a long FFT over the strongest second.
        [~, best] = max(movmean(blockDb, 10));
        firstBlock = max(1, min(best - 4, blockCount - 9));
        chunk = reshape(blocks(:, firstBlock:firstBlock + 9), [], 1);
        longSpectrum = abs(fft(chunk, 2 ^ 20)) .^ 2;
        fLong = (0:2 ^ 20 - 1).' * fs / 2 ^ 20;
        fLong(fLong >= fs / 2) = fLong(fLong >= fs / 2) - fs;
        window20 = abs(fLong - f(toneIndex)) < 2 * fs / nfft;
        [~, k] = max(longSpectrum .* window20);
        cfoHz = fLong(k) - toneOffsetHz;

        symbolTime = cfg.samplesPerSymbol / fs;
        lossDb = 20 * log10(abs(sincOf(cfoHz * symbolTime)));

        fprintf("\nTONE FOUND at %+.1f Hz (%.1f dB over median).\n", fLong(k), toneDb);
        fprintf("CFO between the radios: %+.1f Hz (%.2f ppm at %.0f MHz)\n", ...
            cfoHz, cfoHz / cfg.centerFrequency * 1e6, cfg.centerFrequency / 1e6);
        fprintf("Effect on 40-sample DBPSK symbols: %.1f dB amplitude loss, " + ...
            "%.0f deg rotation per symbol (removed by the receiver's phase estimate)\n", ...
            lossDb, 360 * cfoHz * symbolTime);
        fprintf("Mirror at -%.0f kHz: %.1f dB over median (IQ image)\n", ...
            toneOffsetHz / 1e3, imageDb);
    else
        fprintf("\nNO TONE near +%.0f kHz (best %.1f dB over median).\n", ...
            toneOffsetHz / 1e3, toneDb);

        if imageDb >= 20
            fprintf("But a line at -%.0f kHz is %.1f dB over median: I/Q are " + ...
                "swapped or the TX is tuned differently.\n", toneOffsetHz / 1e3, imageDb);
        end
    end

    %% 3. Packet decoding per 1 s window

    windowLength = round(fs);
    starts = 1:round(fs / 2):max(1, numel(x) - windowLength + 1);
    stagesRaw = strings(numel(starts), 1);
    stagesCfo = strings(numel(starts), 1);
    acceptedInfo = strings(0, 1);

    for k = 1:numel(starts)
        segment = x(starts(k):min(starts(k) + windowLength - 1, numel(x)));

        raw = ddca54_diagnosticDecode(segment, cfg.vectorLength, ...
            cfg.samplesPerSymbol, [], "");
        stagesRaw(k) = raw.stage;

        [estimate, strength] = ddca2_estimateCfo(segment, fs, cfg.cfoMaxAbsHz);
        if strength >= cfg.cfoMinStrengthDb
            n = (0:numel(segment) - 1).';
            segment = segment .* exp(-1j * 2 * pi * estimate * n / fs);
        end

        corrected = ddca54_diagnosticDecode(segment, cfg.vectorLength, ...
            cfg.samplesPerSymbol, [], "");
        stagesCfo(k) = corrected.stage;

        if corrected.accepted
            acceptedInfo(end + 1, 1) = sprintf("%.1f s: sender %s round %d, CFO est %+.0f Hz", ...
                (starts(k) - 1) / fs, corrected.decodedSender, corrected.decodedRound, ...
                estimate); %#ok<AGROW>
        end
    end

    stageNames = ["no_sync", "truncated", "preamble_reject", "header_reject", ...
        "checksum_reject", "nonfinite_reject", "accepted"];

    fprintf("\nPacket decoding of %d one-second windows (overlapping by 0.5 s):\n", ...
        numel(starts));
    fprintf("%18s %10s %16s\n", "stage", "raw", "CFO-corrected");
    for name = stageNames
        fprintf("%18s %10d %16d\n", name, sum(stagesRaw == name), sum(stagesCfo == name));
    end

    for k = 1:numel(acceptedInfo)
        fprintf("  accepted: %s\n", acceptedInfo(k));
    end

    %% Spectrogram

    [folder, base] = fileparts(file);
    fig = figure('Color', 'w', 'Position', [100 100 1000 600]);
    layout = tiledlayout(fig, 2, 1, 'TileSpacing', 'compact');
    title(layout, "Raw I/Q at 915 MHz - real RF capture (" + base + ")", ...
        'Interpreter', 'none');

    ax = nexttile(layout);
    plot(ax, (0:blockCount - 1) * 0.1, blockDb, 'LineWidth', 1);
    grid(ax, 'on');
    xlabel(ax, 'Time (s)');
    ylabel(ax, 'Power per 0.1 s (dBFS)');

    ax = nexttile(layout);
    nfftS = 1024;
    perBlock = floor(blockLength / nfftS);
    windowS = 0.5 - 0.5 * cos(2 * pi * (0:nfftS - 1).' / nfftS);
    specImage = zeros(nfftS, blockCount);
    for b = 1:blockCount
        seg = reshape(blocks(1:perBlock * nfftS, b), nfftS, perBlock);
        specImage(:, b) = fftshift(mean(abs(fft(seg .* windowS)) .^ 2, 2));
    end
    imagesc(ax, (0:blockCount - 1) * 0.1, ...
        (-nfftS / 2:nfftS / 2 - 1) * fs / nfftS / 1e3, 10 * log10(specImage + realmin));
    axis(ax, 'xy');
    colorbar(ax);
    xlabel(ax, 'Time (s)');
    ylabel(ax, 'Offset from 915 MHz (kHz)');

    exportgraphics(fig, fullfile(folder, base + "_analysis.png"), 'Resolution', 150);

    report = table("RF_DIAGNOSTIC_RAW_IQ", string(file), numel(x) / fs, floorDb, ...
        max(blockDb), sum(active), toneDb, cfoHz, imageDb, ...
        sum(stagesRaw == "accepted"), sum(stagesCfo == "accepted"), ...
        sum(stagesCfo == "checksum_reject"), sum(stagesCfo == "no_sync"), ...
        'VariableNames', {'dataSource', 'file', 'seconds', 'noiseFloorDbFs', ...
        'maxBlockDbFs', 'activeBlocks', 'toneOverMedianDb', 'cfoHz', ...
        'imageOverMedianDb', 'acceptedWindowsRaw', 'acceptedWindowsCfo', ...
        'checksumRejectWindowsCfo', 'noSyncWindowsCfo'});

    writetable(report, fullfile(folder, base + "_analysis.csv"));
    fprintf("Saved %s_analysis.png / .csv\n", fullfile(folder, base));
end

function y = sincOf(x)
    if x == 0
        y = 1;
    else
        y = sin(pi * x) / (pi * x);
    end
end
