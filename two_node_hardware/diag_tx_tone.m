function report = diag_tx_tone(durationSeconds)
% diag_tx_tone  HARDWARE, TRANSMITS. Run only with approval.
%
% Sends a +20 kHz tone (915.020 MHz) keyed 1 s ON / 1 s OFF, as ONE
% continuous stream: 0.1 s frames passed to tx() back to back, zeros
% during OFF, so there are no stream gaps or underrun bursts. TX gain is
% fixed at cfg.txGain (5 dB), the same as the training script.
%
%   diag_tx_tone        % 30 s
%   diag_tx_tone(60)
%
% Start diag_rx_capture on the other PC FIRST (it records 45 s).
%
% It also checks that the radio really consumes samples: 30 s of samples
% must take about 30 s of wall-clock time. If tx() returns much faster,
% samples are not reaching the radio at 200 kS/s.
%
% Output: results/diagnostics/DIAG_tx_tone_<time>.csv

    if nargin < 1 || isempty(durationSeconds)
        durationSeconds = 30;
    end

    cfg = ddca2_config("A");

    if ~isfolder(cfg.diagDir)
        mkdir(cfg.diagDir);
    end

    fs = cfg.masterClockRate / cfg.interpolationFactor;
    frameLength = round(0.1 * fs);
    frameCount = round(durationSeconds / 0.1);

    % 20 kHz x 0.1 s = 2000 whole cycles, so frames join without a phase jump.
    n = (0:frameLength - 1).';
    toneFrame = cfg.toneAmplitude * exp(1j * 2 * pi * cfg.toneOffsetHz * n / fs);
    zeroFrame = complex(zeros(frameLength, 1));

    % ON for frames 1-10, OFF for 11-20, ...
    isOn = mod(floor((0:frameCount - 1) / 10), 2) == 0;

    tx = comm.SDRuTransmitter( ...
        'Platform', 'N200/N210/USRP2', ...
        'IPAddress', cfg.radioIPAddress, ...
        'CenterFrequency', cfg.centerFrequency, ...
        'Gain', cfg.txGain, ...
        'MasterClockRate', cfg.masterClockRate, ...
        'InterpolationFactor', cfg.interpolationFactor, ...
        'TransportDataType', 'int16');

    cleanupRadio = onCleanup(@() release(tx));

    disp(info(tx));

    fprintf("Tone %.3f MHz (+%.0f kHz), amplitude %.2f, TX gain %.1f dB\n", ...
        (cfg.centerFrequency + cfg.toneOffsetHz) / 1e6, cfg.toneOffsetHz / 1e3, ...
        cfg.toneAmplitude, cfg.txGain);

    % First call starts the stream (can take seconds); not timed.
    tx(zeroFrame);

    underruns = false(frameCount, 1);
    callSeconds = zeros(frameCount, 1);

    startedAt = datetime('now', 'Format', 'HH:mm:ss.SSS');
    fprintf("ON/OFF pattern STARTED at %s (this PC's clock)\n", string(startedAt));

    runTimer = tic;

    for k = 1:frameCount
        callTimer = tic;

        if isOn(k)
            underruns(k) = tx(toneFrame);
        else
            underruns(k) = tx(zeroFrame);
        end

        callSeconds(k) = toc(callTimer);

        if mod(k, 10) == 0
            fprintf("t = %5.1f s  %s  underruns so far %d\n", k * 0.1, ...
                pick(isOn(k), "ON ", "OFF"), sum(underruns(1:k)));
        end
    end

    % End on zeros so the radio does not hold a tone sample.
    for k = 1:5
        tx(zeroFrame);
    end

    elapsed = toc(runTimer);
    stoppedAt = datetime('now', 'Format', 'HH:mm:ss.SSS');
    realTimeRatio = elapsed / (frameCount * 0.1);

    fprintf("Pattern STOPPED at %s. Wall time %.2f s for %.1f s of samples " + ...
        "(ratio %.2f), underruns %d\n", string(stoppedAt), elapsed, ...
        frameCount * 0.1, realTimeRatio, sum(underruns));

    if realTimeRatio < 0.8
        fprintf("WARNING: tx() returned faster than real time. The samples are " + ...
            "probably NOT being transmitted at 200 kS/s.\n");
    else
        fprintf("Stream ran at real time: the radio consumed the samples.\n");
    end

    report = table("RF_DIAGNOSTIC_TX_TONE", string(startedAt), string(stoppedAt), ...
        cfg.centerFrequency, cfg.toneOffsetHz, cfg.toneAmplitude, cfg.txGain, ...
        frameCount * 0.1, elapsed, realTimeRatio, sum(underruns), ...
        max(callSeconds), ...
        'VariableNames', {'dataSource', 'startedAt', 'stoppedAt', ...
        'centerFrequencyHz', 'toneOffsetHz', 'amplitude', 'txGainDb', ...
        'sampleSeconds', 'wallSeconds', 'realTimeRatio', 'underruns', ...
        'longestCallSeconds'});

    file = fullfile(cfg.diagDir, "DIAG_tx_tone_" + ...
        string(datetime('now', 'Format', 'yyyyMMdd_HHmmss')) + ".csv");
    writetable(report, file);
    fprintf("Saved %s\n", file);
end

function out = pick(condition, a, b)
    if condition
        out = a;
    else
        out = b;
    end
end
