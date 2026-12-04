function node = ddca3_nodeCompute(node, T)
% ddca3_nodeCompute  Local DDCA optimization of one node for round T:
% H steps of the professor's local_SVM on the node's own data, starting
% from the node's copy of the committed global model w.
% The result is held as pending until the round is committed.

    if node.committedRound ~= T - 1
        error("Node %s: computing round %d but committed round is %d.", ...
            node.role, T, node.committedRound);
    end

    previous = rng;
    rng(node.rngState);

    t0 = tic;
    [alphaTri, wTri, ~] = local_SVM(node.w, node.alpha, node.m, node.lambda, ...
        node.ALocal, node.yLocal, node.H);
    computeTime = toc(t0);

    node.rngState = rng;
    rng(previous);

    node.pending = struct('round', T, 'alphaTri', alphaTri, 'wTri', wTri, ...
        'computeTime', computeTime);
end
