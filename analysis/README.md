# Software-only analyses

None of these opens a radio. Each writes its outputs next to its `scripts/` folder (`results/`,
`figures/`, `data/`, `logs/`), which are git-ignored; the published summaries are in `../results/`.
The scripts are the versions that produced the thesis results; only their folder paths were made
repository-relative.

| Folder | Thesis section | Run (MATLAB, from `scripts/`) | Inputs |
|---|---|---|---|
| `ml_validation/` | 4.9, 5.7.3 (held-out evaluation; reference SVM 76.47 %) | `mlv_stage_main(300)`, then `mlv_figures`, `mlv_verify` | upstream repo + dataset. Stage `mlv_stage_V0V1` also needs saved node results (`DDCA_PRIVATE_RESULTS_DIR`) |
| `regularization_study/` | 3.5.6, 4.11, 5.8 (corrected DDCA, software only) | `l02_run`; then `python3 l02_figures.py` | upstream repo + dataset + `ml_validation` split file. Its reproduction check needs an earlier saved run |
| `hardware_accuracy/` | 4.10, 5.7.1–5.7.2 (accuracy of committed hardware models, training subset n = 97,870) | `mlnc_extract_evaluate(outDir)`; then `01_crosscheck_python.py`, `02_tables_and_figures.py` | **raw hardware logs (not public)**: set `DDCA_THESIS_ARCHIVE`; provided as reference code |

Run `ml_validation` first: the other two read its split file `ml_validation/results/V2_split_indices.mat`.

Accuracy labels used in the thesis (do not mix them):
- *Hardware model accuracy* — committed hardware models, evaluated on a **training subset**.
- *Software test accuracy* — **held-out** test split (n = 116,201), software only.
- *Training accuracy, corrected-DDCA numerical study* — software only, never run on radios.
