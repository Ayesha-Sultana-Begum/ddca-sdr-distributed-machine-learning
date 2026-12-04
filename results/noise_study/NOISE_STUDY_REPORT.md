# Noise-study offline report

Generated 27-Oct-2026 18:04:31 by `ddca2_noiseStudyReport` from `study.mat` (27-Oct-2026 18:03:16, 26.1.0.3312084 (R2026a) Update 4). Software only: saved files, no radio.

Input files: 40; unchanged during analysis (SHA-256 before = after): **true**. Reference run for bit-identity: `baseline`.

## 1. Runs

| Run | Condition | Trial | Added noise A (configured) | B→A packet power (est.) | A→B packet power (est.) | Eb/N0 at A (est.) | Outcome | Final gap | Comm. time A | Retx A | Dup. replies B |
|---|---|---|---|---|---|---|---|---|---|---|---|
| baseline | clean | 1 of 2 | none | -15.9 dBFS (-17.6..-15.8, n=5) | -18.3 dBFS (-21.1..-17.3, n=6) | n/a (clean) | completed 5/5 | 0.841838666 after round 5 | 97.6 s | 0 | 0 |
| N01 | noise_-12dBFS | 1 of 1 | -12 dBFS | -18.4 dBFS (-19.7..-17.6, n=6) | -22.8 dBFS (-24.4..-21.2, n=7) | 9.6 dB (8.4..10.4) | aborted in round 2 (1/5 committed) | 0.966150208 after round 1 | 19.1 s (committed rounds 1-1; aborted after 254 s) | 5 | 5 |
| N02 | noise_-16dBFS | 1 of 1 | -16 dBFS | -21.2 dBFS (-24.1..-19.5, n=14) | -20.5 dBFS (-23.8..-18.4, n=13) | 10.8 dB (7.9..12.5) | completed 5/5 | 0.841838666 after round 5 | 371.0 s | 7 | 7 |
| C03 | clean | 2 of 2 | none | -30.2 dBFS (-30.9..-29.4, n=5) | -26.1 dBFS (-27.3..-21.7, n=9) | n/a (clean) | completed 5/5 | 0.841838666 after round 5 | 211.4 s | 3 | 3 |
| N03 | noise_-18dBFS | 1 of 1 | -18 dBFS | not detected (<= -31.9 dBFS) | -28.0 dBFS (-33.3..-26.7, n=6) | <= 2.1 dB (upper bound) | aborted in round 1 (0/5 committed) | none (no committed round) | none committed (stopped after 233 s) | 5 | 5 |

## 2. Failed node-A attempts by cause

| Run | Attempts | Success | Noise (checksum) | Switch-over fragment (est.) | No reply energy | Other | Legacy: noise / switch / no energy |
|---|---|---|---|---|---|---|---|
| baseline | 5 | 5 | 0 | 0 | 0 | 0 | 0 / 0 / 0 |
| N01 | 7 | 1 | 4 | 2 | 0 | 0 | 4 / 2 / 0 |
| N02 | 12 | 5 | 4 | 3 | 0 | 0 | 4 / 3 / 0 |
| C03 | 8 | 5 | 0 | 2 | 1 | 0 | 0 / 3 / 0 |
| N03 | 6 | 0 | 0 | 0 | 6 | 0 | 0 / 0 / 6 |

## 3. Duality gap per committed round

| Round | baseline | N01 | N02 | C03 | N03 |
|---|---|---|---|---|---|
| 1 | 0.966150208 | 0.966150208 | 0.966150208 | 0.966150208 | aborted in this round |
| 2 | 0.933579228 | aborted in this round | 0.933579228 | 0.933579228 | not reached |
| 3 | 0.901958320 | not reached | 0.901958320 | 0.901958320 | not reached |
| 4 | 0.871414851 | not reached | 0.871414851 | 0.871414851 | not reached |
| 5 | 0.841838666 | not reached | 0.841838666 | 0.841838666 | not reached |

## 4. By condition

| Condition | Trials | Completed | 95% CI (Wilson) | Comm. time, completed (median, range) | Note |
|---|---|---|---|---|---|
| clean | 2 (baseline C03) | 2/2 | 0.34-1.00 | 154.5 s (97.6..211.4) | 2 trials; check session and link power before pooling |
| noise_-12dBFS | 1 (N01) | 0/1 | 0.00-0.79 | none completed | single trial: no variability estimate, no trend claim |
| noise_-16dBFS | 1 (N02) | 1/1 | 0.21-1.00 | 371.0 s (371.0..371.0) | single trial: no variability estimate, no trend claim |
| noise_-18dBFS | 1 (N03) | 0/1 | 0.00-0.79 | none completed | single trial: no variability estimate, no trend claim |

## 5. Limitations

- **trials:** 3 noisy run(s) at 3 distinct level(s), 2 clean run(s); one trial per noise level
- **noise is a setting:** added noise is software AWGN in dBFS on node A's received I/Q only; it is not Eb/N0 and does not impair the A->B direction
- **link drift:** estimated B->A packet power ranged -30.2 to -15.9 dBFS across runs with the same TX/RX gains, so the dBFS setting alone does not control signal-to-noise
- **not only noise:** failed attempts include TX-to-RX switch-over losses (fragments) and whole replies missed even with no added noise (clean runs); noise is not the only cause
- **estimates:** packet power assumes the whole packet is inside one capture; Eb/N0 assumes added noise dominates the real receiver noise; both are estimates, not measurements
- **detector:** two peer-energy detectors are reported (legacy CFO-tone and auto power-rise for clean receivers); they can classify a clean-run attempt differently
- **unlogged:** captures in which the radio returned no samples are not logged and cannot be counted
- **clocks:** the two PCs' clocks were not synchronised; cross-node timing uses order and intervals only
- **aborted runs:** aborted runs contribute convergence values only for committed rounds; nothing is interpolated
- **code version:** Windows code that produced node A's 10-26 logs was not archived with those runs

## 6. Figures

- `figures/fig1_gap_vs_round.png` (and `.fig`)
- `figures/fig2_gap_vs_elapsed_time.png` (and `.fig`)
- `figures/fig3_committed_rounds_vs_estimated_ebn0.png` (and `.fig`)
- `figures/fig4_added_noise_vs_packet_power.png` (and `.fig`)
- `figures/fig5_attempts_by_cause.png` (and `.fig`)
- `figures/fig6_packet_power_timeline.png` (and `.fig`)
- `figures/fig7_commtime_per_round.png` (and `.fig`)
- `figures/fig8_capture_classes.png` (and `.fig`)

