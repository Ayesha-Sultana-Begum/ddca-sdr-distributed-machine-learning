# Math notes

## Problem

Covtype rows are normalized so that ‖xᵢ‖ = 1, with labels yᵢ ∈ {−1, +1}, m = 581,008 and n = 54.
The upstream code scales the data as `A_i = y_i x_i / (λ m)`, with λ = 1.

| | Formula (upstream `standard_CoCoA.m`, lines 34–35) |
|---|---|
| Primal | P(w) = (λ/2)‖w‖² + (1/m) Σᵢ max(0, 1 − A_iᵀw) |
| Dual | D(α) = Σᵢ αᵢ − (1/2λ)‖Aα‖²,  0 ≤ αᵢ ≤ 1/m |
| Duality gap | P(w) − D(α) |

`local_SVM` performs H = 10,000 exact coordinate-ascent steps on D for λ = 1, and keeps every αᵢ in
[0, 1/m]. Its step uses λ⁴ and adds `A_i Δα` to w, which is exact only for λ = 1. λ = 1 is used throughout.

## Update rule (upstream, unchanged)

```
every worker k:  [Δα_k, Δw_k] = local_SVM(w, α_k, ..., H)
                 α_k ← α_k + Δα_k                     (full local step)
aggregator:      w ← w + (Δw_1 + ... + Δw_K) / K      (averaged)
```

Because Δw_k = A_k Δα_k and both start at zero, this rule keeps **w = A·α / K** exactly after every
round. The CoCoA paper (Jaggi et al., β = 1) scales both α and w by 1/K and keeps w = A·α. The upstream rule
was **not** changed; the relation is checked numerically in three-node test T11 (relative error 1.4 × 10⁻¹⁴).

**The gap is still a valid duality gap.** Every α stays feasible, so P(w) ≥ D(α) for any w (weak
duality). The gap splits exactly into a hinge-slack part and (λ/2)‖w − Aα/λ‖². With this data scaling the
second part is about 10⁻¹⁶, which is negligible compared with the gap.

## Two gap formulas in the results

| Results | Primal used |
|---|---|
| Three-node software (`results/three_node_software/`) | Upstream `P(w)` above |
| Two-node hardware, simulation and noise study | `P₂(w) = (λ/2)‖w‖² + (1/m) Σ max(0, 1 − λ m A_iᵀw)`, from the two-PC result-combining script used during the thesis |

Only `P` is the dual pair of `D`. Over five rounds the two formulas differ by less than 10⁻⁹. `rounds.csv` in
the three-node results has both columns (`dualityGap`, `gapTwoNodeFormula`).

## Partitions

Contiguous blocks, following the upstream pattern `(k−1)·round(m/K)+1 : k·round(m/K)`, with the last worker
running to m.

| K | Partitions |
|---|---|
| 2 | A 1–290,504; B 290,505–581,008 |
| 3 | A 1–193,669; B 193,670–387,338; C 387,339–581,008 |
