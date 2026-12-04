"""Hash every input file this analysis reads (run before and after; outputs must match).
Usage: /usr/bin/python3 00_hash_inputs.py OUTFILE"""
import csv, glob, hashlib, os, sys
O = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Requires the NON-PUBLIC thesis archive (raw hardware logs and earlier analysis folders).
# Set DDCA_THESIS_ARCHIVE to its root folder; see README.md in the folder above.
T = os.environ["DDCA_THESIS_ARCHIVE"]
REPO = T + "/professor_ddca/Distributed_Dual_Coordinate_Ascent_in_Tree_Networks"
files = set()
for r in csv.DictReader(open(O + "/inputs/run_list_all_valid_hardware_runs.csv")):
    for d, p in ((r["dirA"], r["prefixA"]), (r["dirB"], r["prefixB"])):
        files.update(glob.glob(os.path.join(d, p + "_*")))
        files.update(glob.glob(os.path.join(d, "ddca2_state_*.mat")))
files.update([
    REPO + "/ddca_two_usrp_integration/data/ddca2_covtype_A_matrix.mat",
    REPO + "/00_Dataset/cov/covtype.libsvm.binary.scale",
    REPO + "/02_Cov_classification/local_SVM.m",
    REPO + "/02_Cov_classification/standard_CoCoA.m",
    REPO + "/02_Cov_classification/standard_CoCoA_2PC_usrp.m",
    REPO + "/ddca_two_usrp_integration/ddca2_loadDataset.m",
    REPO + "/ddca_two_usrp_integration/ddca2_nodeStep.m",
    REPO + "/ddca_two_usrp_integration/ddca2_noiseStudyOffline.m",
    T + "/two_node_results/ML_VALIDATION_20261111_150517/results/V2_split_indices.mat",
    T + "/two_node_results/ML_VALIDATION_20261111_150517/results/V1_saved_model_eval.csv",
    T + "/two_node_results/ML_VALIDATION_20261111_150517/results/V3_ddca_heldout_per_round_P0_originalPreprocessing.csv",
    T + "/two_node_results/ML_VALIDATION_20261111_150517/results/V4_classification_table.csv",
    T + "/two_node_results/noise_study_20261111_141641_october_final/tables/convergence_per_round.csv",
    T + "/two_node_results/noise_study_20261111_141641_october_final/tables/run_summary.csv",
    T + "/two_node_results/OCTOBER_NOISE_COMPARISON_20261111_141830/october_two_node_comparison.csv",
    T + "/two_node_results/NOV09_NODE_A_RESULTS_20261116_145259/noise_study_20261116_145348_nov09/tables/convergence_per_round.csv",
    T + "/two_node_results/NOV09_NODE_A_RESULTS_20261116_145259/noise_study_20261116_145348_nov09/tables/run_summary.csv",
    T + "/two_node_results/NOV16_NOISE_COMPARISON/03_combined_analysis/noise_study_20261116_163602_nov16/tables/convergence_per_round.csv",
    T + "/two_node_results/NOV16_NOISE_COMPARISON/03_combined_analysis/noise_study_20261116_163602_nov16/tables/run_summary.csv",
    T + "/two_node_results/NOV16_NOISE_COMPARISON/03_combined_analysis/supplementary_correction/output_final/corrected_power_ebn0.csv",
])
missing = [f for f in files if not os.path.isfile(f)]
with open(sys.argv[1], "w") as out:
    for f in sorted(files):
        if os.path.isfile(f):
            out.write(hashlib.sha256(open(f, "rb").read()).hexdigest() + "  " + f + "\n")
print(len(files) - len(missing), "files hashed;", len(missing), "missing:", missing)
