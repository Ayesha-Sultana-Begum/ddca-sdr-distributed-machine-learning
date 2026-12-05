# Distributed Dual Coordinate Ascent over Software-Defined Radios

MATLAB code, analysis scripts and reproduction documentation for the master's thesis
**"Distributed ML Process Hardware Implementation with SDR's"** (California State University,
Northridge, December 2026).

The work runs distributed dual coordinate ascent (DDCA) for linear SVM learning between two
computers that exchange model updates over a 915 MHz radio link made of two USRP N210
software-defined radios. A reliable delivery layer (checksum verification, acknowledgements,
retransmission of stored updates and duplicate handling) was added around the **unchanged**
reference DDCA implementation of Cho, Lai and Xu.

> **Scope of the evidence.** The two-node system was demonstrated using physical USRP N210 radios.
> The three-node implementation was validated in MATLAB software only. It was never run on three
> radios.

> **License scope.** The MIT License in [LICENSE](LICENSE) covers only the files written for this
> thesis. It does not cover the reference DDCA repository (separately MIT-licensed by its copyright
> holder, linked, not copied) or Prof. Cho's privately supplied USRP functions, which are **not included**
> and must be obtained separately from him with his authorization. See
> [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

---

## Contents

1. [Research motivation](#1-research-motivation)
2. [Project objectives](#2-project-objectives)
3. [Hardware architecture](#3-hardware-architecture)
4. [Software dependencies](#4-software-dependencies)
5. [DDCA algorithm overview](#5-ddca-algorithm-overview)
6. [Dataset and preprocessing](#6-dataset-and-preprocessing)
7. [Hardware configuration](#7-hardware-configuration)
8. [Installation and setup](#8-installation-and-setup)
9. [Running the two-node experiments](#9-running-the-two-node-experiments)
10. [Running the software validation](#10-running-the-software-validation)
11. [Understanding the outputs](#11-understanding-the-outputs)
12. [Results and figures](#12-results-and-figures)
13. [Verified results](#13-verified-results)
14. [Limitations](#14-limitations)
15. [References and acknowledgements](#15-references-and-acknowledgements)

Repository layout:

```
two_node_hardware/      Two-node DDCA over two USRP N210 radios (hardware), its software-only
                        simulation, protocol tests, noise-run files and the offline noise-study pipeline
three_node_software/    Three-node DDCA (tree: A root, B and C children); MATLAB software only
analysis/               Software-only analyses used in the thesis
  ml_validation/          held-out evaluation of the unchanged DDCA and the reference linear SVM
  hardware_accuracy/      accuracy of every committed hardware model (needs non-public raw logs)
  regularization_study/   numerical study of the regularization parameter (corrected DDCA)
results/                Summary tables and figures behind the thesis numbers (CSV, PNG)
figures/                Architecture, packet and protocol diagrams; thesis and defense result figures
docs/                   Hardware set-up, software set-up, experiments, reproducibility, math notes
examples/               Command sequences for typical sessions
external/               Place for the upstream repository and non-public dependencies (git-ignored)
```

---

## 1. Research motivation

Distributed machine learning lets several devices train one model while each keeps its data
locally and exchanges only model updates. Over a wireless link, updates can be delayed, lost or
corrupted, and a missing or corrupted update can leave the nodes with different models. The effect
of such failures on learning is hard to judge from simulation alone. This project measures it on
real radios.

## 2. Project objectives

- Implement DDCA-based distributed SVM learning on two USRP N210 radios.
- Exchange model updates reliably with error detection and retransmission.
- Measure how wireless link conditions affect learning time and completion.
- Evaluate DDCA learning progress across communication rounds.
- Compare learning progress under different link conditions, including software-added noise at one
  receiver.

Packet retransmission and checksum-based error detection are long-established techniques. No
novelty is claimed for them; the work is their integration with DDCA on real radios, and the
measurements.

## 3. Hardware architecture

![Two-node architecture](figures/D1_two_node_architecture.png)

| | Node A (initiator) | Node B (responder) |
|---|---|---|
| Computer | Windows, MATLAB (version not recorded) | Kali Linux, MATLAB R2026a Update 4 |
| Radio | USRP N210 + UBX daughterboard | USRP N210 + UBX daughterboard |
| Antenna | 915 MHz band, on the TX/RX port (model not recorded) | same |
| Host link | Gigabit Ethernet, radio at 192.168.10.2 | same, on a different computer |
| Data | trains on rows 1–290,504 | trains on rows 290,505–581,008 |

- Each computer is connected only to its own radio. There is no Ethernet connection between the
  two computers; the only link between the nodes is the 915 MHz radio channel.
- The protocol is half-duplex and stop-and-wait.
- Only 54-value model updates (float32) are transmitted; no data sample ever crosses the link.

See [docs/HARDWARE_SETUP.md](docs/HARDWARE_SETUP.md).

## 4. Software dependencies

| Dependency | Needed for | Where to get it |
|---|---|---|
| MATLAB | everything | MathWorks (commercial) |
| Communications Toolbox + *Communications Toolbox Support Package for USRP Radio* | hardware runs | MathWorks Add-On Explorer |
| Statistics and Machine Learning Toolbox | `analysis/` (`cvpartition`, `fitclinear`) | MathWorks |
| Reference DDCA repository (MIT), commit `de581b2` | `local_SVM.m`, `standard_CoCoA.m`, dataset, LIBSVM reader | [michael-myung-cho/Distributed_Dual_Coordinate_Ascent_in_Tree_Networks](https://github.com/michael-myung-cho/Distributed_Dual_Coordinate_Ascent_in_Tree_Networks) |
| `usrpSendVector.m`, `usrpReceiveVector.m`, `bytesToBits.m`, `bitsToBytes.m` | two-node code (hardware **and** its simulation/tests) | **Not public and not included.** Supplied privately by Prof. Myung Cho; obtain them from him, and only with his authorization |
| `ddca_54_error_experiment/` (packet builder, diagnostic decoder, test receiver) | two-node code | **Not public and not included.** Derived from the advisor's USRP functions; obtainable only with Prof. Cho's authorization |
| Python 3 + numpy, scipy, matplotlib | optional cross-check and figure scripts | python.org / pip |

Versions verified on node B: MATLAB 26.1.0.3312084 (R2026a) Update 4, Communications Toolbox
26.1, USRP support package 26.1.3, Statistics and Machine Learning Toolbox 26.1. Node A's versions
were not recorded. See [docs/SOFTWARE_SETUP.md](docs/SOFTWARE_SETUP.md).

**What runs without the non-public files:** the three-node validation, the held-out evaluation and
the regularization study. Everything in `two_node_hardware/` (including the software simulation and
the 26-check test suite) needs the advisor-provided functions and `ddca_54_error_experiment/`.

GNU Radio and Python were used only during early link bring-up; all reported DDCA hardware runs used
MATLAB on both computers. The GNU Radio work is not part of this repository.

## 5. DDCA algorithm overview

Each node *k* holds the dual variables α of its own data samples. In every round *T*:

1. Both nodes start from the same model *w*.
2. Each node runs the unchanged `local_SVM` (H = 10,000 randomized dual coordinate steps on its
   partition) and computes its update (Δα_k, Δw_k) **once**, from its own random-number state
   (seed 101 for A, 202 for B).
3. Node A sends Δw_A; node B replies with Δw_B, which also acknowledges A's packet.
4. Both apply the reference aggregation rule `alpha_k += dAlpha_k`, `w += (dW_A + dW_B)/2`.
5. A commits round *T* on receiving B's reply; B commits *T* when A's next packet (or FIN) arrives.

Retransmissions resend the **stored** packet, so a lost or corrupted packet never changes the
result. The reference update and aggregation are used exactly as published; see
[docs/math_notes.md](docs/math_notes.md) for what this rule implies (for example *w* = *A*α/*K*).

## 6. Dataset and preprocessing

Binary Covtype (forest cover type), LIBSVM scaled version `covtype.libsvm.binary.scale`.

- Source: the LIBSVM data page (<https://www.csie.ntu.edu.tw/~cjlin/libsvmtools/datasets/binary.html>,
  `covtype.libsvm.binary.scale.bz2`), derived from the UCI Covertype data
  (doi:[10.24432/C50K5N](https://doi.org/10.24432/C50K5N)). The upstream repository also ships it as
  `00_Dataset/cov/covtype.libsvm.binary.scale.zip`.
- Decompressed: 581,012 lines, SHA-256
  `859809c092ca933e1a8cc1cfa15e33b56cb11651e4e0a5b52b702abc315a6c0f`. The LIBSVM download was
  checked to be byte-identical to the file used in the experiments.
- Reuse is permitted with retention of the copyright notice of Jock A. Blackard and Colorado State
  University (see `covtype.info.txt` in the upstream repository). The dataset is **not** stored here.

`ddca2_loadDataset.m` repeats the reference preprocessing exactly: labels to ±1 (label 2 → −1),
each row divided by its Euclidean norm, the last four rows removed (as in the reference code),
leaving **581,008 samples × 54 features**; then *A* = [*y*ᵢ*x*ᵢ/(λ*m*)] is cached in
`two_node_hardware/data/`. Node A uses rows 1–290,504 and node B rows 290,505–581,008. Each
computer has the whole file on disk, but each node trains only on its own partition.

## 7. Hardware configuration

All settings are in [`two_node_hardware/ddca2_config.m`](two_node_hardware/ddca2_config.m):

| Parameter | Value |
|---|---|
| Radio / daughterboard | USRP N210 / UBX |
| Center frequency | 915 MHz |
| Master clock | 100 MHz |
| Baseband sample rate | 200 kS/s (interpolation/decimation 500) |
| Modulation | DBPSK (packet format of the reference USRP functions) |
| Samples per symbol / bit rate | 40 / 5,000 bit/s |
| TX gain / RX gain | 5 dB / 12 dB |
| Receive antenna port | **TX/RX** (the MATLAB default for the N210 is RX2) |
| Reply timeout / max attempts | 25 s / 6 |
| Copies: A update / B reply / FIN | 3 / 5 / 6, 0.5 s apart |
| Learning | λ = 1, H = 10,000, 5 rounds, seeds 101 / 202 |

`comm.SDRuReceiver` listens on RX2 by default; with the antennas on TX/RX, a receiver created without
`'ReceiveAntennaPort','TX/RX'` hears nothing. Every receiver here sets it. A decimation factor of
1000 (100 kS/s) was rejected by the N210, hence 200 kS/s.

## 8. Installation and setup

```bash
git clone https://github.com/Ayesha-Sultana-Begum/ddca-sdr-distributed-machine-learning.git
cd ddca-sdr-distributed-machine-learning/external
git clone https://github.com/michael-myung-cho/Distributed_Dual_Coordinate_Ascent_in_Tree_Networks.git
cd Distributed_Dual_Coordinate_Ascent_in_Tree_Networks && git checkout de581b2
cd 00_Dataset/cov && unzip covtype.libsvm.binary.scale.zip
sha256sum covtype.libsvm.binary.scale     # 859809c0...6c0f
```

Or set the environment variable `DDCA_UPSTREAM_DIR` to an existing clone. MATLAB resolves symbolic
links to their targets, so use a real folder or the environment variable, not a symlink.
For the two-node code, also place the advisor-provided files as described in
[external/README.md](external/README.md). Full instructions:
[docs/SOFTWARE_SETUP.md](docs/SOFTWARE_SETUP.md) and [docs/HARDWARE_SETUP.md](docs/HARDWARE_SETUP.md).

## 9. Running the two-node experiments

Requires two radios set up as in Section 3 and the non-public dependencies. MATLAB is started in
`two_node_hardware/` on both computers.

```matlab
% Both computers, once, without radios (builds the dataset cache; must pass):
report = ddca2_simulateTwoNodes(5, 0.3)
addpath('tests'); ddca2_runSoftwareTests(5)      % 26 checks

% Node B (responder) first:
state = ddca2_runNode("B", 5)
% Node A (initiator) once B is waiting (B gives up after 240 s with no packet):
state = ddca2_runNode("A", 5)

% Noise run: software AWGN on node A's received samples (B runs the normal command):
state = ddca2_runNoiseNode("A", 5, -16, "N07_A-16dBFS")
```

Step-by-step procedure, expected console output and the round sequence:
[docs/EXPERIMENTS.md](docs/EXPERIMENTS.md).

## 10. Running the software validation

| Check | Command (from the folder named) | Needs non-public files? | Result in this repository |
|---|---|---|---|
| Three-node DDCA, 13 checks | `three_node_software`: `matlab -batch "addpath('tests'); ddca3_runValidation"` | no | 13/13 PASS |
| Two-node protocol suite, 26 checks | `two_node_hardware`: `matlab -batch "addpath('tests'); ddca2_runSoftwareTests(5)"` | yes | 26/26 PASS |
| Two-node simulation, 30 % packet loss | `two_node_hardware`: `ddca2_simulateTwoNodes(5, 0.3)` | yes | PASS (checks 1–5) |
| Held-out evaluation | `analysis/ml_validation/scripts`: `mlv_stage_main(300)` | no | see [docs/REPRODUCIBILITY.md](docs/REPRODUCIBILITY.md) |
| Regularization study | `analysis/regularization_study/scripts`: `l02_run` | no (reproduction check needs saved runs) | see docs |

All of these are software only; none opens a radio. See
[docs/REPRODUCIBILITY.md](docs/REPRODUCIBILITY.md) for what was rerun for this release.

## 11. Understanding the outputs

Each node writes, per run (`two_node_hardware/results/rf_measurement/` or
`results/noise_experiments/<tag>/`):

| File | Content |
|---|---|
| `RF_node<role>_<time>_rounds.csv` | one row per committed round: commit time, compute and communication time, attempts, norms, capture counts |
| `RF_node<role>_<time>_events.csv` | one row per transmit or listen phase |
| `RF_node<role>_<time>_captures.csv` | one row per 1 s capture: decoding stage, power, CFO estimate |
| `RF_node<role>_<time>_result.mat` | history of *w* and α, counters, status and full configuration |
| `ddca2_state_<role>.mat` | protocol state after every step (for `"resume"`) |

`ddca2_combineResults(fileA, fileB)` merges both nodes' files into `*_combined_*_rounds.csv`,
`_summary.csv` and `_convergence.png`. `ddca2_noiseStudyOffline`, `ddca2_noiseStudyReport` and
`tests/ddca2_noiseStudyValidation` analyze many runs (see
[two_node_hardware/NOISE_STUDY_README.md](two_node_hardware/NOISE_STUDY_README.md)).

A run is complete when both nodes print status `done` and `Committed rounds: 5 of 5`, both rounds
files have five rows, and the combined results show the same model on both nodes (up to the float32
rounding of the peer update).

## 12. Results and figures

All figures are unedited copies of the thesis and defense figures (sources and checksums:
[figures/FIGURE_SOURCES.md](figures/FIGURE_SOURCES.md)). Each hardware point is **one run**; there was
one trial per condition, so no averages or statistical comparisons are drawn. Noise levels are
**software-added noise settings in dBFS** at node A's receiver; Eb/N0 values are **estimates**, not
dBFS settings.

### 12.1 Physical SDR experiments (two USRP N210 radios)

**Hardware run completion, grouped by noise condition** (defense slide 15): committed learning rounds
of all 12 valid hardware runs; 8 completed all five rounds, 4 stopped safely, 41 rounds committed.

![Committed learning rounds per valid hardware run](figures/defense_slide15_committed_rounds_per_run.png)

**Noise-condition comparisons**

| Figure | What it shows |
|---|---|
| [Thesis Figure 5.4](figures/thesis_fig5_4_listen_attempts_by_cause.png) | Node A listen attempts by cause in the noise-condition sessions |
| [Committed rounds vs. estimated Eb/N0](results/noise_study/figures/fig3_committed_rounds_vs_estimated_ebn0.png) | First five runs only; Eb/N0 estimated from packet power and the dBFS setting |
| [Added noise vs. packet power](results/noise_study/figures/fig4_added_noise_vs_packet_power.png) | First five runs; estimated packet power per run |
| [Packet power timeline](results/noise_study/figures/fig6_packet_power_timeline.png) | First five runs; shows the link power drift between sessions |
| [Capture classes](results/noise_study/figures/fig8_capture_classes.png) | First five runs; decoder outcome of every capture with peer energy |
| [Attempts by cause](results/noise_study/figures/fig5_attempts_by_cause.png) | First five runs; node A attempts by cause |

**Retransmission overhead** (defense slide 16; thesis Table 5.3): a round that succeeds on the first
attempt takes about 19 s; each failed exchange adds about 39 s.

![Median communication time per committed round](figures/defense_slide16_retransmission_overhead.png)

Also: [thesis Figure 5.3](figures/thesis_fig5_3_retransmissions_and_checksum_failures.png)
(retransmissions and checksum failures per run, initial sessions) and
[communication time per round](results/noise_study/figures/fig7_commtime_per_round.png) (first five runs).

**Duality gap versus communication rounds** (first five runs): the same gap is reached at every
committed round in all runs; noise changes only when it is reached.

![Duality gap vs round](results/noise_study/figures/fig1_gap_vs_round.png)

**Duality gap versus elapsed time** (first five runs):

![Duality gap vs elapsed time](results/noise_study/figures/fig2_gap_vs_elapsed_time.png)

**Hardware model accuracy versus elapsed time** (thesis Figure 5.6): accuracy of every committed
hardware model, in three panels (no added noise, −16 dBFS, −12 dBFS). Communication failures delay or
stop learning, but every committed model is identical to the clean-baseline model of the same round.
Open circles mark rounds that needed a retransmission; crosses mark safe stops. Eb/N0 values are
estimates.

> **Accuracy here is measured on a training subset of n = 97,870 samples** (training samples whose dual
> coefficients stayed zero), **not on an independent held-out test set.** The models come from the
> hardware runs; the accuracy was computed offline in MATLAB.

![Hardware model accuracy vs elapsed time](figures/thesis_fig5_6_hardware_accuracy_vs_elapsed_time.png)

**Hardware model accuracy versus communication rounds** (thesis Figure 5.5): solid line = node A's
committed hardware models (training subset, n = 97,870; not a held-out test); dashed line = software
test accuracy (held-out, n = 116,201) of the separate software-only evaluation.

![Accuracy vs round](figures/accuracy_vs_round_hardware_and_heldout.png)

### 12.2 Software-only evaluations (MATLAB, no radios)

**Held-out accuracy of the unchanged two-node DDCA** (thesis Figure 5.7; held-out test set,
n = 116,201): 62.88 % test accuracy after 300 rounds.

![Held-out software accuracy](figures/thesis_fig5_7_heldout_software_accuracy.png)

**Corrected-DDCA regularization study** (thesis Figure 5.8; training accuracy, software only):
λ = 1 … 10⁻⁴ give 62.89 %; λ = 10⁻⁵ gives 68.79 % at round 100.

![Regularization study](figures/regularization_study_training_accuracy.png)

**Three-node DDCA** (software only; never run on radios): [duality gap per round](results/three_node_software/convergence.png).

## 13. Verified results

From the thesis; the supporting tables are in [`results/`](results/README.md).

**Hardware (two USRP N210 radios):**
- 12 valid hardware runs: 8 completed all five rounds, 4 stopped safely; 41 committed learning rounds.
  Five further attempts were Windows transmitter set-up failures in which no packet was sent.
- Every committed model was bit-identical to the clean baseline model of the same round.
- A first-attempt round took about 19 s; each failed exchange added about 39 s.
- Added noise at node A: −18, −16 and −12 dBFS (software AWGN, B→A direction only). The received
  signal strength also changed between sessions, so the effects cannot be attributed to noise alone.

**Software only (MATLAB, no radios):**
- Two-node protocol suite 26/26; simulated 30 % packet loss gives bit-identical models.
- Three-node tree, K = 3: 13/13 checks; duality gap 0.9496 → 0.7726 over five rounds.
- Held-out evaluation (stratified 80/20 split, 116,201 test samples): unchanged two-node DDCA 62.88 %
  test accuracy after 300 rounds. A **different model**, a linear SVM with a bias term
  (`fitclinear`, λ = 10⁻⁵ chosen by 5-fold cross-validation on the training split), reached 76.47 %.
  This is not a DDCA result and not a hardware result.
- Hardware model accuracy is measured on a training subset (n = 97,870 samples whose dual variable
  stayed zero), not on a held-out test set.
- Corrected-DDCA regularization study (training accuracy, software only): λ = 1 … 10⁻⁴ give
  62.89 %; λ = 10⁻⁵ gives 68.79 % at round 100.

## 14. Limitations

- One trial per condition; no variability estimate.
- Noise was added in software at one receiver only; no RF noise source was used.
- Link strength drifted between sessions; antenna models, separation and positions were not
  recorded.
- The two computers' clocks were not synchronized.
- Node A's MATLAB version and the exact Windows code for the later noise sessions were not archived;
  the noise-run files here come from the Windows code archive of the first noise session.
- The reference implementation uses λ = 1, which with its scaling is a very strongly regularized
  problem; see [docs/math_notes.md](docs/math_notes.md).
- The three-node system was never run on radios.

## 15. References and acknowledgements

The DDCA algorithm and the reference implementation are the work of **Prof. Myung (Michael) Cho**
and co-authors; the reference code is used unchanged and is **not** redistributed here:

- M. Cho, L. Lai, and W. Xu, "Distributed dual coordinate ascent in general tree networks and
  communication network effect on synchronous machine learning," *IEEE JSAC*, vol. 39, no. 7,
  pp. 2105–2119, 2021, doi:10.1109/JSAC.2021.3078495.
- M. Cho, L. Lai, and W. Xu, "Generalized distributed dual coordinate ascent in a tree network for
  machine learning," *Proc. IEEE ICASSP*, 2019, pp. 3512–3516, doi:10.1109/ICASSP.2019.8682185.
- M. Cho, *Distributed_Dual_Coordinate_Ascent_in_Tree_Networks*, GitHub, commit `de581b2` (MIT).
- M. Jaggi *et al.*, "Communication-efficient distributed dual coordinate ascent," *NIPS*, 2014.
- C.-C. Chang and C.-J. Lin, "LIBSVM: A library for support vector machines," *ACM TIST*, 2011.
- J. A. Blackard and D. J. Dean, *Comput. Electron. Agric.*, vol. 24, no. 3, 1999; UCI Covertype,
  doi:10.24432/C50K5N.

The USRP packet functions were provided by Prof. Cho and are not part of this repository. This work
was carried out under the supervision of Prof. Myung Cho, Department of Electrical and Computer
Engineering, California State University, Northridge.

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for what is and is not included, and
[CITATION.cff](CITATION.cff) to cite this repository.

**License:** MIT, for the files written for this thesis only; see [LICENSE](LICENSE). The reference
DDCA implementation is licensed separately by its copyright holder (MIT, MOSAIC Lab Archive) and is
not included here; the advisor-provided USRP functions are not public and not licensed by this
repository. Summary tables in `results/` were derived from the Covtype data (UCI, J. A. Blackard and
Colorado State University).
