function s = ddca2_noiseSummary(folder)
% ddca2_noiseSummary  Reads node A's logs in one run folder and prints the
% communication metrics for the noise study. No radio.
%
%   s = ddca2_noiseSummary("results/noise_experiments/N01_A-12dBFS")
%   s = ddca2_noiseSummary("results/rf_measurement")   % baseline, for comparison
%
% Packet failures are counted from node A's captures. A "no_sync" capture
% may simply contain no packet (gaps between copies), so it is reported
% separately and is NOT counted as a packet failure.

    folder = char(folder);
    f = dir(fullfile(folder, 'RF_nodeA_*_result.mat'));
    if isempty(f)
        error("No RF_nodeA_*_result.mat in %s", folder);
    end
    f = f(end);
    prefix = fullfile(folder, extractBefore(string(f.name), "_result.mat"));

    r = load(fullfile(folder, f.name), 'nodeResult');
    r = r.nodeResult;
    C = readtable(prefix + "_captures.csv", 'TextType', 'string');

    s = struct();
    s.file = string(f.name);
    s.addedNoiseDbFsA = r.cfg.addedNoiseDbFs;
    s.status = string(r.status);
    s.committedRounds = r.committedRound;
    s.updateTransmissions = r.counters.updateTransmissions;
    s.retransmissions = r.counters.retransmissions;
    s.timeouts = r.counters.timeouts;
    s.totalCommTime_s = sum(r.history.commTime);
    s.meanCommTimePerRound_s = mean(r.history.commTime);
    s.captures = height(C);
    s.accepted = sum(C.accepted);
    s.checksumRejects = sum(C.stage == "checksum_reject");
    s.headerOrPreambleRejects = sum(ismember(C.stage, ["header_reject", "preamble_reject", "truncated"]));
    s.noSyncCaptures = sum(C.stage == "no_sync");
    s.packetFailures = s.checksumRejects + s.headerOrPreambleRejects;
    s.overflows = sum(C.overflow);

    fprintf("\n%s  (node A, added RX noise %g dBFS)\n", s.file, s.addedNoiseDbFsA);
    disp(s);
end
