#!/usr/bin/env python3
"""Progress + token-usage report for run_julia.sh (Harbor) Julia jobs.

Usage:
    python3 scripts/report_julia_runs.py [runs/<job> ...]

Defaults to the Gen and Nozomi jobs launched 2026-12-31 (n=4, k=3; the
Nozomi DeepSeek run was stopped and removed, and Nozomi was relaunched with
nemochonk-nano on port 8000). Token usage is
summed from each completed trial's agent/trajectory.json final_metrics
(total_prompt_tokens / total_completion_tokens / total_cached_tokens /
total_steps); prompt tokens include cached tokens, as reported upstream.
"""
import json
import sys
from collections import Counter
from datetime import datetime, timezone
from pathlib import Path

DEFAULT_JOBS = [
    "runs/jl-gen-msa-jld-muse-glimmer-1-5-30b-qengine-n4",
    "runs/jl-nozomi-msa-jld-nemochonk-nano-n4",
]


def load_json(path):
    try:
        return json.loads(Path(path).read_text(encoding="utf-8"))
    except Exception:
        return None


def report(job: Path) -> None:
    print(f"## {job.name}")
    print(f"- dir: {job}")
    if not job.is_dir():
        print("- STATUS: MISSING (not launched yet?)")
        return
    inner = job / job.name
    job_result = load_json(inner / "result.json") if inner.is_dir() else None
    if job_result:
        stats = job_result.get("stats", {})
        print(f"- job_result: started={job_result.get('started_at')} finished={job_result.get('finished_at')} "
              f"n_total={job_result.get('n_total_trials')} completed={stats.get('n_completed_trials')} "
              f"errored={stats.get('n_errored_trials')} running={stats.get('n_running_trials')} pending={stats.get('n_pending_trials')}")
        for eval_name, ev in (stats.get("evals") or {}).items():
            means = ev.get("metrics") or [{}]
            print(f"  eval {eval_name}: n_trials={ev.get('n_trials')} n_errors={ev.get('n_errors')} mean={means[0].get('mean')}")
    else:
        print("- job_result: not written yet (Harbor writes it at job end)")

    trial_dirs = sorted(p for p in inner.iterdir() if p.is_dir()) if inner.is_dir() else []
    results = [p for p in trial_dirs if (p / "result.json").is_file()]
    print(f"- trial dirs created: {len(trial_dirs)}; with result.json: {len(results)}")

    rewards, errors, first, last = Counter(), Counter(), None, None
    tok = Counter()
    n_with_metrics = 0
    errored_trials = []
    for trial in results:
        d = load_json(trial / "result.json") or {}
        if d.get("started_at"):
            first = d["started_at"] if first is None or d["started_at"] < first else first
        if d.get("finished_at"):
            last = d["finished_at"] if last is None or d["finished_at"] > last else last
        vr = d.get("verifier_result") or {}
        if isinstance(vr, dict):
            rewards[str((vr.get("rewards") or {}).get("reward"))] += 1
        exc = d.get("exception_info") or {}
        if exc:
            errors[exc.get("exception_type", "Unknown")] += 1
            errored_trials.append((trial.name, exc.get("exception_type"), (exc.get("exception_message") or "")[:120]))
        traj = load_json(trial / "agent" / "trajectory.json") or {}
        fm = traj.get("final_metrics") or {}
        if fm:
            n_with_metrics += 1
            for key in ("total_prompt_tokens", "total_completion_tokens", "total_cached_tokens", "total_steps"):
                tok[key] += int(fm.get(key) or 0)

    if rewards:
        print(f"- rewards: {dict(sorted(rewards.items()))}")
    if errors:
        print(f"- exceptions (completed trials): {dict(errors)}")
    else:
        print("- exceptions (completed trials): none")
    for name, etype, msg in errored_trials[:20]:
        print(f"    ! {name}: {etype}: {msg}")
    print(f"- trial window: {first} .. {last}")
    print(f"- token usage: from {n_with_metrics}/{len(results)} completed trials with final_metrics")
    if tok:
        prompt, cached = tok["total_prompt_tokens"], tok["total_cached_tokens"]
        completion = tok["total_completion_tokens"]
        print(f"  prompt={prompt:,} (cached={cached:,}, uncached={prompt - cached:,}) "
              f"completion={completion:,} total(prompt+completion)={prompt + completion:,} steps={tok['total_steps']:,}")
    else:
        print("  (no completed trials with final_metrics yet)")
    print()


if __name__ == "__main__":
    print(f"Report at {datetime.now(timezone.utc).isoformat(timespec='seconds')}")
    for arg in (sys.argv[1:] or DEFAULT_JOBS):
        report(Path(arg))
