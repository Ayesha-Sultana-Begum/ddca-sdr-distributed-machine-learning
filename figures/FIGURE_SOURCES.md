# Figure sources

Every figure in this repository is an unedited copy of a figure produced during the thesis work, except
the two `defense_slide*` images, which are 150-dpi renderings of slides of the thesis defense
presentation (the charts on those slides are native presentation charts, so no separate image file
exists). No figure was regenerated or redrawn for this repository. SHA-256 prefixes identify the files.

## figures/

| File | Thesis / defense | Experiment type | Source | SHA-256 (16) |
|---|---|---|---|---|
| `D1_two_node_architecture.png` | Figure 3.1 | diagram | thesis build | f236274193df2c25 |
| `D2_packet_format.png` | Figure 3.2 | diagram | thesis build | 6fee6ff6484dbe5a |
| `D3_protocol_sequence.png` | Figure 3.3 | diagram | thesis build | f5b736eecad21506 |
| `defense_slide15_committed_rounds_per_run.png` | Defense slide 15 | **hardware** (12 valid runs) | rendering of slide 15 of the defense presentation (Dec. 2, 2026) | 485a3a667d453a03 |
| `defense_slide16_retransmission_overhead.png` | Defense slide 16; thesis Table 5.3 | **hardware** (node A round logs) | rendering of slide 16 of the defense presentation | 10c8354030d47b9f |
| `thesis_fig5_3_retransmissions_and_checksum_failures.png` | Figure 5.3 | **hardware** (initial sessions) | thesis figure file `F_oct3.png` | 67a40791823e3d03 |
| `thesis_fig5_4_listen_attempts_by_cause.png` | Figure 5.4 | **hardware** (noise-condition sessions) | thesis figure file `F_nov5_mcho.png` | 138e7820174a964d |
| `accuracy_vs_round_hardware_and_heldout.png` | Figure 5.5 | hardware models evaluated offline + software-only held-out | thesis figure file `F_hwsw_mcho.png` | d4d53080a03aac64 |
| `thesis_fig5_6_hardware_accuracy_vs_elapsed_time.png` | Figure 5.6 (defense slide 19) | hardware models evaluated offline on the **training subset (n = 97,870)** | thesis figure file `F_time_mcho.png` | 050de24233bee1a2 |
| `thesis_fig5_7_heldout_software_accuracy.png` | Figure 5.7 | **software only** (held-out, n = 116,201) | thesis figure file `F_mlv1.png` | 9191c0832082ff55 |
| `regularization_study_training_accuracy.png` | Figure 5.8 (defense slide 18) | **software only** (corrected DDCA) | thesis figure file `F_lambda.png` | 3af5100c9c3d54df |

## results/noise_study/figures/

All eight figures come from one offline analysis run (`ddca2_noiseStudyReport`, 27 Oct 2026) of the
**first five hardware runs** (baseline, C03, N01, N02, N03); they do not include the later
noise-condition sessions. See `results/noise_study/NOISE_STUDY_REPORT.md`.

| File | SHA-256 (16) |
|---|---|
| `fig1_gap_vs_round.png` | f2c97df694a917eb |
| `fig2_gap_vs_elapsed_time.png` | dbb7823cc606fac8 |
| `fig3_committed_rounds_vs_estimated_ebn0.png` | f56234569c5a8888 |
| `fig4_added_noise_vs_packet_power.png` | 19d7bdd5768908b5 |
| `fig5_attempts_by_cause.png` | ce35f717efabb264 |
| `fig6_packet_power_timeline.png` | 04b57c9f8bb74382 |
| `fig7_commtime_per_round.png` | f8dbcb03d4eb4d39 |
| `fig8_capture_classes.png` | e0c0b56dda474b51 |

`results/three_node_software/convergence.png` is the figure written by the three-node validation
(software only); the per-run PNGs in `results/two_node_hardware/` and `results/two_node_simulation/`
are written by `ddca2_combineResults`.
