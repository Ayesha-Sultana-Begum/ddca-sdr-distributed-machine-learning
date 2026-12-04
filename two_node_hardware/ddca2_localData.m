function local = ddca2_localData(ds, role)
% ddca2_localData  The part of the dataset one node owns, split exactly as
% standard_CoCoA_2PC_usrp.m (lines 192-204).

    role = upper(string(role));

    if role == "A"
        localSet = 1:ds.splitPoint;
    else
        localSet = ds.splitPoint + 1:ds.m;
    end

    local = struct();
    local.role = role;
    local.localSet = localSet;
    local.ALocal = ds.A(:, localSet);
    local.yLocal = ds.y0(localSet);
    local.m = ds.m;
    local.n = ds.n;
    local.splitPoint = ds.splitPoint;
end
