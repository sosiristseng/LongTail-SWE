# LongTail-SWE — Julia Hard Split: Leaderboard

Benchmark: **LongTail-SWE** (`longtail-swe/longtail-swe`), **hard** split, the 27 Julia tasks = **81 trials** (27 tasks × k=3 attempts). Reward is binary (0/1) from each task's verifier; `mean` is the average reward over graded trials and `pass@k` is the chance a task is solved within k of its 3 attempts (harbor's unbiased estimator, recomputed uniformly for every run from per-trial `result.json`; for fully-settled runs pass@1 ≡ mean).

Runs are ordered by **mean reward**. All runs use `mini-swe-agent` with the `julia-daemon` (`jld`) skill.
**Date** is the UTC date range spanned by the run's trials (earliest `started_at` to latest `finished_at`), as computed by `scripts/leaderboard_metrics.py`.

## Leaderboard

| # | Run | Date | Model (effort) | Mean | pass@1 | pass@2 | pass@3 | Errors | Graded |
|---|-----|------|----------------|-----:|-------:|-------:|-------:|-------:|-------:|
| 1 | `jl-nozomi-msa-jld-nemochonk-nano-n4` | 2026-12-31 – 2027-01-01 | nozomi/nemochonk-nano (high) | 0.901 | 0.901 | 0.951 | 0.963 | 14 | 81 |
| 2 | `jl-gen-msa-jld-muse-glimmer-1-5-n3` | 2026-12-29 | gen/muse-glimmer-1.5 (xhigh) | 0.827 | 0.827 | 0.864 | 0.889 | 5 | 81 |
| 3 | `jl-gen-msa-jld-muse-glimmer-1-5-30b-qengine-n4` | 2026-12-31 | gen/muse-glimmer-1.5-30b-qengine (xhigh) | 0.800 | 0.790 | 0.852 | 0.889 | 5 | 80 |
| 4 | `jl-nozomi-msa-jld-qwen4-35b-a3b-n4` | 2026-12-29 | nozomi/Qwen4-35B-A3B (high) | 0.637 | 0.630 | 0.728 | 0.778 | 26 | 80 |

## Notes

- Hosts: `gen` = RTX 4090; `nozomi` = DGX Spark.
- Raw per-trial results live under `runs/<job>/<job>/*/result.json`; the runner
  `run_julia.sh` (`PROVIDER=gen` / `PROVIDER=nozomi`) defaults to **mini-swe-agent**.
- The 2026-12-15 – 2026-12-28 runs and the partial 2026-12-28 `julia-daemon` n4k3 run were removed as invalid: the persistent Julia session (`repld`/`jld`) was not available in their task images, so agents fell back to raw `julia`.
- Runs #1 (nozomi/nemochonk-nano, n=4 k=3, context 524288, port 8000), #2 (gen, n=3 k=3, context 393216), #3 (gen, n=4 k=3, context 307200) and #4 (nozomi, n=4 k=3, context 393216) all ran against the upstream stock images with `jld` (`JLD_REV=f05c9dfd`). Their errors are dominated by `AgentTimeoutError` (the 3600 s per-trial agent limit) on the hardest tasks — 12 of 14 in run #1, 4 of 5 in run #2, 4 of 5 in run #3, 19 of 26 in run #4 — plus a few `NonZeroAgentExitCodeError` (agent process killed, exit 137) and one misclassified `AgentAuthenticationError` (an agent `git` command hit GitHub's credential prompt inside the task image) in run #4, one `NetworkConnectionError` in run #3 (the agent-setup `curl` install of `uv` failed, leaving that trial ungraded), and two `NetworkConnectionError`s in run #1 (`cossio__restrictedboltzmannmachi` and `quantumkithub__tensorkit`, agent-setup command failed). Concurrency (`n`) does not affect the metrics; it only sets how many trials run at once.
