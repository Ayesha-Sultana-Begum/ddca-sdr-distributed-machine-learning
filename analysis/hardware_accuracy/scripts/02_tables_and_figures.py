"""Column names containing UNUSED_TEST refer to the never-sampled evaluation set (see VALIDATION_AND_LIMITATIONS.md).
Build the plotted-data CSVs and the four figures (READ-ONLY on all research inputs).

Inputs:
- data/per_round_hardware_models.csv and data/run_endpoints.csv, written by mlnc_extract_evaluate.m.
- The three validated noise-study pipeline outputs, used for retransmission causes and Eb/N0 estimates.
- The 11-16 N07 floor correction.
- The 11-11 software-only validation tables.

Every plotted value is written to data/plot_*.csv before it is drawn.

Usage: /usr/bin/python3 -I 02_tables_and_figures.py
"""
import csv, math, os, sys
import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

O = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# Requires the NON-PUBLIC thesis archive; set DDCA_THESIS_ARCHIVE (see README.md in the folder above).
T = os.environ["DDCA_THESIS_ARCHIVE"] + "/two_node_results"
PIPE = {
    "oct": T + "/noise_study_20261111_141641_october_final/tables",
    "nov09": T + "/NOV09_NODE_A_RESULTS_20261116_145259/noise_study_20261116_145348_nov09/tables",
    "nov16": T + "/NOV16_NOISE_COMPARISON/03_combined_analysis/noise_study_20261116_163602_nov16/tables",
}
RUN_PIPE = {"baseline": "oct", "N01": "oct", "N02": "oct", "C03": "oct", "N03": "oct",
            "C04": "nov09", "N04c": "nov09",
            "C05": "nov16", "N06": "nov16", "N07": "nov16", "N08": "nov16", "N08d": "nov16"}
CORR = T + "/NOV16_NOISE_COMPARISON/03_combined_analysis/supplementary_correction/output_final/corrected_power_ebn0.csv"
V3 = T + "/ML_VALIDATION_20261111_150517/results/V3_ddca_heldout_per_round_P0_originalPreprocessing.csv"
ORDER = ["baseline", "N01", "N02", "C03", "N03", "C04", "N04c", "C05", "N06", "N07", "N08", "N08d"]

def rd(path):
    return list(csv.DictReader(open(path)))

def wr(name, rows, fields=None):
    fields = fields or list(rows[0].keys())
    with open(os.path.join(O, "data", name), "w", newline="") as f:
        w = csv.DictWriter(f, fieldnames=fields); w.writeheader(); w.writerows(rows)

checks = []
def check(name, ok, detail):
    checks.append({"check": name, "result": "PASS" if ok else "FAIL", "detail": detail})

# ---------------- inputs ----------------
per = rd(O + "/data/per_round_hardware_models.csv")
ends = {r["runId"]: r for r in rd(O + "/data/run_endpoints.csv")}
evalsets = {r["evalSet"]: r for r in rd(O + "/data/evaluation_sets.csv")}
byrun = {k: [r for r in per if r["runId"] == k] for k in ORDER}

# ---------------- Eb/N0 per run (estimates; corrected N07) ----------------
summ = {}
for key, p in PIPE.items():
    for r in rd(p + "/run_summary.csv"):
        if RUN_PIPE.get(r["runId"]) == key:
            summ[r["runId"]] = r
