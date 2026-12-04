# Example command sequences

## Software-only check of a fresh clone (no radio, no non-public files)
```bash
export DDCA_UPSTREAM_DIR=/path/to/Distributed_Dual_Coordinate_Ascent_in_Tree_Networks
cd three_node_software && matlab -batch "addpath('tests'); ddca3_runValidation"
cd ../analysis/ml_validation/scripts && matlab -batch "mlv_stage_main(300)"
```

## Lab session, clean run (two radios)
```matlab
% both computers, MATLAB in two_node_hardware/
cfg = ddca2_config("A")                     % compare with docs/HARDWARE_SETUP.md
addpath('tests'); ddca2_runSoftwareTests(5) % 26/26 before touching the radios
findsdru                                    % radio at 192.168.10.2 visible

% node B first, then node A
state = ddca2_runNode("B", 5)
state = ddca2_runNode("A", 5)
```

## Lab session, one noise run (two radios)
```matlab
state = ddca2_runNode("B", 5)                              % node B, unchanged
state = ddca2_runNoiseNode("A", 5, -18, "N09_A-18dBFS")    % node A, new tag every run
% afterwards: copy node B's RF_nodeB_<time>_* files into results/noise_experiments/N09_A-18dBFS/
```
