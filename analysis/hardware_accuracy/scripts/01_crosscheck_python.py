"""Independent cross-check of mlnc_extract_evaluate.m (READ-ONLY on all inputs).

It rebuilds the data from the raw LIBSVM file rather than the MATLAB cache:
- label 2 -> -1, other labels -> +1;
- each feature row is scaled to unit norm;
- the last 4 rows are dropped.
These are the same steps as ddca2_loadDataset.m.

It reads w and alpha for each committed round directly from the hardware result MAT files (scipy), recomputes:
- the accuracy on the three evaluation sets;
- the reported duality gap.
It then compares them with data/per_round_hardware_models.csv.

It also checks the 11-11 V1 value: the 10-23 hardware model at round 5 scored 0.628567937102415 on all 581,008 examples.

Usage: /usr/bin/python3 -I 01_crosscheck_python.py
"""
import csv, os, sys
import numpy as np
import scipy.io as sio

O = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PUBLIC = os.path.dirname(os.path.dirname(O))
REPO = os.environ.get("DDCA_UPSTREAM_DIR") or os.path.join(PUBLIC, "external", "Distributed_Dual_Coordinate_Ascent_in_Tree_Networks")
RAW = REPO + "/00_Dataset/cov/covtype.libsvm.binary.scale"
SPLIT = os.path.join(PUBLIC, "analysis", "ml_validation", "results", "V2_split_indices.mat")
V1 = 0.628567937102415

# ---- raw data ----
labels, X = [], []
with open(RAW) as f:
    for line in f:
        if not line.strip():
            continue
        parts = line.split()
        labels.append(float(parts[0]))
        row = np.zeros(54)
        for p in parts[1:]:
            j, v = p.split(":")
            row[int(j) - 1] = float(v)
        X.append(row)
X = np.array(X); labels = np.array(labels)
print("raw rows", X.shape, "label values", np.unique(labels))
y = np.where(labels == 2, -1.0, 1.0)
nrm = np.linalg.norm(X, axis=1)
X[nrm > 0] /= nrm[nrm > 0, None]
X, y = X[:-4], y[:-4]
m = X.shape[0]; lam = 1.0
assert m == 581008
te = sio.loadmat(SPLIT)["te"].ravel().astype(bool)

# A = y_i x_i / (lambda m) as columns; work with rows here
def gap(w, alpha):
    Aw = (X @ w) * y / (lam * m)           # (A' w)_i
    P = lam / 2 * w @ w + np.mean(np.maximum(0, 1 - lam * m * Aw))
    Aa = X.T @ (alpha * y) / (lam * m)       # A alpha
    D = alpha.sum() - 1 / (2 * lam) * Aa @ Aa
    return P - D

def acc(w, mask):
    s = X[mask] @ w
    p = np.where(s >= 0, 1.0, -1.0)        # sign with 0 -> +1, as in the 11-11 evaluation
    if np.all(s == 0):
        p[:] = 1.0
    return np.mean(p == y[mask])

runs = list(csv.DictReader(open(O + "/inputs/run_list_all_valid_hardware_runs.csv")))
hist = {}
visited = np.zeros(m, bool)
for r in runs:
    hA = sio.loadmat(os.path.join(r["dirA"], r["prefixA"] + "_result.mat"), squeeze_me=True, struct_as_record=False)["nodeResult"].history
    hB = sio.loadmat(os.path.join(r["dirB"], r["prefixB"] + "_result.mat"), squeeze_me=True, struct_as_record=False)["nodeResult"].history
    rA = np.atleast_1d(hA.round); rB = np.atleast_1d(hB.round)
    k = min(rA.size, rB.size)
    W, AL = [], []
    wA = np.atleast_2d(hA.w)
    if wA.shape[0] != 54 and k > 0:
        wA = wA.T
    aA = np.atleast_1d(hA.alpha) if k > 0 else []
    aB = np.atleast_1d(hB.alpha) if k > 0 else []
    for j in range(k):
        W.append(wA[:, j] if k > 1 else wA.ravel())
        a = np.concatenate([np.asarray(aA[j].todense()).ravel(), np.asarray(aB[j].todense()).ravel()])
        AL.append(a); visited |= a > 0
    hist[r["runId"]] = (W, AL)

unused = te & ~visited
sets = {"UNUSED_TEST": unused, "TEST_SPLIT": te, "ALL": np.ones(m, bool)}
print("UNUSED_TEST", unused.sum(), "visited", visited.sum())

mat = {(r["runId"], int(r["round"])): r for r in csv.DictReader(open(O + "/data/per_round_hardware_models.csv"))}
out = []; worst = {"acc": 0.0, "gap": 0.0}
for rid, (W, AL) in hist.items():
    for j in range(len(W) + 1):
        w = np.zeros(54) if j == 0 else W[j - 1]
        row = {"runId": rid, "round": j}
        for name, msk in sets.items():
            a = acc(w, msk)
            d = abs(a - float(mat[(rid, j)]["acc_" + name]))
            worst["acc"] = max(worst["acc"], d)
            row["py_acc_" + name] = a; row["absDiff_acc_" + name] = d
        if j > 0:
            g = gap(w, AL[j - 1]); dg = abs(g - float(mat[(rid, j)]["reportedDualityGap"]))
            worst["gap"] = max(worst["gap"], dg)
            row["py_gap"] = g; row["absDiff_gap"] = dg
        out.append(row)

keys = sorted({k for r in out for k in r}, key=lambda k: (k not in ("runId", "round"), k))
with open(O + "/data/crosscheck_python_vs_matlab.csv", "w", newline="") as f:
    wtr = csv.DictWriter(f, fieldnames=keys); wtr.writeheader(); wtr.writerows(out)

v1 = acc(hist["baseline"][0][4], sets["ALL"])
print("V1 reproduction: %.15f vs 11-11 value %.15f, diff %.2e" % (v1, V1, abs(v1 - V1)))
print("max |accuracy difference| Python vs MATLAB: %.3e" % worst["acc"])
print("max |gap difference| Python vs MATLAB: %.3e" % worst["gap"])
ok = abs(v1 - V1) < 1e-12 and worst["acc"] < 1e-12 and worst["gap"] < 1e-9
print("CROSSCHECK", "PASS" if ok else "FAIL")
sys.exit(0 if ok else 1)