corr = {r["runId"]: r for r in rd(CORR)}
ebn0 = []
for k in ORDER:
    s = summ[k]; cond = ends[k]["condition"]
    row = {"runId": k, "condition": cond, "sessionDate": ends[k]["sessionDate"],
           "committedRounds": ends[k]["committedBoth"], "EbN0_kind": "", "EbN0_median_dB_EST": "",
           "EbN0_min_dB_EST": "", "EbN0_max_dB_EST": "", "EbN0_upperBound_dB_EST": "", "nPackets": s["EbN0A_n"], "source": ""}
    if cond == "clean":
        row.update(EbN0_kind="not estimated (no added noise; receiver not noise-limited)", source="n/a")
    elif k in corr and k == "N07":
        c = corr[k]
        row.update(EbN0_kind="median estimate", EbN0_median_dB_EST=c["EbN0A_median_dB_est"], EbN0_min_dB_EST=c["EbN0A_min"],
                   EbN0_max_dB_EST=c["EbN0A_max"], source="11-16 supplementary correction (floor = configured -16 dBFS): " + CORR)
    elif s["EbN0A_median_dB_est"] not in ("", "NaN"):
        row.update(EbN0_kind="median estimate", EbN0_median_dB_EST=s["EbN0A_median_dB_est"], EbN0_min_dB_EST=s["EbN0A_min_dB_est"],
                   EbN0_max_dB_EST=s["EbN0A_max_dB_est"], source=PIPE[RUN_PIPE[k]] + "/run_summary.csv")
    else:
        row.update(EbN0_kind="upper bound only (no reply packet detected at A)", EbN0_upperBound_dB_EST=s["EbN0A_upperBound_dB_est"],
                   source=PIPE[RUN_PIPE[k]] + "/run_summary.csv")
    ebn0.append(row)
wr("ebn0_per_run_ESTIMATED.csv", ebn0)
E = {r["runId"]: r for r in ebn0}
n08 = float(E["N08"]["EbN0_median_dB_EST"]); n07 = float(E["N07"]["EbN0_median_dB_EST"]); n08d = float(E["N08d"]["EbN0_median_dB_EST"])
check("Nov 16 corrections preserved", abs(n07 - 14.11) < 0.01 and abs(n08 - 10.9) < 0.05 and abs(n08d - 19.4) < 0.05,
      "N07 %.2f dB (corrected, not pipeline 21.19), N08 %.2f dB, N08d %.2f dB" % (n07, n08, n08d))

# ---------------- retransmission causes per round ----------------
causes = []
for k in ORDER:
    rows = [r for r in rd(PIPE[RUN_PIPE[k]] + "/attempts_classified.csv") if r["runId"] == k]
    for r in rows:
        causes.append({"runId": k, "attempt": r["attempt"], "sentKind": r["sentKind"], "sentRound": r["sentRound"],
                       "cause": r["cause"], "checksumRejects": r["checksumRejects"],
                       "source": PIPE[RUN_PIPE[k]] + "/attempts_classified.csv"})
wr("attempt_causes_all_runs.csv", causes)
failed = {}
for c in causes:
    if c["cause"] != "success":
        failed.setdefault((c["runId"], int(float(c["sentRound"]))), []).append(c["cause"])

# ---------------- consistency with the validated pipelines ----------------
maxdt = maxdg = maxwall = 0.0
for k in ORDER:
    conv = {int(r["round"]): r for r in rd(PIPE[RUN_PIPE[k]] + "/convergence_per_round.csv") if r["runId"] == k}
    for r in byrun[k]:
        j = int(r["round"])
        if j == 0:
            continue
        maxdt = max(maxdt, abs(float(r["elapsed_s"]) - float(conv[j]["elapsedA_s"])))
        maxdg = max(maxdg, abs(float(r["reportedDualityGap"]) - float(conv[j]["dualityGap"])))
        maxwall = max(maxwall, abs(float(r["elapsed_s"]) - float(r["wallclock_s"])))
    check("committed rounds = pipeline (" + k + ")", len(conv) == int(ends[k]["committedBoth"]), "%d vs %s" % (len(conv), ends[k]["committedBoth"]))
check("elapsed time = pipeline elapsedA_s", maxdt < 1e-9, "max |diff| %.2e s" % maxdt)
check("reported gap = pipeline dualityGap", maxdg < 1e-12, "max |diff| %.2e" % maxdg)
check("pipeline elapsed time vs wall-clock commit timestamps", maxwall < 0.5, "max |diff| %.3f s (inter-round bookkeeping)" % maxwall)
allident = all(r["wA_bitIdenticalToBaseline"] in ("1", "true") for r in per if r["round"] != "0")
check("every committed model bit-identical to the 10-23 baseline at the same round", allident, "%d committed models" % sum(r["round"] != "0" for r in per))
agree = min(float(r["predictionAgreementAB_ALL"]) for r in per)
check("node A and node B models give identical predictions", agree == 1.0, "min agreement %.6f" % agree)
same_used = all(r["sameExamplesUsedAsBaseline"] in ("1", "true") for r in rd(O + "/data/alpha_identity_vs_baseline.csv"))
check("all runs used the same training examples per round", same_used, "alpha support identical to baseline")

