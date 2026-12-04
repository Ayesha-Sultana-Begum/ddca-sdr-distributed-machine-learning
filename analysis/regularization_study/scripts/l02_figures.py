"""Figures from results/ (read only). Usage: /usr/bin/python3 -I l02_figures.py"""
import csv, os
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
P = ROOT + "/results/per_lambda/"
LAMS = [1, 0.1, 0.01, 0.001, 0.0001, 0.00001]
tag = lambda L: ("%g" % L).replace(".", "p")
rd = lambda f: list(csv.DictReader(open(f)))
COL = ["#1F2933", "#55626B", "#0E3B52", "#1B7F8C", "#C98500", "#C8413E"]   # fixed order by lambda
NAME = {1: "λ = 1", 0.1: "λ = 0.1", 0.01: "λ = 0.01", 0.001: "λ = 10⁻³", 0.0001: "λ = 10⁻⁴", 0.00001: "λ = 10⁻⁵"}
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 12, "axes.spines.top": False, "axes.spines.right": False,
                     "axes.grid": True, "grid.color": "#E3E8EB", "savefig.dpi": 200, "axes.edgecolor": "#55626B"})

# Fig 1: training accuracy vs round, corrected DDCA, all lambdas
fig, ax = plt.subplots(figsize=(9, 5))
for L, c in zip(LAMS, COL):
    T = rd(P + "C_lambda_%s.csv" % tag(L))
    ax.plot([int(r["round"]) for r in T], [100 * float(r["trainAcc"]) for r in T], color=c, lw=2.2 if L == 1e-5 else 1.6,
            ls="--" if L >= 0.1 else "-", label=NAME[L])
ax.set_xlim(1, 100); ax.set_xlabel("Learning round"); ax.set_ylabel("Training accuracy (%)")
ax.set_title("Corrected two-node DDCA: training accuracy on all 581,008 examples", loc="left", fontsize=12.5)
ax.legend(frameon=False, ncol=3, loc="lower right")
fig.tight_layout(); fig.savefig(ROOT + "/figures/fig1_training_accuracy_vs_round_all_lambdas.png"); plt.close(fig)

# Fig 2: final (round 100) accuracy vs lambda; corrected, unchanged code, held-out (software only)
S = {(r["variant"], float(r["lambda"])): r for r in rd(ROOT + "/results/SUMMARY_TABLE_train.csv")}
Ho = {float(r["lambda"]): r for r in rd(ROOT + "/results/SUMMARY_TABLE_heldout_software_only.csv")}
fig, ax = plt.subplots(figsize=(8, 4.8))
ax.plot(LAMS, [100 * float(S[("C", L)]["acc_r100"]) for L in LAMS], "o-", color="#1B7F8C", lw=2.2, ms=8, label="Corrected DDCA, training accuracy")
ax.plot(LAMS, [100 * float(S[("U", L)]["acc_r100"]) for L in LAMS], "s--", color="#55626B", lw=1.6, ms=7, label="Unchanged code (reference), training accuracy")
ax.plot(LAMS, [100 * float(Ho[L]["test_r100"]) for L in LAMS], "^:", color="#C98500", lw=1.8, ms=8, label="Corrected DDCA, held-out test (software-only, 80/20)")
for L in LAMS:
    ax.annotate("%.1f" % (100 * float(S[("C", L)]["acc_r100"])), (L, 100 * float(S[("C", L)]["acc_r100"])), (0, 9),
                textcoords="offset points", ha="center", fontsize=10.5, color="#1B7F8C")
ax.set_xscale("log"); ax.invert_xaxis(); ax.set_xlabel("λ (log scale, decreasing →)"); ax.set_ylabel("Accuracy at round 100 (%)")
ax.set_title("Accuracy after 100 rounds versus λ", loc="left", fontsize=12.5); ax.legend(frameon=False, loc="best", fontsize=10.5)
fig.tight_layout(); fig.savefig(ROOT + "/figures/fig2_final_accuracy_vs_lambda.png"); plt.close(fig)

# Fig 3: duality gap vs round (log), corrected DDCA
fig, ax = plt.subplots(figsize=(9, 4.8))
for L, c in zip(LAMS, COL):
    T = rd(P + "C_lambda_%s.csv" % tag(L))
    ax.plot([int(r["round"]) for r in T], [max(float(r["gap"]), 1e-16) for r in T], color=c, lw=1.8, ls="--" if L >= 0.1 else "-", label=NAME[L])
ax.set_yscale("log"); ax.set_xlim(1, 100); ax.set_xlabel("Learning round"); ax.set_ylabel("Duality gap P(w) − D(α)")
ax.set_title("Corrected DDCA: duality gap per round", loc="left", fontsize=12.5); ax.legend(frameon=False, ncol=3)
fig.tight_layout(); fig.savefig(ROOT + "/figures/fig3_duality_gap_vs_round.png"); plt.close(fig)
print("figures written")
