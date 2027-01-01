# LongTail-SWE — Julia Hard Split: Leaderboard

Benchmark: **LongTail-SWE** (`longtail-swe/longtail-swe`), **hard** split, the 27 Julia tasks = **81 trials** (27 tasks × k=3 attempts). Reward is binary (0/1) from each task's verifier; `mean` is the average reward over graded trials and `pass@k` is the chance a task is solved within k of its 3 attempts (harbor's unbiased estimator, recomputed uniformly for every run from per-trial `result.json`; for fully-settled runs pass@1 ≡ mean).

Runs are ordered by **mean reward**. All runs use `mini-swe-agent` with the `julia-daemon` (`jld`) skill.
**Date** is the UTC date range spanned by the run's trials (earliest `started_at` to latest `finished_at`), as computed by `scripts/leaderboard_metrics.py`.

## Leaderboard

| # | Run | Date | Model (effort) | Mean | pass@1 | pass@2 | pass@3 | Errors | Graded |
|---|-----|------|----------------|-----:|-------:|-------:|-------:|-------:|-------:|
| 1 | `jl-nozomi-msa-jld-nemochonk-nano-n4` | 2026-12-31 – 2027-01-01 | nozomi/nemochonk-nano (high) | 0.901 | 0.901 | 0.951 | 0.963 | 14 | 81 |
| 2 | `jl-gen-msa-jld-muse-glimmer-1-5-n3` | 2026-12-29 | gen/muse-glimmer-1.5 (xhigh) | 0.827 | 0.827 | 0.864 | 0.889 | 5 | 81 |
| 3 | `jl-gen-msa-jld-muse-glimmer-1-5-30b-qengine-n4` | 2026-12-31 – 2027-01-01 | gen/muse-glimmer-1.5-30b-qengine (xhigh) | 0.802 | 0.802 | 0.852 | 0.889 | 4 | 81 |
| 4 | `jl-nozomi-msa-jld-qwen4-35b-a3b-n4` | 2026-12-29 | nozomi/Qwen4-35B-A3B (high) | 0.637 | 0.630 | 0.728 | 0.778 | 26 | 80 |

## Notes

- Hosts: `gen` = RTX 4090; `nozomi` = DGX Spark.
- Raw per-trial results live under `runs/<job>/<job>/*/result.json`; the runner
  `run_julia.sh` (`PROVIDER=gen` / `PROVIDER=nozomi`) defaults to **mini-swe-agent**.