# ---------------- Graph 1 data: accuracy vs round ----------------
g1 = []
for k in ORDER:
    for r in byrun[k]:
        g1.append({"runId": k, "condition": r["condition"], "round": r["round"], "state": r["state"],
                   "acc_UNUSED_TEST_pct": 100 * float(r["acc_UNUSED_TEST"]), "balAcc_UNUSED_TEST_pct": 100 * float(r["balAcc_UNUSED_TEST"]),
                   "acc_TEST_SPLIT_pct": 100 * float(r["acc_TEST_SPLIT"]), "acc_ALL_pct": 100 * float(r["acc_ALL"]),
                   "lastCommitted": "yes" if int(r["round"]) == int(ends[k]["committedBoth"]) else "",
                   "runStatus": ends[k]["statusA"], "source": "data/per_round_hardware_models.csv (hardware result MAT files)"})
wr("plot_accuracy_vs_round.csv", g1)
v3 = rd(V3)[:5]
sw = [{"round": r["round"], "softwareDDCA_testAcc_pct": 100 * float(r["testAccuracy"]),
       "note": "SOFTWARE ONLY, 11-11: trained on 80% split (m=464,807), evaluated on the full 116,201 test split", "source": V3} for r in v3]
wr("plot_software_reference_accuracy.csv", sw)
hw = {int(r["round"]): float(r["acc_UNUSED_TEST_pct"]) for r in g1 if r["runId"] == "baseline"}
complete = [k for k in ORDER if ends[k]["committedBoth"] == "5"]
for k in complete:
    assert {int(r["round"]): float(r["acc_UNUSED_TEST_pct"]) for r in g1 if r["runId"] == k} == hw
check("accuracy curves of all completed runs coincide", True, ", ".join(complete))

# ---------------- Graph 2/3 data: accuracy and gap vs elapsed time ----------------
TARGET_ROUND = 2
target_acc = hw[TARGET_ROUND]
g2 = []
for k in ORDER:
    for r in byrun[k]:
        j = int(r["round"])
        g2.append({"runId": k, "condition": r["condition"], "point": "commit" if j > 0 else "start", "round": j,
                   "elapsed_s": float(r["elapsed_s"]), "acc_UNUSED_TEST_pct": 100 * float(r["acc_UNUSED_TEST"]),
                   "reportedDualityGap": r["reportedDualityGap"] if j > 0 else "1 (initial state, computed: P(0)-D(0) = 1)",
                   "attemptsThisRound": r["attemptsA"] if j > 0 else "",
                   "failedAttemptCauses": ";".join(failed.get((k, j), [])) if j > 0 else ""})
    e = ends[k]
    if e["statusA"] == "abort":
        last = byrun[k][-1]
        g2.append({"runId": k, "condition": e["condition"], "point": "abort (end of node A protocol)", "round": int(last["round"]),
                   "elapsed_s": float(e["nodeA_protocolEnd_s"]), "acc_UNUSED_TEST_pct": 100 * float(last["acc_UNUSED_TEST"]),
                   "reportedDualityGap": last["reportedDualityGap"] if last["round"] != "0" else "1 (initial state, computed)",
                   "attemptsThisRound": "", "failedAttemptCauses": ";".join(failed.get((k, int(last["round"]) + 1), []))})
wr("plot_accuracy_and_gap_vs_elapsed_time.csv", g2)

