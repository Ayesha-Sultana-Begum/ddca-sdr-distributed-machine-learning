# Two-node DDCA over two USRP N210 radios

Hardware code for the two-node system (node A = initiator, node B = responder), its software-only
simulation and tests, the noise-run files, and the offline noise-study pipeline.
Start MATLAB in this folder. Requires the upstream repository and the non-public files described in
`../external/README.md`.

| File | Role |
|---|---|
| `ddca2_config.m` | All radio, protocol, algorithm and impairment settings |
| `ddca2_runNode.m` | Main loop of one node; logging; safe stop and resume (hardware) |
| `ddca2_runNoiseNode.m`, `ddca2_noiseConfig.m` | Noise run: software AWGN on this node's received samples, own output folder |
| `ddca2_nodeStep.m` | Protocol state machine: commit rules, retransmission, duplicates (no radio code) |
| `ddca2_nodeInit.m`, `ddca2_emptyPending.m` | Node state |
| `ddca2_radioSend.m`, `ddca2_radioListen.m` | Transmit copies / receive 1 s captures (hardware) |
| `ddca2_processCapture.m`, `ddca2_estimateCfo.m` | Added noise (optional), CFO removal, decoding with the unchanged receiver |
| `ddca2_loadDataset.m`, `ddca2_readDataset.m`, `ddca2_localData.m` | Covtype preprocessing exactly as the reference code; partition |
| `ddca2_addPaths.m` | Adds the reference folders; checks the reference functions are the ones used |
| `ddca2_simulateTwoNodes.m`, `ddca2_FakeTx.m` | Both nodes in software through the real waveform path with loss, AWGN and CFO |
| `ddca2_combineResults.m`, `ddca2_noiseSummary.m` | Merge / summarize one run |
| `ddca2_noiseStudyOffline.m`, `ddca2_noiseStudyReport.m` | Analysis of many saved runs (see `NOISE_STUDY_README.md`) |
| `diag_*.m` | Link diagnostics: ambient receive, raw capture, test tone, tone and I/Q analysis |
| `tests/` | `ddca2_runSoftwareTests` (26 checks), `ddca2_noiseStudyValidation`, `check_sdru_properties`, static checks |

Commands: see `../docs/EXPERIMENTS.md`. Outputs go to `results/` (git-ignored).
