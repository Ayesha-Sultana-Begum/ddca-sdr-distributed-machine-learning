# Experiments

| Experiment | Hardware? | Entry point |
|---|---|---|
| Two-node DDCA over the air (clean) | **two USRP N210** | `ddca2_runNode` |
| Two-node DDCA with software-added noise at node A | **two USRP N210** | `ddca2_runNoiseNode` (A), `ddca2_runNode` (B) |
| Offline noise-study analysis of saved runs | no (needs the raw logs) | `ddca2_noiseStudyOffline`, `ddca2_noiseStudyReport` |
| Two-node simulation and protocol tests | no (needs the advisor functions) | `ddca2_simulateTwoNodes`, `tests/ddca2_runSoftwareTests` |
| Three-node DDCA | no — **software only, never run on radios** | `three_node_software/tests/ddca3_runValidation` |
| Held-out evaluation, reference SVM | no | `analysis/ml_validation` |
| Hardware model accuracy | no (needs the raw logs) | `analysis/hardware_accuracy` |
| Regularization study (corrected DDCA) | no — software only | `analysis/regularization_study` |

## 1. Clean two-node run

MATLAB in `two_node_hardware/` on both computers, both with the same number of rounds.

```matlab
% Node B (Kali Linux) first:
state = ddca2_runNode("B", 5)
% Node A (Windows) once B prints that it is waiting for A(1):
state = ddca2_runNode("A", 5)
```

- Node B gives up safely after 240 s without a packet, so start A within four minutes.
- Node A prints a banner (radio settings, local data samples, CFO setting) and starts after 5 s.
- A new run renames an existing `ddca2_state_<role>.mat` to `ddca2_state_<role>_old_<time>.mat`.
- Ctrl+C is safe. Continue a stopped run with `ddca2_runNode("B", R, "resume")`, then
  `ddca2_runNode("A", R, "resume")`.

### What happens in round T (`ddca2_nodeStep.m`)

1. **Local computation** — A runs `local_SVM` (H = 10,000) once on its partition.
2. **Transmission** — A sends A(T): 3 copies 0.5 s apart via `usrpSendVector`, waits 0.6 s,
   releases the radio, switches to receive after 1.5 s.
3. **Reception and verification** — 1 s captures (joined to the last 0.4 s of the previous one),
   CFO removed, decoded by `usrpReceiveVector`, which checks preamble, sender, round, length and the
   Adler-32 checksum.
4. **Responder** — B receives A(T) for a new round, computes its update once, replies B(T) (5
   copies), holds T as tentative. B(T) is the acknowledgement of A(T).
5. **Aggregation and commit** — A commits T on B(T): `alpha += dAlpha`, `w += (dW_A + dW_B)/2`.
   B commits T on A(T+1) or FIN.
6. **Retransmission** — no B(T) within 25 s → A resends the stored A(T); B, seeing A(T) again,
   resends the stored B(T). Nothing is recomputed or applied twice.
7. **End** — after round R, A sends FIN (round R+1, zero payload, 6 copies); both end with status
   `done`. Six failed attempts in a round → A stops with `abort`; B stops with `abort` after 240 s idle.

Typical timing in the thesis: about 19 s for a first-attempt round; about 39 s more per failed
exchange.

### Checking a run

- Both consoles: `Node <role> finished: done` and `Committed rounds: 5 of 5`.
- Both `RF_node<role>_<time>_rounds.csv` files have five rows.
- `ddca2_combineResults("results/rf_measurement/RF_nodeA_<time>_result.mat", "results/rf_measurement/RF_nodeB_<time>_result.mat")`
  shows the same model on both nodes after every round (up to float32 rounding of the peer update).

## 2. Noise runs

Noise is added **in software** on node A to the in-memory received samples
(`ddca2_processCapture.m`, first step after the capture): complex white Gaussian noise of variance
10^(N/10) relative to full scale, seed 6. The transmitted signal is unchanged; no RF noise source is
used; only the B→A direction is impaired.

```matlab
% Node B, unchanged:
state = ddca2_runNode("B", 5)
% Node A, with a NEW tag each time (an existing tag is refused):
state = ddca2_runNoiseNode("A", 5, -16, "N07_A-16dBFS")
```

Outputs of both nodes go to `results/noise_experiments/<tag>/` (copy node B's four files there after
the run). Levels used in the thesis: −18, −16 and −12 dBFS (allowed range −60 … −6 dBFS).
**dBFS is not Eb/N0**: Eb/N0 is estimated afterwards from logged powers and varied between runs at the
same setting because the link strength changed.

Analysis of a set of runs (software only, reads saved files, writes a new time-stamped folder):

```matlab
addpath("tests");
s = ddca2_noiseStudyOffline("results/noise_experiments/<run_list>.csv");
ddca2_noiseStudyReport(s.outDir);
v = ddca2_noiseStudyValidation(s.outDir);
```

See `two_node_hardware/NOISE_STUDY_README.md` for the run-list format and every reported quantity.

## 3. Thesis hardware runs

| Added noise at A | Runs |
|---|---|
| none | Baseline, C03, C04, C05 |
| −18 dBFS | N03, N06 |
| −16 dBFS | N02, N04c, N07 (N04, N04b: TX set-up failures) |
| −12 dBFS | N01, N08, N08d (N05, N08b, N08c: TX set-up failures) |

12 valid runs, 8 completed 5/5 rounds, 4 stopped safely, 41 committed rounds. Summary tables:
`results/noise_study_sessions/` and `results/hardware_accuracy/`.