# summary per run
summary = []
for k in ORDER:
    rows = [r for r in g2 if r["runId"] == k and r["point"] == "commit"]
    t_target = next((r["elapsed_s"] for r in rows if r["round"] == TARGET_ROUND), None)
    t5 = next((r["elapsed_s"] for r in rows if r["round"] == 5), None)
    retx = sum(int(r["attemptsThisRound"]) - 1 for r in rows)
    fc = [c for (rid, j), cs in failed.items() if rid == k for c in cs]
    summary.append({"runId": k, "condition": ends[k]["condition"], "sessionDate": ends[k]["sessionDate"],
                    "EbN0_EST": E[k]["EbN0_median_dB_EST"] or (("<= " + E[k]["EbN0_upperBound_dB_EST"][:5]) if E[k]["EbN0_upperBound_dB_EST"] else "n/a (clean)"),
                    "committedRounds": len(rows), "status": ends[k]["statusA"],
                    "retransmissionsInCommittedRounds": retx,
                    "failedAttempts_total": len(fc),
                    "failed_noise_checksum": fc.count("noise_checksum"), "failed_switching_fragment": fc.count("switching_fragment"),
                    "failed_no_reply_energy": fc.count("no_reply_energy"), "failed_other": len(fc) - fc.count("noise_checksum") - fc.count("switching_fragment") - fc.count("no_reply_energy"),
                    "time_to_round2_model_s (acc %.2f%%)" % target_acc: "%.2f" % t_target if t_target else "not reached",
                    "time_to_5_rounds_s": "%.2f" % t5 if t5 else "not reached",
                    "final_acc_UNUSED_TEST_pct": "%.2f" % rows[-1]["acc_UNUSED_TEST_pct"] if rows else "%.2f" % (100 * float(byrun[k][0]["acc_UNUSED_TEST"])),
                    "nodeA_protocolEnd_s": "%.2f" % float(ends[k]["nodeA_protocolEnd_s"])})
wr("run_summary_ml_view.csv", summary)

# ---------------- plotting style ----------------
BLUE, ORANGE, AQUA, VIOLET, RED = "#2a78d6", "#eb6834", "#1baf7a", "#6250d6", "#e34948"
INK, INK2, GRID, REF = "#0b0b0b", "#52514e", "#e4e3de", "#a8a7a0"
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 9, "axes.edgecolor": INK2, "axes.labelcolor": INK,
                     "xtick.color": INK2, "ytick.color": INK2, "axes.spines.top": False, "axes.spines.right": False,
                     "axes.grid": True, "grid.color": GRID, "grid.linewidth": 0.6, "figure.facecolor": "white",
                     "axes.facecolor": "white", "savefig.dpi": 300, "lines.linewidth": 2})

def label(k):
    e = E[k]
    if ends[k]["condition"] == "clean":
        return "%s · clean · %s" % (k, ends[k]["sessionDate"][5:])
    db = ends[k]["condition"].replace("noise_", "")
    eb = ("%.1f dB" % float(e["EbN0_median_dB_EST"])) if e["EbN0_median_dB_EST"] else ("≤ %.1f dB" % float(e["EbN0_upperBound_dB_EST"]))
    return "%s · %s · Eb/N0 %s est. · %s" % (k, db.replace("dBFS", " dBFS"), eb, ends[k]["sessionDate"][5:])

maj = 100 * float(evalsets["UNUSED_TEST"]["majorityAccuracy"])
ref = 100 * float(evalsets["UNUSED_TEST"]["referenceSVM_11_11_software"])

# ---------------- Figure 1 ----------------
fig, ax = plt.subplots(figsize=(6.5, 4.2))
rr = sorted(hw)
ax.plot(rr, [hw[r] for r in rr], color=BLUE, marker="o", ms=6, zorder=3,
        label="Hardware DDCA, all 8 completed runs (C03, C04, C05, N02, N06, N07, N08d, 10-23 baseline):\nidentical committed models, so the 8 curves coincide exactly")
ax.plot([int(r["round"]) for r in sw], [r["softwareDDCA_testAcc_pct"] for r in sw], color=INK2, ls="--", lw=1.5, marker="s", ms=4,
        label="Software-only DDCA (11-11 validation): trained on the 80% split, full test split;\nnot directly comparable (different training set and m)")
