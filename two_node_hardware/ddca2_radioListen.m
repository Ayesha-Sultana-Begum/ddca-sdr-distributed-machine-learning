function [packet, rows, stats] = ddca2_radioListen(cfg, expectedSender, listen)
% ddca2_radioListen  HARDWARE. Receives 1 s captures (same as
% usrpReceiveVector) until a valid packet from expectedSender with a
% round in listen.acceptRounds arrives, or listen.timeout seconds pass.
%
% Each capture is joined to the last cfg.captureOverlapSamples of the
% previous one (unless an overflow broke the stream), so a packet that
% straddles two captures is still decoded.
%
% packet: [] on timeout. rows: one diagnostics row per capture.

    packet = [];
    rows = {};
    stats = struct('startedAt', string(datetime('now', 'Format', 'HH:mm:ss.SSS')), ...
        'captures', 0, 'overflows', 0, 'seconds', NaN);

    timer = tic;

    rx = comm.SDRuReceiver( ...
        'Platform', 'N200/N210/USRP2', ...
        'IPAddress', cfg.radioIPAddress, ...
        'ReceiveAntennaPort', cfg.receiveAntennaPort, ...
        'CenterFrequency', cfg.centerFrequency, ...
        'Gain', cfg.rxGain, ...
        'MasterClockRate', cfg.masterClockRate, ...
        'DecimationFactor', cfg.decimationFactor, ...
        'OutputDataType', 'double', ...
        'TransportDataType', 'int16', ...
        'SamplesPerFrame', round(cfg.basebandSampleRate));

    cleanupRadio = onCleanup(@() release(rx));

    pause(cfg.radioSettleSeconds);

    carry = complex(zeros(0, 1));
    listenTimer = tic;

    while toc(listenTimer) < listen.timeout

        [samples, dataLength, overflow] = rx();

        if dataLength <= 0
            continue;
        end

        samples = samples(1:dataLength);
        stats.captures = stats.captures + 1;
        stats.overflows = stats.overflows + double(overflow);

        if overflow
            carry = complex(zeros(0, 1));
        end

        [packet, row] = ddca2_processCapture(cfg, [carry; samples], overflow, ...
            expectedSender, listen.acceptRounds);

        rows{end + 1, 1} = row; %#ok<AGROW>

        if ~isempty(packet)
            break;
        end

        keep = min(cfg.captureOverlapSamples, numel(samples));
        carry = samples(end - keep + 1:end);
    end

    stats.seconds = toc(timer);
end
