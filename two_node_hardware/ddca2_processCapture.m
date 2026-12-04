function [packet, row] = ddca2_processCapture(cfg, samples, overflow, ...
    expectedSender, acceptRounds)
% ddca2_processCapture  Decodes one capture with the professor's
% UNMODIFIED usrpReceiveVector and records why it failed if it did.
%
% Used identically by the hardware receiver (ddca2_radioListen) and the
% offline simulation (ddca2_simulateTwoNodes).
%
% Steps:
%   1. Optional controlled impairment: add AWGN at cfg.addedNoiseDbFs.
%   2. Optional CFO removal (cfg.cfoCorrection), see ddca2_estimateCfo.
%   3. usrpReceiveVector(fakeRx, 54, 40, r, expectedSender) for each
%      acceptable round r (sender, round, length and checksum checked
%      by the professor's code).
%   4. ddca54_diagnosticDecode on the same samples, for the stage
%      (no_sync / preamble_reject / header_reject / checksum_reject /
%      accepted) and a valid packet of a round we do not accept (stale).
%
% packet: [] or struct(sender, round, vector, score, preambleErrors)

    persistent noiseStream

    samples = double(samples(:));
    packet = [];

    %% 1. Controlled impairment (off unless cfg.addedNoiseDbFs is finite)

    if isfinite(cfg.addedNoiseDbFs)

        if isempty(noiseStream)
            noiseStream = RandStream('mt19937ar', 'Seed', cfg.impairmentSeed);
        end

        noiseVariance = 10 ^ (cfg.addedNoiseDbFs / 10);
        samples = samples + sqrt(noiseVariance / 2) * complex( ...
            randn(noiseStream, size(samples)), randn(noiseStream, size(samples)));
    end

    powerDbFs = 10 * log10(mean(abs(samples) .^ 2) + realmin);

    %% 2. Carrier-frequency offset

    [cfoEstimateHz, cfoStrengthDb] = ddca2_estimateCfo(samples, ...
        cfg.basebandSampleRate, cfg.cfoMaxAbsHz);

    if isnumeric(cfg.cfoCorrection)
        appliedCfoHz = cfg.cfoCorrection;
    elseif cfg.cfoCorrection == "auto" && cfoStrengthDb >= cfg.cfoMinStrengthDb
        appliedCfoHz = cfoEstimateHz;
    else
        appliedCfoHz = 0;
    end

    if appliedCfoHz ~= 0
        n = (0:numel(samples) - 1).';
        samples = samples .* exp(-1j * 2 * pi * appliedCfoHz * n / cfg.basebandSampleRate);
    end

    %% 3. Professor's receiver

    for r = acceptRounds(:).'

        fakeRx = ddca54_FakeRx(samples, cfg.masterClockRate, ...
            cfg.decimationFactor, overflow);

        [vectorData, info] = usrpReceiveVector(fakeRx, cfg.vectorLength, ...
            cfg.samplesPerSymbol, r, expectedSender);

        release(fakeRx);

        if ~isempty(vectorData)
            packet = struct('sender', info.sender, 'round', info.round, ...
                'vector', vectorData(:), 'score', info.correlationScore, ...
                'preambleErrors', info.preambleErrors);
            break;
        end
    end

    %% 4. Diagnostics on the same samples (any round)

    result = ddca54_diagnosticDecode(samples, cfg.vectorLength, ...
        cfg.samplesPerSymbol, [], expectedSender);

    stale = isempty(packet) && result.accepted;

    if ~isempty(packet)
        decodedRound = packet.round;
    elseif isfield(result, 'decodedRound') && ~isempty(result.decodedRound)
        decodedRound = double(result.decodedRound);
    else
        decodedRound = NaN;
    end

    row = struct( ...
        'capturedAt', string(datetime('now', 'Format', 'HH:mm:ss.SSS')), ...
        'samples', numel(samples), ...
        'overflow', logical(overflow), ...
        'powerDbFs', powerDbFs, ...
        'cfoEstimateHz', cfoEstimateHz, ...
        'cfoStrengthDb', cfoStrengthDb, ...
        'cfoAppliedHz', appliedCfoHz, ...
        'stage', string(result.stage), ...
        'bestScore', result.bestScore, ...
        'checksumEvaluated', logical(result.checksumEvaluated), ...
        'checksumPassed', logical(result.checksumPassed), ...
        'accepted', ~isempty(packet), ...
        'stale', stale, ...
        'decodedRound', decodedRound, ...
        'acceptRounds', string(mat2str(acceptRounds(:).')));
end
