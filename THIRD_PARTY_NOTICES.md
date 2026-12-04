# Third-party notices

This repository contains only the author's own code, documentation and results. Third-party
code is referenced, not redistributed.

## 1. Upstream DDCA repository (dependency, not included)

- **Repository:** https://github.com/michael-myung-cho/Distributed_Dual_Coordinate_Ascent_in_Tree_Networks
- **Version used:** commit `de581b2` (2023-07-25)
- **Authors:** Myung (Michael) Cho, Lifeng Lai, Weiyu Xu
- **License:** MIT License, Copyright (c) 2023 MOSAIC Lab Archive

Files used unchanged from it at run time:

| File | Used for |
|---|---|
| `02_Cov_classification/local_SVM.m` | Local SDCA optimizer on every node (two-node and three-node) |
| `02_Cov_classification/standard_CoCoA.m` | Reference only (three-node test T03) |
| `02_Cov_classification/main.m` (lines 25–35) | Covtype preprocessing, re-implemented line for line in `ddca2_loadDataset.m` / `ddca3_loadDataset.m` |
| `standard_CoCoA.m` (lines 34–35) | Primal `P(w)` and dual `D(α)`, reproduced in `ddca3_dualityGap.m` |
| `00_Dataset/cov/`, `libsvm-3.23/` | Dataset file; libsvm reader where its compiled binary exists |

The short excerpts reproduced from it (preprocessing loop, `P`/`D` formulas, the CoCoA aggregation
rule) are used under the MIT License, whose notice follows:

```
MIT License

Copyright (c) 2023 MOSAIC Lab Archive

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## 2. Advisor-provided USRP functions (excluded, not public)

The two-node hardware system calls four MATLAB functions that were provided by the thesis
advisor. They are **not** part of the public upstream repository, carry no license, and are
**not** included here:

| Function | Role |
|---|---|
| `usrpSendVector.m` | Builds and transmits the DBPSK packet carrying a 54-value vector |
| `usrpReceiveVector.m` | Detects, demodulates and validates that packet |
| `bytesToBits.m` | Byte → bit conversion for the modulator |
| `bitsToBytes.m` | Bit → byte conversion for the demodulator |

The code in `two_node_hardware/` calls these functions without modifying them and does not contain
any part of them. Without them, the two-node hardware system cannot run.

## 3. Other excluded material

- **Packet-layer helpers** (`ddca_54_error_experiment/`: `ddca54_buildPacket`, `ddca54_diagnosticDecode`,
  `ddca54_FakeRx`, `ddca54_modulateFrame` and related files). Required by `two_node_hardware/`.
  `ddca54_buildPacket` and `ddca54_diagnosticDecode` are line-by-line derivatives of the advisor's
  `usrpSendVector.m` and `usrpReceiveVector.m`, so the folder is published only if the advisor permits it.
- **Files of undocumented authorship** in the thesis working folder (`standard_CoCoA_2PC_usrp.m`,
  `combine_results.m` and other scripts in `02_Cov_classification/` that are not part of the upstream
  repository). Excluded.
- **Raw hardware logs** (per-node `.mat` state and result files, per-capture CSV files, I/Q captures) and
  backup archives. They contain local folder paths and user names and are kept privately.
- **GNU Radio / Python bring-up scripts.** Preliminary work, not used in any reported DDCA run.

## 4. Provenance of files in this repository

All MATLAB and Python files here were written for this thesis. `two_node_hardware/ddca2_runNode.m`,
`ddca2_combineResults.m`, `ddca2_loadDataset.m`, `ddca2_runNoiseNode.m`, `ddca2_noiseConfig.m` and
`ddca2_noiseSummary.m` are the versions from the Windows (node A) code archive of the first noise
session; they differ from the node B copies only by backward-compatible additions (an optional
configuration-override argument, an optional output folder, creation of the cache folder). The
analysis scripts in `analysis/` differ from the versions that produced the thesis results only in their
folder paths (hard-coded local paths replaced by repository-relative paths and environment variables).
`two_node_hardware/ddca2_config.m` and `three_node_software/ddca3_config.m` read the upstream location
from `DDCA_UPSTREAM_DIR` or `external/`.

## 5. Dataset

Covtype: J. Blackard and D. Dean, UCI Machine Learning Repository,
https://archive.ics.uci.edu/dataset/31/covertype (CC BY 4.0). The binary, scaled LIBSVM version
(https://www.csie.ntu.edu.tw/~cjlin/libsvmtools/datasets/binary.html) is shipped inside the upstream
repository. No dataset files are included here.

## 6. MATLAB

The code requires MATLAB (MathWorks), and for the hardware parts the Communications Toolbox and
its Support Package for USRP Radio. These are commercial products and are not included.