ab = [k for k in ORDER if ends[k]["statusA"] == "abort"]
y1 = hw[1]; y0 = hw[0]
ax.plot([1], [y1], marker="X", ms=11, color=RED, ls="none", zorder=4, label="Hardware run stopped (abort): last committed model")
ax.plot([0], [y0], marker="X", ms=11, color=RED, ls="none", zorder=4)
ax.annotate("N01 stopped after round 1", (1, y1), (1.35, 56.6), color=INK, fontsize=8, arrowprops=dict(arrowstyle="-", color=INK2, lw=0.8))
ax.annotate("N03, N04c, N08: no round committed (model stays w = 0)", (0, y0), (0.35, 49.0), color=INK, fontsize=8, arrowprops=dict(arrowstyle="-", color=INK2, lw=0.8))
ax.axhline(maj, color=REF, lw=1); ax.text(5.05, maj + 0.3, "majority class %.1f%%" % maj, va="bottom", fontsize=8, color=INK2)
ax.axhline(ref, color=REF, lw=1); ax.text(5.05, ref, "reference linear SVM %.1f%%\n(software, 11-11)" % ref, va="center", fontsize=8, color=INK2)
for r in rr:
    if r > 0:
        ax.text(r, hw[r] + 1.0, "%.1f" % hw[r], ha="center", fontsize=8, color=INK)
ax.set_xlim(-0.3, 6.6); ax.set_ylim(48, 80); ax.set_xticks(range(6))
ax.set_xlabel("Communication round (committed)")
ax.set_ylabel("Accuracy on never-sampled training examples (%)")
ax.set_title("Classification accuracy vs. communication round (two-node USRP hardware)", fontsize=10, loc="left")
ax.legend(loc="center left", fontsize=7, frameon=False, bbox_to_anchor=(0.0, 0.62))
fig.text(0.01, 0.005, "Evaluation set: 97,870 training examples never sampled by the coordinate updates (alpha_i = 0 in every run), within the 11-11 test split.\nNOT an independent held-out test set. Round 0 = initial model w = 0 (predicts +1). λ = 1 in all runs.",
         fontsize=6.5, color=INK2)
fig.tight_layout(rect=(0, 0.05, 1, 1))
fig.savefig(O + "/CLASSIFICATION_ACCURACY_VS_ROUNDS.png"); plt.close(fig)

# ---------------- Figures 2 and 3: small multiples ----------------
base_pts = [(r["elapsed_s"], r["acc_UNUSED_TEST_pct"], r["reportedDualityGap"]) for r in g2 if r["runId"] == "baseline"]
def small_multiples(metric, fname, ylabel, title, ylim, yfmt):
    fig, axes = plt.subplots(3, 4, figsize=(11, 7.6), sharex=True, sharey=True)
    for ax, k in zip(axes.ravel(), ORDER):
        pts = [r for r in g2 if r["runId"] == k]
        def val(r):
            v = r[metric]
            return float(v) if not isinstance(v, str) or not v.startswith("1 (") else 1.0
        # reference: 10-23 baseline (no retransmissions)
        bx = [p[0] for p in base_pts] + [base_pts[-1][0]]
        bvals = [val({metric: p[1] if metric.startswith("acc") else p[2]}) for p in base_pts]
        ax.step([p[0] for p in base_pts], bvals, where="post", color=REF, lw=1.4, ls="--", zorder=1)
        commits = [r for r in pts if r["point"] in ("start", "commit")]
        xs = [r["elapsed_s"] for r in commits]; ys = [val(r) for r in commits]
        ax.step(xs, ys, where="post", color=BLUE, lw=2, zorder=3)
        for r in commits:
            if r["point"] == "commit":
                retx = int(r["attemptsThisRound"]) - 1
                ax.plot(r["elapsed_s"], val(r), marker="o", ms=5.5, color=ORANGE if retx else BLUE,
                        mfc="white" if retx else BLUE, mew=1.8, zorder=4)
        stop = [r for r in pts if r["point"].startswith("abort")]
        if stop:
            s = stop[0]
            ax.plot([xs[-1], s["elapsed_s"]], [ys[-1], ys[-1]], color=BLUE, lw=1.4, ls=":", zorder=2)
            ax.plot(s["elapsed_s"], ys[-1], marker="X", ms=9, color=RED, zorder=5)
            nc = int(ends[k]["committedBoth"])
            ax.annotate("abort, %d/5 committed" % nc, (s["elapsed_s"], ys[-1]), (-4, 8 if metric.startswith("acc") else -16), textcoords="offset points", ha="right",
                        fontsize=7, color=INK)
        else:
            ax.annotate("5/5 at %.0f s" % xs[-1], (xs[-1], ys[-1]), (0, 8) if metric.startswith("acc") else (2, -12),
                        textcoords="offset points", ha="center", fontsize=7, color=INK)
        sm = next(x for x in summary if x["runId"] == k)
        fa = int(sm["failedAttempts_total"])
        txt = "failed attempts: %d" % fa
        if fa:
            parts = [("checksum (noise)", sm["failed_noise_checksum"]), ("switch-over", sm["failed_switching_fragment"]),
                     ("no reply energy", sm["failed_no_reply_energy"]), ("other", sm["failed_other"])]
            txt += "\n" + ", ".join("%s %s" % (a, b) for a, b in parts if int(b))
        ax.text(0.98, 0.24 if metric.startswith("acc") else 0.47, txt, transform=ax.transAxes, ha="right",
                va="bottom", fontsize=6.5, color=INK2)
        ax.set_title(label(k), fontsize=7.3, loc="left", color=INK)
        ax.set_ylim(*ylim); ax.set_xlim(-10, 400)
        ax.yaxis.set_major_formatter(matplotlib.ticker.FormatStrFormatter(yfmt))
    for ax in axes[-1]:
        ax.set_xlabel("Elapsed time at node A (s)")
    for ax in axes[:, 0]:
        ax.set_ylabel(ylabel)
    from matplotlib.lines import Line2D
    h = [Line2D([], [], color=BLUE, lw=2, marker="o", ms=5, label="this run: committed model (step = model in force)"),
         Line2D([], [], color=ORANGE, lw=0, marker="o", mfc="white", mew=1.8, ms=6, label="round needed retransmission(s)"),
         Line2D([], [], color=BLUE, lw=1.4, ls=":", label="no further commit until stop"),
         Line2D([], [], color=RED, lw=0, marker="X", ms=8, label="run stopped (abort)"),
         Line2D([], [], color=REF, lw=1.4, ls="--", label="10-23 clean baseline (reference)")]
    fig.legend(handles=h, loc="lower center", ncol=5, fontsize=7.5, frameon=False, bbox_to_anchor=(0.5, 0.0))
    fig.suptitle(title, x=0.01, ha="left", fontsize=11)
    fig.tight_layout(rect=(0, 0.04, 1, 0.97))
    fig.savefig(O + "/" + fname); plt.close(fig)

