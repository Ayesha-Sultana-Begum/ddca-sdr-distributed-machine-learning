# Reproducibility

## 1. What can be reproduced, and with what

| Result (thesis) | Needs radios? | Needs non-public files? | Reproducible from this repository + upstream? |
|---|---|---|---|
| Three-node validation, 13 checks, gaps 0.9496 → 0.7726 (§5.9) | no | no | **yes** |
| Held-out evaluation: DDCA 62.88 %, reference SVM 76.47 % (§5.7.3) | no | no | **yes** |
| Regularization study, training accuracy (§5.8) | no | no (only its reproduction check uses an earlier saved run) | **yes** |
| Two-node protocol suite, 26 checks; simulation with 30 % loss (§4.5) | no | **yes** (advisor USRP functions, `ddca_54_error_experiment`) | only with the advisor's files |
| Hardware runs: 12 valid, 8 complete, 4 safe stops, 41 rounds (§5.2–5.6) | **yes** | **yes** | needs two N210 radios and the advisor's files; results depend on the link |
| Noise-study tables and Eb/N0 estimates (§5.5) | no | **yes** (raw hardware logs) | no; summary tables are in `results/` |
| Hardware model accuracy, n = 97,870 training subset (§5.7.1) | no | **yes** (raw hardware logs) | no; summary tables are in `results/hardware_accuracy/` |

The raw hardware logs (per-node `.mat` files and per-capture CSV files) are kept privately because they
contain local paths and user names. Their summaries are published under `results/`.

## 2. Reruns performed for this release (software only, no radio)

Run on the Kali Linux computer with MATLAB R2026a Update 4 from this repository's layout, with
`DDCA_UPSTREAM_DIR` pointing to the upstream clone (commit de581b2) and, for the two-node suite, the
advisor-provided files in place:

| Command | Result |
|---|---|
| `three_node_software`: `addpath('tests'); ddca3_runValidation` | PASS 13, FAIL 0; gaps 0.949628920772, 0.901949714978, 0.856442596315, 0.813467284444, 0.772579723515 |
| `two_node_hardware`: `addpath('tests'); ddca2_runSoftwareTests(5)` | 26 of 26 checks passed (includes the simulation checks 1–5 and S1–S6) |
| `analysis/ml_validation/scripts`: `mlv_stage_main(300)` | `V2_*`, `V3_*`, `V4_classification_table.csv` and `V4_reference_svm_cv.csv` byte-identical to the thesis results (reference SVM test accuracy 0.764666) |

No hardware experiment was repeated, and no original result file was modified.

## 3. Determinism

- Node computations use fixed seeds (A 101, B 202; three-node C 303) and are computed once per round,
  so retransmissions cannot change the result.
- The held-out split uses `rng(20261111, 'twister')` and a stratified 80/20 `cvpartition`
  (464,807 training / 116,201 test samples); the reference SVM grid uses `rng(1, 'twister')`.
- The software noise generator uses seed 6 and is restarted at the start of every noise run.
- Node A (Windows) and node B (Linux) results differ by about 1e-14 relative in node A's model because
  of platform floating-point rounding; node B's model and both α vectors were bit-identical.

## 4. Reference SVM (76.47 %)

`analysis/ml_validation/scripts/mlv_stage_main.m`: stratified 80/20 split (seed 20261111); training-only
min–max scaling (P1); `fitclinear(..., 'Learner','svm', 'Regularization','ridge', 'Solver','dual')` with a
bias term; λ chosen from 10⁻⁸ … 10⁻² by 5-fold cross-validation **on the training split only**
(best λ = 10⁻⁵, CV error 0.2383); refit on the full training split; evaluated once on the test split:
accuracy 0.764666 (88,855 of 116,201), balanced accuracy 0.7652, AUC 0.8223.
This is a different model and configuration from DDCA, and it is a software result, not a hardware result.

## 5. Known gaps

- Node A's MATLAB version and OS version were not recorded.
- The Windows code used for the later noise sessions was not archived separately; the noise-run files
  published here come from the Windows code archive of the first noise session.
- Antenna models, separation and positions were not recorded, and the link strength drifted between
  sessions, so hardware timing results are not expected to repeat exactly.
- The two computers' clocks were not synchronized; cross-node comparisons use event order only.
