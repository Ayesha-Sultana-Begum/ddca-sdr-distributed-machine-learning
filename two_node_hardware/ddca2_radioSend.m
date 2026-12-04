function stats = ddca2_radioSend(cfg, transmit)
% ddca2_radioSend  HARDWARE. Sends transmit.copies copies of one packet
% with the professor's UNMODIFIED usrpSendVector, then releases the radio.
%
% Same object settings and pacing as createTransmitter /
% transmitPacketCopies in standard_CoCoA_2PC_usrp.m, plus one change: a
% short pause (cfg.txDrainSeconds) before release, so the last copy is
% not cut off while it is still leaving the radio.

    stats = struct('startedAt', string(datetime('now', 'Format', 'HH:mm:ss.SSS')), ...
        'copies', 0, 'underruns', 0, 'seconds', NaN);

    timer = tic;

    tx = comm.SDRuTransmitter( ...
        'Platform', 'N200/N210/USRP2', ...
        'IPAddress', cfg.radioIPAddress, ...
        'CenterFrequency', cfg.centerFrequency, ...
        'Gain', cfg.txGain, ...
        'MasterClockRate', cfg.masterClockRate, ...
        'InterpolationFactor', cfg.interpolationFactor, ...
        'TransportDataType', 'int16');

    cleanupRadio = onCleanup(@() release(tx));

    pause(cfg.radioSettleSeconds);

    for copyIndex = 1:transmit.copies

        underrun = usrpSendVector(tx, transmit.vector, cfg.samplesPerSymbol, ...
            transmit.round, transmit.sender);

        stats.copies = copyIndex;
        stats.underruns = stats.underruns + double(underrun);

        if copyIndex < transmit.copies
            pause(cfg.copyDelay);
        end
    end

    pause(cfg.txDrainSeconds);

    stats.seconds = toc(timer);
end