small_multiples("acc_UNUSED_TEST_pct", "CLASSIFICATION_ACCURACY_VS_TIME.png", "Accuracy, never-sampled examples (%)",
                "Classification accuracy vs. elapsed time, every valid two-node hardware run (one trial per condition; Eb/N0 values are estimates)",
                (48, 68), "%.0f")
small_multiples("reportedDualityGap", "REPORTED_DUALITY_GAP_VS_TIME.png", "Reported duality gap",
                "Reported duality gap P~(w) − D(α) vs. elapsed time (pipeline definition; tracks the fraction of examples visited, not accuracy)",
                (0.82, 1.01), "%.2f")

# ---------------- Figure 2b: Nov 16 overlay (same session, most comparable) ----------------
fig, ax = plt.subplots(figsize=(6.5, 4.0))
cols = {"C05": INK2, "N07": AQUA, "N06": BLUE, "N08d": VIOLET, "N08": RED}
ov = []
for k in ["C05", "N07", "N06", "N08d", "N08"]:
    pts = [r for r in g2 if r["runId"] == k]
    commits = [r for r in pts if r["point"] in ("start", "commit")]
    xs = [r["elapsed_s"] for r in commits]; ys = [r["acc_UNUSED_TEST_pct"] for r in commits]
    ax.step(xs, ys, where="post", color=cols[k], lw=2 if k != "C05" else 1.6, ls="-" if k != "C05" else "--")
    for r in commits[1:]:
        retx = int(r["attemptsThisRound"]) - 1
        ax.plot(r["elapsed_s"], r["acc_UNUSED_TEST_pct"], "o", ms=5, color=cols[k], mfc="white" if retx else cols[k], mew=1.6)
    stop = [r for r in pts if r["point"].startswith("abort")]
    if stop:
        ax.plot([xs[-1], stop[0]["elapsed_s"]], [ys[-1]] * 2, color=cols[k], ls=":", lw=1.5)
        ax.plot(stop[0]["elapsed_s"], ys[-1], "X", ms=9, color=cols[k])
        ax.text(stop[0]["elapsed_s"] - 3, ys[-1] - 1.1, "N08 abort, 0/5 committed", ha="right", fontsize=7.5, color=INK)
        lastx = stop[0]["elapsed_s"]
    else:
        lastx = xs[-1]
        ax.text(xs[-1] + 3, ys[-1] - 0.2 + {"C05": 0.9, "N07": -0.9, "N06": 0.9, "N08d": -0.9}[k], k, fontsize=7.5, color=INK)
    ov += [dict(r, runId=k) for r in pts]
