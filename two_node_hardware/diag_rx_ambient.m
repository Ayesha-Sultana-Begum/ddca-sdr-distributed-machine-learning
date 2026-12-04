function results = diag_rx_ambient(rxGain, frequencies)
% diag_rx_ambient  HARDWARE, RECEIVE ONLY (nothing is transmitted).
%
% Question answered: does this PC's N210 receive path hear real signals?
% It tunes to frequencies that are always occupied (FM broadcast, LTE
% downlink) and to 915 MHz, and prints the received power and the
% strongest spectral peak above the median for each.
%
%   diag_rx_ambient          % RX gain 12 dB (same as the training script)
%   diag_rx_ambient(25)      % more receive gain (receive gain only; no emission)
%
% Interpretation:
%   FM rows tens of dB above the 915 MHz row, clear peaks  -> RX path works
%   all rows within a few dB, no peaks                     -> this RX path
%       hears nothing: the receive port used by MATLAB has no antenna,
%       or a cable/daughterboard fault. Fix this before any link test.
%
% Output: results/diagnostics/DIAG_rx_ambient_<time>.csv

    cfg = ddca2_config("A");

    if nargin < 1 || isempty(rxGain)
        rxGain = cfg.rxGain;
    end

    if nargin < 2 || isempty(frequencies)
        frequencies = cfg.ambientFrequencies;
    end

    if ~isfolder(cfg.diagDir)
        mkdir(cfg.diagDir);
    end

    fs = cfg.masterClockRate / cfg.decimationFactor;
    frameLength = round(0.2 * fs);
    count = numel(frequencies);

    powerDbFs = NaN(count, 1);
    peakOverMedianDb = NaN(count, 1);
    peakOffsetHz = NaN(count, 1);
    overflows = zeros(count, 1);

    fprintf("RECEIVE-ONLY scan, RX gain %.1f dB, %.0f S/s\n", rxGain, fs);
    fprintf("%12s %12s %16s %14s\n", "MHz", "power dBFS", "peak/median dB", "peak at kHz");

    for k = 1:count

        rx = comm.SDRuReceiver( ...
            'Platform', 'N200/N210/USRP2', ...
            'IPAddress', cfg.radioIPAddress, ...
            'ReceiveAntennaPort', cfg.receiveAntennaPort, ...
            'CenterFrequency', frequencies(k), ...
            'Gain', rxGain, ...
            'MasterClockRate', cfg.masterClockRate, ...
            'DecimationFactor', cfg.decimationFactor, ...
            'OutputDataType', 'double', ...
            'TransportDataType', 'int16', ...
            'SamplesPerFrame', frameLength);

        try
            if k == 1
                disp(info(rx));
                fprintf("ReceiveAntennaPort: %s\n", string(rx.ReceiveAntennaPort));
            end

            % Discard frames while the LO settles after tuning.
            for discard = 1:3
                rx();
            end

            [x, len, overflow] = rx();
            x = x(1:len);
            overflows(k) = double(overflow);
        catch radioError
            release(rx);
            rethrow(radioError);
        end

        release(rx);

        powerDbFs(k) = 10 * log10(mean(abs(x) .^ 2) + realmin);
        [peakOverMedianDb(k), peakOffsetHz(k)] = spectralPeak(x, fs);

        fprintf("%12.3f %12.1f %16.1f %14.1f\n", frequencies(k) / 1e6, ...
            powerDbFs(k), peakOverMedianDb(k), peakOffsetHz(k) / 1e3);
    end

    linkRow = find(frequencies == cfg.centerFrequency, 1);
    others = setdiff(1:count, linkRow);

    if ~isempty(linkRow) && ~isempty(others)
        bestMargin = max(powerDbFs(others)) - powerDbFs(linkRow);
        bestPeak = max(peakOverMedianDb(others));

        fprintf("\nStrongest occupied channel is %.1f dB above 915 MHz; " + ...
            "best peak %.1f dB above median.\n", bestMargin, bestPeak);

        if bestMargin >= 10 || bestPeak >= 20
            fprintf("VERDICT: this receive path HEARS real signals.\n");
        else
            fprintf("VERDICT: this receive path hears NO known signal. " + ...
                "Check which port MATLAB receives on (UBX default: RX2) " + ...
                "and that an antenna is on it.\n");
        end
    end

    results = table(repmat("RF_DIAGNOSTIC_RX_ONLY", count, 1), ...
        frequencies(:), repmat(rxGain, count, 1), powerDbFs, ...
        peakOverMedianDb, peakOffsetHz, overflows, ...
        'VariableNames', {'dataSource', 'centerFrequencyHz', 'rxGainDb', ...
        'powerDbFs', 'peakOverMedianDb', 'peakOffsetHz', 'overflow'});

    file = fullfile(cfg.diagDir, "DIAG_rx_ambient_" + ...
        string(datetime('now', 'Format', 'yyyyMMdd_HHmmss')) + ".csv");
    writetable(results, file);
    fprintf("Saved %s\n", file);
end

function [peakDb, peakHz] = spectralPeak(x, fs)
% Averaged Hann-window periodogram; DC bins skipped.

    nfft = 1024;
    segments = floor(numel(x) / nfft);
    window = 0.5 - 0.5 * cos(2 * pi * (0:nfft - 1).' / nfft);
    blocks = reshape(x(1:segments * nfft), nfft, segments) .* window;

    spectrum = fftshift(mean(abs(fft(blocks)) .^ 2, 2));
    f = (-nfft / 2:nfft / 2 - 1).' * fs / nfft;

    usable = abs(f) > 3 * fs / nfft;
    [peak, k] = max(spectrum .* usable);

    peakDb = 10 * log10(peak / median(spectrum(usable)));
    peakHz = f(k);
end
