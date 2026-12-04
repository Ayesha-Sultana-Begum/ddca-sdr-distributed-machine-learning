function sim = ddca3_simulateThreeNodes(cfg, ds)
% ddca3_simulateThreeNodes  Runs the three-node tree (A root, B and C
% children) for cfg.rounds rounds with software message passing.
%
% One round T:
%   1. A, B and C each run local_SVM on their own data (ddca3_nodeCompute).
%   2. B -> A  UPDATE(wTri_B)      3. C -> A  UPDATE(wTri_C)
%   4. A aggregates: w = w + (wTri_A + wTri_B + wTri_C)/3 (ddca3_rootAggregate)
%   5. A -> B and A -> C  GLOBAL(w)
%   6. B and C adopt w, commit, reply ACK(checksum of w)
%   7. A compares checksums and commits round T (ddca3_rootConfirm).
%
% Nodes only exchange messages through the network below, which rejects
% any link not in the tree (there is no B <-> C link).
%
% Timing: the three local optimizations run one after another here, so
% the parallel round time is modelled as max(compute A, B, C) plus the
% aggregation time and the measured message-handling time.

    sets = ddca3_partition(ds.m, cfg.K);
    nodes = struct();
    for k = 1:cfg.K
        role = cfg.roles(k);
        nodes.(char(role)) = ddca3_nodeInit(cfg, ds, role, sets{k});
    end

    net = struct('queues', containers.Map(), 'log', {{}}, 'commTime', 0);
    for link = cfg.links
        net.queues(char(link)) = {};
    end

    R = cfg.rounds;
    sim = struct();
    sim.cfg = cfg;
    sim.sets = sets;
    sim.w = struct('A', zeros(ds.n, R), 'B', zeros(ds.n, R), 'C', zeros(ds.n, R));
    sim.alpha = cell(cfg.K, R);
    sim.wTri = cell(cfg.K, R);
    sim.alphaTri = cell(cfg.K, R);
    sim.received = struct('B', zeros(ds.n, R), 'C', zeros(ds.n, R));  % payloads A received
    sim.synced = false(R, 1);
    sim.committed = zeros(R, 3);
    sim.computeTime = zeros(R, 3);
    sim.aggTime = zeros(R, 1);
    sim.commTime = zeros(R, 1);
    sim.roundTime = zeros(R, 1);
    sim.wallTime = zeros(R, 1);

    for T = 1:R
        tRound = tic;
        commBefore = net.commTime;

        % Step 1-2: genuine local optimization on every node
        for role = cfg.roles
            nodes.(char(role)) = ddca3_nodeCompute(nodes.(char(role)), T);
        end

        % Steps 3-4: children send their updates to A
        for child = cfg.children
            msg = ddca3_makeMessage("UPDATE", child, "A", T, nodes.(char(child)).pending.wTri);
            net = send(net, msg);
        end
        [net, updateB] = receive(net, "B->A");
        [net, updateC] = receive(net, "C->A");

        % Step 5-6: A aggregates and distributes the global model
        [nodes.A, globalMsgs, aggTime] = ddca3_rootAggregate(nodes.A, updateB, updateC, T);
        for msg = globalMsgs
            net = send(net, msg);
        end

        % Step 6-7: children adopt the model and confirm
        for child = cfg.children
            [net, globalMsg] = receive(net, "A->" + child);
            [nodes.(char(child)), ack] = ddca3_childApplyGlobal(nodes.(char(child)), globalMsg, T);
            net = send(net, ack);
        end
        [net, ackB] = receive(net, "B->A");
        [net, ackC] = receive(net, "C->A");
        [nodes.A, synced] = ddca3_rootConfirm(nodes.A, ackB, ackC, T);

        % Step 8: record the committed round
        sim.synced(T) = synced;
        sim.received.B(:, T) = updateB.payload;
        sim.received.C(:, T) = updateC.payload;
        for k = 1:cfg.K
            role = char(cfg.roles(k));
            sim.w.(role)(:, T) = nodes.(role).w;
            sim.alpha{k, T} = nodes.(role).alpha;
            sim.wTri{k, T} = nodes.(role).pending.wTri;
            sim.alphaTri{k, T} = nodes.(role).pending.alphaTri;
            sim.committed(T, k) = nodes.(role).committedRound;
            sim.computeTime(T, k) = nodes.(role).pending.computeTime;
        end
        sim.aggTime(T) = aggTime;
        sim.commTime(T) = net.commTime - commBefore;
        sim.roundTime(T) = max(sim.computeTime(T, :)) + aggTime + sim.commTime(T);
        sim.wallTime(T) = toc(tRound);

        fprintf("Round %d committed on A, B, C (models identical: %d)\n", T, synced);
    end

    for link = cfg.links
        if ~isempty(net.queues(char(link)))
            error("Undelivered messages left on link %s.", link);
        end
    end

    sim.log = vertcat(net.log{:});
    sim.elapsed = cumsum(sim.roundTime);
    sim.nodeData = struct();
    for role = cfg.roles
        sim.nodeData.(char(role)) = struct('localSet', nodes.(char(role)).localSet, ...
            'ALocalSize', size(nodes.(char(role)).ALocal));
    end
end

function net = send(net, msg)
    t0 = tic;
    link = msg.from + "->" + msg.to;
    if ~isKey(net.queues, char(link))
        error("Link %s does not exist in the tree.", link);
    end
    q = net.queues(char(link));
    q{end + 1} = msg;
    net.queues(char(link)) = q;
    net.log{end + 1, 1} = struct('round', msg.round, 'type', msg.type, ...
        'from', msg.from, 'to', msg.to, 'payloadLength', numel(msg.payload), ...
        'checksum', msg.checksum, 'modelChecksum', msg.modelChecksum);
    net.commTime = net.commTime + toc(t0);
end

function [net, msg] = receive(net, link)
    t0 = tic;
    q = net.queues(char(link));
    if isempty(q)
        error("No message waiting on link %s.", link);
    end
    msg = q{1};
    net.queues(char(link)) = q(2:end);
    net.commTime = net.commTime + toc(t0);
end
