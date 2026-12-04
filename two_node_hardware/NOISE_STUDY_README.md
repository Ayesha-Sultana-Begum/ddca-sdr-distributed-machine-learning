# Offline noise-versus-convergence study

Software-only analysis of saved two-USRP DDCA/CoCoA runs. It reads the saved node result and log
files, recomputes convergence, classifies every capture and every retransmission, and writes
tables, figures and a report into a **new** time-stamped folder.

Nothing in this pipeline opens a radio, transmits, or calls the DDCA protocol code. It never writes
next to the experiment files, and it checks the SHA-256 of every input before and after.

## Files

| File | Role |
|---|---|
| `ddca2_noiseStudyOffline.m` | Analysis. Run list in → `study.mat` + `tables/*.csv` in a new folder |
| `ddca2_noiseStudyReport.m` | Tables `T1`–`T5`, figures `fig1`–`fig8` (PNG + FIG), `NOISE_STUDY_REPORT.md` |
| `tests/ddca2_noiseStudyValidation.m` | PASS/FAIL checks against the verified 2026-10-26 analysis |
| `results/noise_experiments/noise_study_runs.csv` | Run list: one row per run, files left where they are |
| `checkpoints/` | Copies of the 2026-10-23 backup ZIPs plus the study backup ZIPs, with SHA-256 files |

Reused unchanged: `ddca2_config` (paths, λ, samples per symbol) and `ddca2_loadDataset` (reads the
cached dataset; the analysis refuses to run if the cache is missing, so it never rebuilds it).

## Running it (MATLAB, from `ddca_two_usrp_integration/`)

```matlab
addpath("tests");
s = ddca2_noiseStudyOffline();          % default run list: results/noise_experiments/noise_study_runs.csv
ddca2_noiseStudyReport(s.outDir);
v = ddca2_noiseStudyValidation(s.outDir);
```

From a Linux shell:

```bash
cd ddca_two_usrp_integration
matlab -batch "addpath('tests'); s = ddca2_noiseStudyOffline(); ddca2_noiseStudyReport(s.outDir); v = ddca2_noiseStudyValidation(s.outDir);"
```

Every call creates `results/noise_experiments/noise_study_<yyyyMMdd_HHmmss>/`. Earlier study folders
are never touched. Options: `ddca2_noiseStudyOffline(runList, "Tag", "x", "OutputRoot", dir)` and the
detector thresholds (see the help text).

The validation compares against fixed reference files and the five-run results from 2026-10-26.
For a run list with new runs, only the generic checks still apply: safety, hashes, rows only for
committed rounds, counters vs events, and the report outputs.

## Adding a new run

1. Copy both nodes' `RF_node<role>_<stamp>_{result.mat,events.csv,captures.csv,rounds.csv}` into the
   run's folder under `results/noise_experiments/<tag>/`.
2. Add one row to `noise_study_runs.csv`:
   - `runId`, `condition` (e.g. `clean`, `ebn0_11dB`), `sessionDate`;
   - expected added noise at A and B (`-Inf` = none). This is checked against each file's saved `cfg`;
   - folder + prefix for A and B, relative to the run list;
   - `protocolVersion`, `linkSetup`, `include`, `notes`.
   - Exactly one run has `isReference = true`; models are checked for bit-identity against it.
3. Run the three commands above.

## What each number is

