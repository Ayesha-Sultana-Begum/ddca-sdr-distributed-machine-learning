# Published results (summaries only)

Every file here is a copy of a table or figure produced during the thesis work; none was edited.
Raw per-node logs are not published (they contain local paths and user names).

| Folder | Content | Produced by | Thesis |
|---|---|---|---|
| `two_node_hardware/` | Combined per-round tables of the clean baseline run and of clean run C03 (hardware) | `ddca2_combineResults` | §5.2 |
| `two_node_simulation/` | Two-node software simulation (real modulator/demodulator, AWGN, CFO, 30 % loss) | `ddca2_simulateTwoNodes` | §4.5; three-node test T13 |
| `noise_study/` | Offline analysis of the first five hardware runs (report, tables T1–T5, all eight figures fig1–fig8 named in the report) | `ddca2_noiseStudyOffline/Report` | §5.3–5.5.1 |
| `noise_study_sessions/session1_2_initial`, `session3`, `session4` | Run summaries, per-round convergence, capture classes and attempt causes per session; `session4/corrected_power_ebn0.csv` = corrected Eb/N0 estimates | `ddca2_noiseStudyOffline` | §5.5, Tables 5.4–5.6 |
| `three_node_software/` | Three-node validation (tests, rounds, messages, figure) | `ddca3_runValidation` | §5.9 |
| `ml_validation/` | Held-out split class balance, per-round test metrics, final classification table incl. reference SVM, CV table, verification checks | `analysis/ml_validation` | §5.7.3, Table 5.8 |
| `hardware_accuracy/` | Accuracy of every committed hardware model (training subset), run summaries, model-identity checks | `analysis/hardware_accuracy` | §5.7.1–5.7.2, Table 5.7 |
| `regularization_study/` | Corrected-DDCA training accuracy per λ and round; held-out (software only) summary; checks | `analysis/regularization_study` | §5.8, Table 5.9 |

Session dates appear in some tables because they identify the runs; the thesis refers to sessions 1–4.
Eb/N0 values are estimates; dBFS settings are not Eb/N0.

Thesis and defense result figures are in [`../figures/`](../figures/FIGURE_SOURCES.md), with their sources.
