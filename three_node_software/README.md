# Three-node DDCA — software validation

Software-only (no radios) three-node DDCA on Covtype. Node A is the root and a learning worker; B and C are
learning workers connected only to A.

```
        A  (root + worker, rows 1-193669)
       / \
      B   C   (rows 193670-387338, rows 387339-581008)
```

> **Software only.** Node-to-node transfers are MATLAB messages, not radio packets. Three-node
> hardware (SDR) integration has not been done yet.

The upstream (MIT) DDCA files are used unchanged and are **not** copied here:
`02_Cov_classification/local_SVM.m` (local optimizer) and `standard_CoCoA.m` (used only as the
reference in test T03). Test T13 reads the saved two-node simulation CSV in
`../results/two_node_simulation/`. The four advisor-provided USRP helpers are **not** needed.

## Run

1. Get the upstream repository (see `../external/README.md`) and unzip its Covtype file
   (`00_Dataset/cov/covtype.libsvm.binary.scale.zip`) in place.
2. From the repository root:

```
cd three_node_software
matlab -batch "addpath('tests'); ddca3_runValidation"
```

If the upstream clone is elsewhere, set `DDCA_UPSTREAM_DIR` to its folder first. The first run
parses the dataset (1–2 min) and caches it in `data/` (git-ignored, ~51 MB). Each run writes a new
folder `results/VALIDATION_<time>/` (git-ignored) containing `tests.csv` (PASS/FAIL), `rounds.csv`
(gap, timing), `messages.csv`, `convergence.png/.fig`, `result.mat` and `log.txt`. The validated
run published with this repository is in `../results/three_node_software/`.

## One round

| Step | What happens | File |
|---|---|---|
| 1 | A, B, C each run `local_SVM` (H = 10000) on their own rows from the same w | `ddca3_nodeCompute` |
| 2 | B → A and C → A: `UPDATE` with wTri (54 values, checksum) | `ddca3_makeMessage` |
| 3 | A: `w = w + (wTri_A + wTri_B + wTri_C)/3`, `alpha_A += alphaTri_A` | `ddca3_rootAggregate` |
| 4 | A → B and A → C: `GLOBAL` with the new w | |
| 5 | B, C adopt w, `alpha_k += alphaTri_k`, reply `ACK` with the checksum of w | `ddca3_childApplyGlobal` |
| 6 | A commits the round only if both checksums equal its own | `ddca3_rootConfirm` |

The software network (`ddca3_simulateThreeNodes`) only has links B→A, C→A, A→B, A→C.

## Math notes

- The update rule is the professor's (`standard_CoCoA.m` lines 47 and 85, with K = 3): alpha takes the full
  local increment, w takes 1/K of the summed increments. It follows that **w = A·alpha / K** exactly
  (checked in T11), while the CoCoA paper (β = 1) keeps w = A·alpha. This is unchanged from the professor's code
  and the two-node system.
- The reported gap uses the professor's `P` and `D` (`standard_CoCoA.m` lines 34–35). It is a valid duality gap:
  `local_SVM` keeps every alpha in [0, 1/m], so P(w) ≥ D(alpha) for any w. The part caused by w ≠ A·alpha is
  (1/2)·||w − A·alpha||², reported as `mismatchTerm` (about 1e-16 here).
- `rounds.csv` also has `gapTwoNodeFormula`, the primal used by `combine_results.m` / the two-node results
  (hinge on λ·m·A'w). It is not the dual pair of `D`; it is only there for comparison with two-node numbers.
- `local_SVM`'s step uses λ⁴ and adds `A_i·Δα` to w; both are exact only for λ = 1, the value used everywhere.

## Not yet included

RF transport, float32 payloads (the RF packet format), packet loss and retransmission.
