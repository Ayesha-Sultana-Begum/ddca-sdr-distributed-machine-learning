# Software set-up

## 1. Required software

| Component | Needed for | Verified version |
|---|---|---|
| MATLAB | all code | R2026a Update 4 (26.1.0.3312084) on node B; node A not recorded |
| Communications Toolbox | hardware runs, two-node simulation | 26.1 (node B) |
| Communications Toolbox Support Package for USRP Radio | hardware runs (`comm.SDRuTransmitter`, `comm.SDRuReceiver`, `findsdru`) | 26.1.3 (node B) |
| Statistics and Machine Learning Toolbox | `analysis/` only | 26.1 (node B) |
| Python 3 with numpy, scipy, matplotlib | optional cross-check / figure scripts | not recorded |

Operating systems: Windows (node A) and Kali Linux (node B); versions not recorded. All offline
analysis was run on Linux with `matlab -batch`.

## 2. Folder layout

```
ddca-sdr-distributed-machine-learning/
  two_node_hardware/          <- start MATLAB here for two-node work
  three_node_software/        <- start MATLAB here for the three-node validation
  analysis/<study>/scripts/   <- start MATLAB here for an analysis
  external/
    Distributed_Dual_Coordinate_Ascent_in_Tree_Networks/   (upstream, commit de581b2)
      00_Dataset/cov/covtype.libsvm.binary.scale           (decompressed)
      02_Cov_classification/local_SVM.m, standard_CoCoA.m, ...
      02_Cov_classification/usrpSendVector.m, usrpReceiveVector.m,
                            bytesToBits.m, bitsToBytes.m   (advisor-provided, NOT public)
      libsvm-3.23/matlab/
    ddca_54_error_experiment/                              (NOT public, advisor permission)
```

Instead of `external/Distributed_...`, an existing clone can be used by setting
`DDCA_UPSTREAM_DIR` before MATLAB starts (`export DDCA_UPSTREAM_DIR=/path/to/clone` on Linux,
`setx DDCA_UPSTREAM_DIR C:\path\to\clone` on Windows, then restart MATLAB). Do not use symbolic
links: MATLAB resolves them, and the path guard in `ddca2_addPaths` / `ddca3_addPaths` then reports
that `local_SVM` comes from the wrong folder.

## 3. Upstream repository and dataset

```bash
cd external
git clone https://github.com/michael-myung-cho/Distributed_Dual_Coordinate_Ascent_in_Tree_Networks.git
cd Distributed_Dual_Coordinate_Ascent_in_Tree_Networks
git checkout de581b2
cd 00_Dataset/cov
unzip covtype.libsvm.binary.scale.zip
sha256sum covtype.libsvm.binary.scale
# expected: 859809c092ca933e1a8cc1cfa15e33b56cb11651e4e0a5b52b702abc315a6c0f
```

Alternative source: `covtype.libsvm.binary.scale.bz2` from
<https://www.csie.ntu.edu.tw/~cjlin/libsvmtools/datasets/binary.html> (decompress with `bunzip2`;
same SHA-256). Original data: UCI Covertype, doi:10.24432/C50K5N.

## 4. Non-public dependencies (two-node code only)

`usrpSendVector.m`, `usrpReceiveVector.m`, `bytesToBits.m`, `bitsToBytes.m` and the folder
`ddca_54_error_experiment/` are not distributed. Students in Prof. Myung Cho's group can obtain them
from him. Place them as shown in Section 2. `ddca2_addPaths` checks at start-up that the four
functions and `local_SVM` are loaded from the upstream `02_Cov_classification` folder and stops if a
different copy comes first on the MATLAB path.

## 5. Dataset reader

`ddca2_readDataset` uses `libsvmread` when a compiled MEX file for the platform exists and loads
(for example `libsvmread.mexw64` on Windows); otherwise it parses the text file in MATLAB (about one
to two minutes). The first run caches the matrix in `two_node_hardware/data/ddca2_covtype_A_matrix.mat`.
**Calling `ddca2_loadDataset` with a different λ overwrites this cache.**

## 6. Software-only checks after set-up

```bash
cd three_node_software && matlab -batch "addpath('tests'); ddca3_runValidation"   # 13/13 PASS
cd ../two_node_hardware && matlab -batch "addpath('tests'); ddca2_runSoftwareTests(5)"  # 26/26 PASS (needs section 4)
```
