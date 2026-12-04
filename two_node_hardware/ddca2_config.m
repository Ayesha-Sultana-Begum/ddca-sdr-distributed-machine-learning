function cfg = ddca2_config(role)
% ddca2_config  All settings for the two-USRP DDCA integration.
%
%   cfg = ddca2_config("A")   % Windows node (initiator)
%   cfg = ddca2_config("B")   % Kali node (responder)
%
% Radio, waveform and algorithm values are the same as
% standard_CoCoA_2PC_usrp.m. Every path is relative to this file, so the
% folder works on Windows and Linux.

    if nargin < 1 || isempty(role)
        role = "A";
    end

    role = upper(string(role));

    if role ~= "A" && role ~= "B"
        error('role must be "A" or "B".');
    end

    cfg = struct();
    cfg.role = role;

    if role == "A"
        cfg.peerRole = "B";
    else
        cfg.peerRole = "A";
    end

    %% Folders

    % Upstream DDCA repository (MIT, not included here): set the environment
    % variable DDCA_UPSTREAM_DIR, or clone it into external/ (see
    % external/README.md). The professor-provided USRP helpers
    % (usrpSendVector, usrpReceiveVector, bytesToBits, bitsToBytes) are NOT
    % public and must be placed in its 02_Cov_classification folder with
    % permission. The packet-layer folder ddca_54_error_experiment is also
    % not included in this repository.
    cfg.integrationDir = fileparts(mfilename('fullpath'));
    cfg.portfolioDir = fileparts(cfg.integrationDir);
    cfg.repoDir = string(getenv('DDCA_UPSTREAM_DIR'));
    if strlength(cfg.repoDir) == 0
        cfg.repoDir = fullfile(cfg.portfolioDir, 'external', ...
            'Distributed_Dual_Coordinate_Ascent_in_Tree_Networks');
    end
    cfg.repoDir = char(cfg.repoDir);
    cfg.professorDir = fullfile(cfg.repoDir, '02_Cov_classification');
    cfg.experimentDir = fullfile(cfg.portfolioDir, 'external', 'ddca_54_error_experiment');
    cfg.libsvmDir = fullfile(cfg.repoDir, 'libsvm-3.23', 'matlab');
    cfg.datasetFile = fullfile(cfg.repoDir, '00_Dataset', 'cov', ...
        'covtype.libsvm.binary.scale');

    cfg.dataDir = fullfile(cfg.integrationDir, 'data');
    cfg.datasetCacheFile = fullfile(cfg.dataDir, 'ddca2_covtype_A_matrix.mat');
    cfg.rfResultsDir = fullfile(cfg.integrationDir, 'results', 'rf_measurement');
    cfg.simResultsDir = fullfile(cfg.integrationDir, 'results', 'simulation');
    cfg.diagDir = fullfile(cfg.integrationDir, 'results', 'diagnostics');

    % Reference packet for diagnostics (round 1, sender A, checksum 0xFBA05972).
    cfg.wTriFile = fullfile(cfg.experimentDir, 'data', 'ddca54_wTri_actual.mat');
    cfg.referenceRound = 1;
    cfg.referenceSender = "A";

    %% Radio (same as standard_CoCoA_2PC_usrp.m; do not raise txGain
    %% without authorization)

    cfg.radioIPAddress = "192.168.10.2";   % factory-default USRP N210 address
    cfg.centerFrequency = 915e6;
    cfg.masterClockRate = 100e6;
    cfg.basebandSampleRate = 200e3;
    cfg.interpolationFactor = round(cfg.masterClockRate / cfg.basebandSampleRate);
    cfg.decimationFactor = round(cfg.masterClockRate / cfg.basebandSampleRate);
    cfg.samplesPerSymbol = 40;
    cfg.txGain = 5;
    cfg.rxGain = 12;

    % comm.SDRuReceiver defaults to 'RX2' on the N210; the antennas are on
    % TX/RX (verified 2026-10-20, rf_link_fix/tests/check_sdru_properties.m).
    cfg.receiveAntennaPort = "TX/RX";

    %% Algorithm (same as standard_CoCoA_2PC_usrp.m)

    cfg.vectorLength = 54;
    cfg.lambda = 1;
    cfg.H = 10000;
    cfg.rounds = 5;

    % local_SVM draws coordinates with randperm. Each node keeps its own
    % generator state so a retransmission never changes the result.
    cfg.rngSeed = struct('A', 101, 'B', 202);

    % false: professor's rule w = w + (wTri + peerWTri)/2, where the own
    %        update is double and the peer update arrives as float32.
    % true : both nodes round their own update to float32 as well, so
    %        both models are bit-identical (not the professor's rule).
    cfg.symmetricQuantization = false;

    %% Reliable-delivery protocol (see README.md)

    cfg.dataCopies = 3;            % copies of A's update per attempt (professor: 3)
    cfg.replyCopies = 5;           % copies of B's reply (longer window for A to catch)
    cfg.finCopies = 6;             % copies of the final FIN packet
    cfg.copyDelay = 0.5;           % s between copies (professor: 0.5)
    cfg.txDrainSeconds = 0.6;      % s before release so the last copy is not cut off
    cfg.radioSettleSeconds = 0.5;  % s after creating a radio object (professor: 0.5)
    cfg.radioSwitchDelay = 1.5;    % s between TX and RX phases (professor: 1.5)
    cfg.replyTimeout = 25;         % s A listens for B's reply per attempt
    cfg.maxAttempts = 6;           % A's attempts per round before stopping safely
    cfg.responderIdleTimeout = 240; % s B waits for any packet before stopping safely

    %% Receiver preprocessing (usrpReceiveVector itself is unchanged)

    % "auto": estimate CFO per capture by squaring (DBPSK -> tone at 2*CFO)
    %         and remove it when the tone is clear. "off": no correction.
    %         A number: fixed correction in Hz.
    cfg.cfoCorrection = "auto";
    cfg.cfoMaxAbsHz = 10e3;
    cfg.cfoMinStrengthDb = 18;     % noise alone scores ~12 dB, packets >= 20 dB

    % Each 1 s capture is joined to the last part of the previous one so a
    % packet that straddles two captures is still decoded.
    cfg.captureOverlapSamples = 80000;

    %% Controlled impairment (Task 6; off by default)

    % Complex AWGN added in software to every received capture, in dBFS.
    % -Inf = off. This does not change any transmitted power.
    cfg.addedNoiseDbFs = -Inf;
    cfg.impairmentSeed = 6;

    %% Diagnostics

    cfg.toneOffsetHz = 20e3;
    cfg.toneAmplitude = 0.5;

    % Known occupied frequencies for the receive-only check
    % (local FM stations, LTE downlinks, then the link frequency; replace
    % with stations that are on air at your site).
    cfg.ambientFrequencies = [89.3e6 93.1e6 98.7e6 102.7e6 106.7e6 ...
        739e6 751e6 881.5e6 915e6];
end
