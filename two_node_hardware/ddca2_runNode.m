function state = ddca2_runNode(role, rounds, mode, overrides)
% ddca2_runNode  HARDWARE. Runs one node of two-PC DDCA/CoCoA over the
% N210 radios with reliable delivery (see ddca2_nodeStep for the protocol).
%
%   Kali (B), start first :  ddca2_runNode("B", 5)
%   Windows (A), then     :  ddca2_runNode("A", 5)
%
%   Continue after a stop, or extend to more rounds (both nodes):
%       ddca2_runNode("B", 20, "resume")   then   ddca2_runNode("A", 20, "resume")
%
% Both nodes must use the same number of rounds. Ctrl+C is safe: the
% radio is released and the state and logs are saved.
%
% Output (results/rf_measurement/):
%   ddca2_state_<role>.mat              current state, used by "resume"
%   RF_node<role>_<time>_rounds.csv     one row per committed round
%   RF_node<role>_<time>_events.csv     one row per transmit / listen phase
%   RF_node<role>_<time>_captures.csv   one row per 1 s capture
%   RF_node<role>_<time>_result.mat     everything, for ddca2_combineResults
%
% Optional 4th argument (added 2026-10-23 for the noise study): a struct
% of cfg fields to override, e.g. from ddca2_noiseConfig. Without it the
% behaviour is exactly the 2026-10-23 baseline. Use ddca2_runNoiseNode.

    if nargin < 4 || isempty(overrides)
        overrides = struct();
    end

    if nargin < 2 || isempty(rounds)
        rounds = [];
    end

    if nargin < 3 || isempty(mode)
        mode = "new";
    end

    mode = lower(string(mode));
    cfg = ddca2_config(role);

    if ~isempty(rounds)
        cfg.rounds = rounds;
    end

    for name = string(fieldnames(overrides)).'
        if ~isfield(cfg, name)
            error("Unknown cfg field in overrides: %s", name);
        end
        cfg.(name) = overrides.(name);
    end

    ddca2_addPaths(cfg);

    stateFile = fullfile(cfg.rfResultsDir, "ddca2_state_" + cfg.role + ".mat");
    stamp = string(datetime('now', 'Format', 'yyyyMMdd_HHmmss'));
    prefix = fullfile(cfg.rfResultsDir, "RF_node" + cfg.role + "_" + stamp);

    %% Data and state

    ds = ddca2_loadDataset(cfg);
    local = ddca2_localData(ds, cfg.role);
    ds = []; %#ok<NASGU>

    switch mode
        case "new"
            if isfile(stateFile)
                movefile(stateFile, fullfile(cfg.rfResultsDir, ...
                    "ddca2_state_" + cfg.role + "_old_" + stamp + ".mat"));
            end
            state = ddca2_nodeInit(cfg, local);

        case "resume"
            if ~isfile(stateFile)
                error("No saved state %s. Start with mode ""new"".", stateFile);
            end
            loaded = load(stateFile, 'state');
            state = loaded.state;
            state.status = "running";
            state.rounds = cfg.rounds;

            if cfg.role == "A"
                state.pending.attempts = 0;   % fresh retry budget
            end

        otherwise
            error('mode must be "new" or "resume".');
    end

    fprintf("=============================================\n");
    fprintf("Two-USRP DDCA node %s (%s), peer %s\n", cfg.role, mode, cfg.peerRole);
    fprintf("Rounds              : %d (committed so far: %d, tentative: %d)\n", ...
        state.rounds, state.committedRound, state.pending.round);
    fprintf("Local observations  : %d of %d\n", numel(local.localSet), local.m);
    fprintf("Radio               : %s, %.3f MHz, %.0f S/s, sps %d, TX %g dB, RX %g dB\n", ...
        cfg.radioIPAddress, cfg.centerFrequency / 1e6, ...
        cfg.masterClockRate / cfg.interpolationFactor, cfg.samplesPerSymbol, ...
        cfg.txGain, cfg.rxGain);
    fprintf("CFO correction      : %s\n", string(cfg.cfoCorrection));
    fprintf("Added RX noise      : %g dBFS (software AWGN on received I/Q; -Inf = off)\n", ...
        cfg.addedNoiseDbFs);
    fprintf("Results folder      : %s\n", cfg.rfResultsDir);
    fprintf("=============================================\n");

    if cfg.role == "A"
        fprintf("Node B must already be waiting. Starting in 5 s...\n");
        pause(5);
    end

    %% Logs

    eventRows = {};
    captureRows = {};
    roundStats = containers.Map('KeyType', 'double', 'ValueType', 'any');
    logsWritten = false;

    %% Main loop

    event = struct('type', "start");

    % Logs are written explicitly at normal end and on error (an onCleanup
    % nested function cannot read this workspace at exit in R2026a). After
    % Ctrl+C only the state file is current; it is saved after every step,
    % so "resume" always works.
    try

    while true

        roundInProgress = state.committedRound + 1;
        [state, out] = ddca2_nodeStep(state, event, local);
        save(stateFile, 'state');

        fprintf("[%s] %s\n", string(datetime('now', 'Format', 'HH:mm:ss')), out.message);

        if ~isempty(out.transmit)
            sendStats = ddca2_radioSend(cfg, out.transmit);
            addEvent("transmit", out.transmit.kind, out.transmit.round, ...
                sendStats.copies, sendStats.underruns, 0, 0, "", sendStats.seconds);
            addRoundStat(roundInProgress, 'underruns', sendStats.underruns);
            addRoundStat(roundInProgress, 'txPhases', 1);
        end

        if out.status ~= "running"
            break;
        end

        pause(cfg.radioSwitchDelay);

        [packet, rows, listenStats] = ddca2_radioListen(cfg, cfg.peerRole, out.listen);
        captureRows = [captureRows; rows]; %#ok<AGROW>
        accountCaptures(state.committedRound + 1, rows);

        if isempty(packet)
            event = struct('type', "timeout");
            resultText = "timeout";
        else
            event = struct('type', "packet", 'sender', packet.sender, ...
                'round', packet.round, 'vector', packet.vector);
            resultText = sprintf("received %s(%d)", packet.sender, packet.round);
        end

        addEvent("listen", "", NaN, 0, 0, listenStats.captures, ...
            listenStats.overflows, string(resultText), listenStats.seconds);
        fprintf("[%s] listen: %s after %d captures\n", ...
            string(datetime('now', 'Format', 'HH:mm:ss')), resultText, listenStats.captures);

        pause(cfg.radioSwitchDelay);
    end

    catch runError
        writeOutputs();
        rethrow(runError);
    end

    fprintf("=============================================\n");
    fprintf("Node %s finished: %s\n%s\n", cfg.role, state.status, state.message);
    fprintf("Committed rounds: %d of %d\n", state.committedRound, state.rounds);
    writeOutputs();

    %% Nested helpers

    function addEvent(phase, kind, roundNumber, copies, underruns, captures, ...
            overflows, resultLabel, secondsTaken)
        eventRows{end + 1, 1} = struct( ...
            'time', string(datetime('now', 'Format', 'HH:mm:ss.SSS')), ...
            'phase', string(phase), 'kind', string(kind), 'round', roundNumber, ...
            'copies', copies, 'underruns', underruns, 'captures', captures, ...
            'overflows', overflows, 'result', string(resultLabel), ...
            'seconds', secondsTaken, 'committedRound', state.committedRound);
    end

    function addRoundStat(roundNumber, name, value)
        if ~isKey(roundStats, roundNumber)
            roundStats(roundNumber) = emptyRoundStat();
        end
        s = roundStats(roundNumber);
        s.(name) = s.(name) + value;
        roundStats(roundNumber) = s;
    end

    function accountCaptures(roundNumber, rows)
        for k = 1:numel(rows)
            r = rows{k};
            addRoundStat(roundNumber, 'captures', 1);
            addRoundStat(roundNumber, 'overflows', double(r.overflow));
            addRoundStat(roundNumber, 'checksumRejects', double(r.stage == "checksum_reject"));
            addRoundStat(roundNumber, 'syncOrHeaderFailures', double(ismember(r.stage, ...
                ["no_sync", "truncated", "preamble_reject", "header_reject"])));
            addRoundStat(roundNumber, 'stalePackets', double(r.stale));
        end
    end

    function writeOutputs()
        if logsWritten
            return;
        end
        logsWritten = true;

        try
            save(stateFile, 'state');

            if ~isempty(eventRows)
                writetable(struct2table(vertcat(eventRows{:})), prefix + "_events.csv");
            end

            if ~isempty(captureRows)
                writetable(struct2table(vertcat(captureRows{:})), prefix + "_captures.csv");
            end

            roundTable = buildRoundTable();

            if height(roundTable) > 0
                writetable(roundTable, prefix + "_rounds.csv");
            end

            nodeResult = struct();
            nodeResult.dataSource = "RF_MEASUREMENT";
            nodeResult.role = cfg.role;
            nodeResult.splitPoint = local.splitPoint;
            nodeResult.m = local.m;
            nodeResult.n = local.n;
            nodeResult.lambda = cfg.lambda;
            nodeResult.history = state.history;
            nodeResult.counters = state.counters;
            nodeResult.status = state.status;
            nodeResult.message = state.message;
            nodeResult.committedRound = state.committedRound;
            nodeResult.tentativeRound = state.pending.round;
            nodeResult.roundTable = roundTable;
            nodeResult.cfg = cfg;
            save(prefix + "_result.mat", 'nodeResult');

            fprintf("Saved %s_*.csv / _result.mat\n", prefix);
        catch saveError
            fprintf(2, "Saving logs failed: %s\n", saveError.message);
        end
    end

    function roundTable = buildRoundTable()
        h = state.history;
        count = numel(h.round);
        names = fieldnames(emptyRoundStat());
        stats = zeros(count, numel(names));

        for k = 1:count
            if isKey(roundStats, h.round(k))
                s = roundStats(h.round(k));
            else
                s = emptyRoundStat();
            end
            for j = 1:numel(names)
                stats(k, j) = s.(names{j});
            end
        end

        roundTable = table(repmat("RF_MEASUREMENT", count, 1), ...
            repmat(cfg.role, count, 1), h.round, h.committedAt, h.computeTime, ...
            h.commTime, h.attempts, h.ownNorm, h.peerNorm, vecnorm(h.w).', ...
            'VariableNames', {'dataSource', 'role', 'round', 'committedAt', ...
            'computeTimeSec', 'commTimeSec', 'attempts', 'ownUpdateNorm', ...
            'peerUpdateNorm', 'modelNorm'});

        roundTable = [roundTable, array2table(stats, 'VariableNames', names)];
    end
end

function s = emptyRoundStat()
    s = struct('txPhases', 0, 'underruns', 0, 'captures', 0, 'overflows', 0, ...
        'checksumRejects', 0, 'syncOrHeaderFailures', 0, 'stalePackets', 0);
end
