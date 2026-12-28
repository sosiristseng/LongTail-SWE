#!/usr/bin/env python3
"""Compute RESULTS.md leaderboard metrics for a harbor run.

Reads the per-trial ``result.json`` files under a run's inner job directory and
prints the columns used by RESULTS.md:

- mean: average reward over graded trials (trials with a recorded verifier reward).
- pass@k: harbor's unbiased estimator with the uniform n=3 convention, averaged
  over the tasks. Every task is treated as having exactly 3 attempts; any attempt
  that was not run or not graded counts as a failure. c_t = number of passing
  (reward == 1.0) trials of task t::

      pass@k = mean_t [ 1 - C(3 - c_t, k) / C(3, k) ]

  For fully settled runs (every trial graded) this makes pass@1 == mean.
- errors: trials carrying ``exception_info``.
- graded: trials with a recorded reward.
- date: UTC date range spanned by the run, from the earliest trial
  ``started_at`` to the latest trial ``finished_at``; a single date when
  the run falls on one UTC day.

Usage::

    python3 scripts/leaderboard_metrics.py runs/<job>/<job>

The convention was validated against every row of RESULTS.md as of 2026-12-24
(including the unsettled nemochonknano run, whose pass@1 = 0.840 requires the
uniform n=3 treatment of its one ungraded trial).
"""
import json
import sys
from collections import defaultdict
from math import comb
from pathlib import Path

N_ATTEMPTS = 3


def pass_at_k(n: int, c: int, k: int) -> float:
    if n - c < k:
        return 1.0
    return 1.0 - comb(n - c, k) / comb(n, k)


def run_date(started: list[str], finished: list[str]) -> str:
    if not started:
        return "—"
    first = min(started)[:10]
    last = max(finished)[:10] if finished else first
    return first if first == last else f"{first} – {last}"


def metrics(run_dir: Path) -> dict:
    passes = defaultdict(int)  # task -> number of passing trials
    seen_tasks = set()          # any task with at least one trial dir
    n_errors = 0
    rewards = []
    started: list[str] = []
    finished: list[str] = []
    for f in sorted(run_dir.glob("*/result.json")):
        t = json.loads(f.read_text())
        task = t["task_name"]
        seen_tasks.add(task)
        if t.get("started_at"):
            started.append(t["started_at"])
        if t.get("finished_at"):
            finished.append(t["finished_at"])
        if t.get("exception_info"):
            n_errors += 1
        r = ((t.get("verifier_result") or {}).get("rewards") or {}).get("reward")
        if r is None:
            continue
        rewards.append(r)
        if r == 1.0:
            passes[task] += 1

    mean = sum(rewards) / len(rewards) if rewards else 0.0
    out = {"date": run_date(started, finished), "mean": mean,
           "graded": len(rewards), "errors": n_errors,
           "tasks": len(seen_tasks)}
    for k in (1, 2, 3):
        vals = [pass_at_k(N_ATTEMPTS, passes.get(task, 0), k)
                for task in seen_tasks]
        out[f"pass@{k}"] = sum(vals) / len(vals) if vals else 0.0
    return out


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__, file=sys.stderr)
        return 2
    for arg in sys.argv[1:]:
        m = metrics(Path(arg))
        print(arg)
        print(f"  date={m['date']} mean={m['mean']:.3f} "
              f"pass@1={m['pass@1']:.3f} pass@2={m['pass@2']:.3f} "
              f"pass@3={m['pass@3']:.3f} "
              f"errors={m['errors']} graded={m['graded']} tasks={m['tasks']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