| Kind | Quantities |
|---|---|
| **Configured** | added noise (`cfg.addedNoiseDbFs`, read from each node's file), gains, copies, timeouts (`tables/run_config.csv`) |
| **Measured (logged)** | status, committed/tentative rounds, counters, phase durations, capture stage, capture power, CFO-tone strength |
| **Recomputed** | duality gap P(w) − D(α) and ‖wA − wB‖/‖wA‖ per committed round (same formulas as `ddca2_combineResults`); bit-identity to the reference run |
| **Estimated** | packet power and Eb/N0, see below |

### Packet power and Eb/N0 (estimates)

**Logged capture power is after the added noise.** It is measured after the software noise is
added, so it includes signal, real receiver noise and added noise.

**Receiver floor.**
- Receiver with added noise: mean power of empty-air captures (tone < 14 dB).
- Clean receiver: median power of `no_sync` captures.
- If neither exists: −83 dBFS is assumed.

**Packet power.**
- Formula: 10·log10((P_capture − P_floor) · N_capture / 75 560), where 75 560 = (64+64+54·32+32+1)·40 samples per packet.
- It is given only for captures that reached the checksum (`accepted` or `checksum_reject`).
- If no complete packet arrived, an **upper bound** is given instead: the largest power rise in any capture.

**Eb/N0** = packet power − added noise + 10·log10(40).
- It is given only for receivers with added noise.
- It assumes the added noise dominates the real receiver floor (about −82 dBFS).
- It assumes DBPSK with 1 bit per symbol.

**The added noise setting is not Eb/N0.** The estimated B→A packet power varied by about 14 dB
between runs with identical gains. So comparisons should use the estimated Eb/N0 and always state
the link power.

### Capture classes (every 1 s capture, both receivers)

| Class | Rule | Failure? |
|---|---|---|
| `accepted` | decoder accepted the packet | no |
| `stale_valid_packet` | valid packet, but not a round being waited for | no |
| `checksum_failure` | complete packet, checksum failed | yes, bit errors |
| `sync_header_failure` | preamble or header rejected | yes |
| `truncated_fragment` | packet start found, but the capture ended | partial packet |
| `energy_fragment_no_sync` | peer energy, no packet start | partial packet |
| `empty_capture` | no peer energy | **no**, empty air |

**Overlap:** captures overlap by 0.4 s, so one packet copy can be counted twice.

**Not counted:** captures in which the radio returned no samples are not logged, so they can't be
counted.

### Attempt causes (every node-A listen phase = one A transmission + up to 25 s listening)

Causes are tested in this order:

1. `success`
2. `noise_checksum`: a complete reply copy was heard and failed the checksum.
3. `sync_header`
4. `switching_fragment` **[ESTIMATE]**: only fragments under 0.6 of a copy were heard. This is
   consistent with B's reply falling into A's TX-to-RX switch-over gap.
5. `ambiguous_*`
6. `AtoB_loss`: B never received that A packet.
7. `no_reply_energy`: B did reply (checked against B's event log), but A heard nothing. This can't
   be told apart from switch-over timing or a link that was too weak.

A's attempts are matched to B's receptions by comparing the sequence of round numbers in both logs.
That needs no clock synchronisation.

**Two energy detectors are reported side by side:**
- **legacy:** CFO tone ≥ 15 dB. This is the method used in the verified 2026-10-26 analysis.
- **auto:** tone on receivers with added noise; power ≥ floor + 6 dB on clean receivers, where the
  tone also fires on empty air.

They differ only for C03 attempt 7, where legacy says `switching_fragment` and auto says
`no_reply_energy`.

### Aborted runs

- Convergence rows exist only for rounds committed by both nodes.
- A run with no committed round has no gap: `finalDualityGap = NaN` with a reason.
- `T3` shows `aborted in this round` / `not reached` instead of numbers.
- Communication time of an aborted run covers committed rounds only. The time until the abort is a
  separate column (`timeToAbortA_s`).
- Nothing is interpolated or carried forward.

## Limitations (also in `T5_limitations.csv` and every figure subtitle)

- **Trials:** one trial per noise level, plus two clean runs on different days. There is no
  variability estimate and no trend claim.
- **Noise covers one direction only:** noise is added to node A's received I/Q only, so the A→B
  direction is never impaired.
- **Link drift:** the link power drifted between runs. Failures come from noise, TX-to-RX
  switch-over losses, and a weak or drifting link; noise is not the only cause.
- **Clocks:** the two PCs' clocks are not synchronised.
- **Code version:** the Windows code that produced node A's 10-26 logs was not archived with those runs.