ax.set_xlim(-5, 245); ax.set_ylim(48, 68)
ax.set_xlabel("Elapsed time at node A (s)"); ax.set_ylabel("Accuracy on never-sampled training examples (%)")
ax.set_title("Same session (11-16): accuracy vs. elapsed time", fontsize=10, loc="left")
from matplotlib.lines import Line2D
lab = {"C05": "C05 clean", "N07": "N07 −16 dBFS, 14.1 dB est.", "N06": "N06 −18 dBFS, 15.2 dB est.",
       "N08d": "N08d −12 dBFS, 19.4 dB est. (stronger link)", "N08": "N08 −12 dBFS, 10.9 dB est."}
ax.legend(handles=[Line2D([], [], color=cols[k], lw=2, ls="--" if k == "C05" else "-", label=lab[k]) for k in cols] +
          [Line2D([], [], color=INK2, lw=0, marker="o", mfc="white", mew=1.6, label="round with a retransmission")],
          fontsize=7, frameon=False, loc="center right", bbox_to_anchor=(1.0, 0.42))
fig.tight_layout(); fig.savefig(O + "/CLASSIFICATION_ACCURACY_VS_TIME_NOV16_SESSION.png"); plt.close(fig)

# ---------------- Figure 4: learning progress vs estimated Eb/N0 ----------------
noisy = [k for k in ORDER if ends[k]["condition"] != "clean"]
g4 = []
for k in noisy:
    e = E[k]; s = next(x for x in summary if x["runId"] == k)
    g4.append({"runId": k, "sessionDate": e["sessionDate"], "condition": e["condition"],
               "EbN0_kind": e["EbN0_kind"], "EbN0_median_dB_EST": e["EbN0_median_dB_EST"], "EbN0_min_dB_EST": e["EbN0_min_dB_EST"],
               "EbN0_max_dB_EST": e["EbN0_max_dB_EST"], "EbN0_upperBound_dB_EST": e["EbN0_upperBound_dB_EST"],
               "committedRounds_MEASURED": s["committedRounds"],
               "time_to_round2_model_s_MEASURED": s["time_to_round2_model_s (acc %.2f%%)" % target_acc],
               "time_to_5_rounds_s_MEASURED": s["time_to_5_rounds_s"]})
clean_t = [float(next(x for x in summary if x["runId"] == k)["time_to_5_rounds_s"]) for k in ORDER if ends[k]["condition"] == "clean"]
clean_t2 = [float(next(x for x in summary if x["runId"] == k)["time_to_round2_model_s (acc %.2f%%)" % target_acc]) for k in ORDER if ends[k]["condition"] == "clean"]
wr("plot_learning_progress_vs_ebn0.csv", g4)
wr("plot_clean_reference_times.csv", [{"runId": k, "time_to_round2_model_s": a, "time_to_5_rounds_s": b}
                                      for k, a, b in zip([k for k in ORDER if ends[k]["condition"] == "clean"], clean_t2, clean_t)])

