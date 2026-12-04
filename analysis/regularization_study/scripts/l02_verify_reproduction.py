"""Re-check of the two 'U reproduces 11-25 baseline' checks in VALIDATION_CHECKS.csv.
l02_run.m compared an in-memory double with the value read back from the 11-25 CSV text; writetable stores ~15
significant digits, so isequal failed even though the runs agree. This re-check compares the exact number of
correctly classified examples, round(acc * 581008), per round, using both CSV files. Reads results only."""
import csv, os
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PREV = (os.environ.get("DDCA_PRIVATE_RESULTS_DIR") or os.path.join(os.path.dirname(os.path.dirname(ROOT)), "external", "saved_results")) + "/"
M = 581008
out = [("check", "result", "detail")]
for L, new, old in [("1", "U_lambda_1.csv", "R1_ORIG_L1_per_round.csv"), ("0.1", "U_lambda_0p1.csv", "R2_ORIG_L01_per_round.csv")]:
    a = [round(float(r["trainAcc"]) * M) for r in csv.DictReader(open(ROOT + "/results/per_lambda/" + new))]
    b = [round(float(r["trainAccA"]) * M) for r in csv.DictReader(open(PREV + old))]
    ok = len(a) == len(b) == 100 and a == b
    out.append(("U lambda=%s reproduces the 11-25 baseline: identical correct-example counts in all 100 rounds" % L,
                "PASS" if ok else "FAIL", "rounds compared %d; first/last counts %d/%d" % (len(a), a[0], a[-1])))
w = csv.writer(open(ROOT + "/results/VALIDATION_CHECKS_reproduction_recheck.csv", "w", newline="")); w.writerows(out)
for r in out: print(r)
