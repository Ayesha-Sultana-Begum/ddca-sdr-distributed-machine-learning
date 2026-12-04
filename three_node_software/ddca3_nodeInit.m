function node = ddca3_nodeInit(cfg, ds, role, localSet)
% ddca3_nodeInit  Round-0 state of one node (w = 0, alpha = 0).
%
% A node holds only its own data block (ALocal, yLocal). It never sees the
% other nodes' data, alpha or random generator.

    role = string(role);

    node = struct();
    node.role = role;
    node.isRoot = (role == cfg.root);
    node.localSet = localSet;
    node.ALocal = ds.A(:, localSet);
    node.yLocal = ds.y0(localSet, 1);
    node.m = ds.m;              % global m: local_SVM's step uses it
    node.n = ds.n;
    node.lambda = cfg.lambda;
    node.H = cfg.H;
    node.K = cfg.K;

    node.w = zeros(ds.n, 1);
    node.alpha = zeros(numel(localSet), 1);
    node.committedRound = 0;

    previous = rng;
    rng(cfg.rngSeed.(char(role)), 'twister');
    node.rngState = rng;
    rng(previous);

    node.pending = struct('round', 0, 'alphaTri', [], 'wTri', [], 'computeTime', 0);
end
