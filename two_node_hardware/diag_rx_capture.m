function file = diag_rx_capture(durationSeconds, rxGain)
% diag_rx_capture  HARDWARE, RECEIVE ONLY. Records continuous raw I/Q at
% 915 MHz, prints the power and the strongest tone once per second, saves
% the samples and analyzes them with diag_analyze_iq.
%
%   diag_rx_capture            % 45 s, RX gain 12 dB
%   diag_rx_capture(45, 25)    % more receive gain
%
% Start this FIRST, wait for "RECORDING", then start the transmitter
% (diag_tx_tone, or tx_ddca54_windows / rf_tx_ddca54 for packets).
%
% Output: results/diagnostics/DIAG_rx_capture_<time>.mat (+ analysis)

    if nargin < 1 || isempty(durationSeconds)
        durationSeconds = 45;
    end

    cfg = ddca2_config("B");

    if nargin < 2 || isempty(rxGain)
        rxGain = cfg.rxGain;
    end

    if ~isfolder(cfg.diagDir)
        mkdir(cfg.diagDir);
    end

    fs = cfg.masterClockRate / cfg.decimationFactor;
    frameLength = round(0.1 * fs);
    frameCount = round(durationSeconds / 0.1);

    rx = comm.SDRuReceiver( ...
        'Platform', 'N200/N210/USRP2', ...
        'IPAddress', cfg.radioIPAddress, ...
        'ReceiveAntennaPort', cfg.receiveAntennaPort, ...
        'CenterFrequency', cfg.centerFrequency, ...
        'Gain', rxGain, ...
        'MasterClockRate', cfg.masterClockRate, ...
        'DecimationFactor', cfg.decimationFactor, ...
        'OutputDataType', 'double', ...
        'TransportDataType', 'int16', ...
        'SamplesPerFrame', frameLength);

    cleanupRadio = onCleanup(@() release(rx));

    radioInfo = info(rx);
    disp(radioInfo);

    for discard = 1:5
        rx();
    end

    iq = complex(zeros(frameLength * frameCount, 1, 'single'));
    overflowFlags = false(frameCount, 1);
    emptyFrames = 0;
    stored = 0;

    startedAt = datetime('now', 'Format', 'HH:mm:ss.SSS');
    fprintf("RECORDING %d s from %s (this PC's clock). Start the transmitter now.\n", ...
        durationSeconds, string(startedAt));

    runTimer = tic;

    for k = 1:frameCount
        [x, len, overflow] = rx();

        if len <= 0
            emptyFrames = emptyFrames + 1;
            continue;
        end

        iq(stored + 1:stored + len) = single(x(1:len));
        stored = stored + len;
        overflowFlags(k) = overflow;

        if mod(k, 10) == 0 && stored >= fs
            lastSecond = double(iq(stored - fs + 1:stored));
            [peakHz, peakDb] = strongestTone(lastSecond, fs);
            fprintf("t = %5.1f s  power %6.1f dBFS  strongest peak %+8.0f Hz " + ...
                "(%4.1f dB over median)  overflows %d\n", k * 0.1, ...
                10 * log10(mean(abs(lastSecond) .^ 2) + realmin), peakHz, peakDb, ...
                sum(overflowFlags(1:k)));
        end
    end

    elapsed = toc(runTimer);
    iq = iq(1:stored);

    fprintf("Recorded %.1f s of samples in %.1f s wall time; overflows %d, " + ...
        "empty frames %d\n", stored / fs, elapsed, sum(overflowFlags), emptyFrames);

    centerFrequency = cfg.centerFrequency;
    sampleRate = fs;
    startedAt = string(startedAt);
    dataSource = "RF_DIAGNOSTIC_RAW_IQ";

    file = fullfile(cfg.diagDir, "DIAG_rx_capture_" + ...
        string(datetime('now', 'Format', 'yyyyMMdd_HHmmss')) + ".mat");
    save(file, 'iq', 'sampleRate', 'centerFrequency', 'rxGain', 'overflowFlags', ...
        'startedAt', 'elapsed', 'radioInfo', 'dataSource', '-v7.3');
    fprintf("Saved %s\n", file);

    release(rx);
    diag_analyze_iq(file);
end

function [peakHz, peakDb] = strongestTone(x, fs)
    spectrum = abs(fft(x)) .^ 2;
    f = (0:numel(x) - 1).' * fs / numel(x);
    f(f >= fs / 2) = f(f >= fs / 2) - fs;
    usable = abs(f) > 200;
    [peak, k] = max(spectrum .* usable);
    peakDb = 10 * log10(peak / median(spectrum(usable)));
    peakHz = f(k);
end