fig, (a1, a2) = plt.subplots(1, 2, figsize=(10, 4.0))
for r in g4:
    nc = int(r["committedRounds_MEASURED"])
    if r["EbN0_median_dB_EST"]:
        x = float(r["EbN0_median_dB_EST"]); lo = float(r["EbN0_min_dB_EST"]); hi = float(r["EbN0_max_dB_EST"])
        a1.errorbar(x, nc, xerr=[[x - lo], [hi - x]], fmt="o" if nc == 5 else "X", ms=7 if nc == 5 else 9,
                    color=BLUE if nc == 5 else RED, ecolor=INK2, elinewidth=1, capsize=3, zorder=3)
    else:
        x = float(r["EbN0_upperBound_dB_EST"])
        a1.annotate("", (x - 2.2, nc), (x, nc), arrowprops=dict(arrowstyle="->", color=INK2, lw=1))
        a1.plot(x, nc, "X", ms=9, color=RED, zorder=3)
    off = {"N01": (6, 6), "N02": (-6, -14), "N03": (4, 7), "N04c": (4, -13), "N06": (-6, -14), "N07": (-26, 6), "N08": (6, -12), "N08d": (-8, 6)}[r["runId"]]
    a1.annotate(r["runId"] + (" (≤, upper bound)" if not r["EbN0_median_dB_EST"] else ""), (x, nc), off, textcoords="offset points", fontsize=7.5, color=INK)
a1.set_xlim(-4, 22); a1.set_ylim(-0.6, 5.8); a1.set_yticks(range(6))
a1.set_xlabel("Estimated Eb/N0 at node A (dB)  [ESTIMATE]"); a1.set_ylabel("Committed learning rounds (of 5)  [MEASURED]")
a1.set_title("(a) Did training complete?", fontsize=9.5, loc="left")
for r in g4:
    t = r["time_to_5_rounds_s_MEASURED"]
    if not r["EbN0_median_dB_EST"]:
        continue
    x = float(r["EbN0_median_dB_EST"]); lo = float(r["EbN0_min_dB_EST"]); hi = float(r["EbN0_max_dB_EST"])
    if t == "not reached":
        a2.plot(x, 395, "X", ms=9, color=RED, zorder=3, clip_on=False)
    else:
        a2.errorbar(x, float(t), xerr=[[x - lo], [hi - x]], fmt="o", ms=7, color=BLUE, ecolor=INK2, elinewidth=1, capsize=3, zorder=3)
        a2.annotate(r["runId"], (x, float(t)), (6, -3) if r["runId"] != "N02" else (8, -14), ha="left", textcoords="offset points", fontsize=7.5, color=INK)
a2.text(11.8, 395, "N01, N08: never completed (aborted)", va="center", fontsize=7.5, color=INK)
a2.axhspan(min(clean_t), max(clean_t), color=GRID, zorder=0)
a2.text(-3.5, max(clean_t) + 6, "range of the 4 clean runs (%.0f–%.0f s;\nC03 and C04 had retransmissions too)" % (min(clean_t), max(clean_t)), fontsize=7, color=INK2)
a2.set_xlim(-4, 22); a2.set_ylim(0, 410)
a2.set_xlabel("Estimated Eb/N0 at node A (dB)  [ESTIMATE]"); a2.set_ylabel("Time to commit all 5 rounds (s)  [MEASURED]")
a2.set_title("(b) How long did training take?", fontsize=9.5, loc="left")
fig.suptitle("Learning progress vs. estimated link quality: noisy hardware runs, one trial each, no trend fitted", x=0.01, ha="left", fontsize=10.5)
fig.text(0.01, 0.01, "Bars: min–max per-packet estimate. N03 and N04c: no reply packet was detected, so only an upper bound exists (arrow). "
         "N07 uses the corrected 14.1 dB.\nN08d is not a controlled repeat of N08 (link 8–15 dB stronger). Panel (b) omits N03 and N04c (no Eb/N0 point estimate; 0 rounds committed).", fontsize=6.5, color=INK2)
fig.tight_layout(rect=(0, 0.06, 1, 0.95))
fig.savefig(O + "/LEARNING_PROGRESS_VS_EBN0.png"); plt.close(fig)

# ---------------- verification of figures against CSVs ----------------
re_rows = rd(O + "/data/plot_accuracy_and_gap_vs_elapsed_time.csv")
check("every plotted time/accuracy point has a CSV row", len(re_rows) == len(g2), "%d rows" % len(re_rows))
wr("VERIFICATION_CHECKS.csv", checks)
for c in checks:
    print(c["result"], c["check"], "|", c["detail"])
print("target accuracy for time-to-target: round-%d model, %.2f%%" % (TARGET_ROUND, target_acc))
sys.exit(0 if all(c["result"] == "PASS" for c in checks) else 1)
