# LongTail-SWE — Julia Hard Split: Leaderboard

Benchmark: **LongTail-SWE** (`longtail-swe/longtail-swe`), **hard** split, the 27 Julia tasks = **81 trials** (27 tasks × k=3 attempts). Reward is binary (0/1) from each task's verifier; `mean` is the average reward over graded trials and `pass@k` is the chance a task is solved within k of its 3 attempts (harbor's unbiased estimator, recomputed uniformly for every run from per-trial `result.json`; for fully-settled runs pass@1 ≡ mean).

Runs are ordered by **mean reward**. Existing run #1 used `opencode-v2`; ther unner now defaults to `mini-swe-agent`.
**Date** is the UTC date range spanned by the run's trials (earliest `started_at` to latest `finished_at`), as computed by `scripts/leaderboard_metrics.py`.

## Leaderboard

| # | Run | Date | Model (effort) | Skill | Mean | pass@1 | pass@2 | pass@3 | Errors | Graded |
|---|-----|------|----------------|-------|-----:|-------:|-------:|-------:|-------:|-------:|
| 1 | `julia-nozomi-opencode-repld-nemochonknano-n4k3` | 2026-12-18 – 2026-12-19 | nozomi/nemochonk-nano (high) | **repld** | 0.850 | 0.840 | 0.914 | 0.926 | 40 | 80 |

## Notes

- Hosts: `gen` = RTX 4090; `nozomi` = DGX Spark.
- Raw per-trial results live under `runs/<job>/<job>/*/result.json`; the runner
  `run_julia.sh` (`PROVIDER=gen` / `PROVIDER=nozomi`) defaults to **mini-swe-agent**.
- Runs #2–#7 (2026-12-15 – 2026-12-28) and the partial 2026-12-28 `julia-daemon`
  n4k3 run were removed as invalid: the persistent Julia session (`repld`/`jld`)
  was not available in their task images, so agents fell back to raw `julia`.
