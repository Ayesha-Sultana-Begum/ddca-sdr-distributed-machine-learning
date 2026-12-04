# external/ (contents not tracked)

Everything in this folder except this file is git-ignored. Put the dependencies here as real folders
(MATLAB resolves symbolic links, which the path checks reject), or set `DDCA_UPSTREAM_DIR`.

## 1. Upstream DDCA repository (public, MIT) — needed by everything

```bash
git clone https://github.com/michael-myung-cho/Distributed_Dual_Coordinate_Ascent_in_Tree_Networks.git
cd Distributed_Dual_Coordinate_Ascent_in_Tree_Networks
git checkout de581b2
cd 00_Dataset/cov && unzip covtype.libsvm.binary.scale.zip
sha256sum covtype.libsvm.binary.scale   # 859809c092ca933e1a8cc1cfa15e33b56cb11651e4e0a5b52b702abc315a6c0f
```

This is enough for the three-node validation, the held-out evaluation and the regularization study.

## 2. Non-public files — needed by `two_node_hardware/` only

These files are **not included** in this repository and are not covered by its license. They were
supplied privately by Prof. Myung Cho (CSUN); obtain them from him, and only with his authorization.
Do not redistribute them.

- `usrpSendVector.m`, `usrpReceiveVector.m`, `bytesToBits.m`, `bitsToBytes.m` → copy into
  `Distributed_Dual_Coordinate_Ascent_in_Tree_Networks/02_Cov_classification/`
- the folder `ddca_54_error_experiment/` → `external/ddca_54_error_experiment/`

## 3. Saved results — needed only by some analysis checks

`analysis/ml_validation` stage V0/V1 and the reproduction check of `analysis/regularization_study`
compare against saved run files that are not public; point `DDCA_PRIVATE_RESULTS_DIR` to a folder
holding them, or skip those stages. `analysis/hardware_accuracy` needs the private thesis archive
(`DDCA_THESIS_ARCHIVE`).
