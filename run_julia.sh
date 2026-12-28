#!/usr/bin/env bash
# Run the LongTail-SWE Julia split with mini-swe-agent and the julia-daemon skill
# (JuliaDaemon.jl / `jld`, installed in base_dockerfiles/Dockerfile_julia).
#
# Usage:
#   PROVIDER=gen ./run_julia.sh
#   PROVIDER=nozomi ./run_julia.sh
#   PROVIDER=nozomi NOZOMI_MODEL=<model-id> ./run_julia.sh
#
# Why this stages a local Harbor dataset:
#   Upstream longtail-swe/longtail-swe tasks point at prebuilt swerebenchv2/*
#   images built from the old julia_base (without `jld`). This script builds a
#   local dataset view under runs/.datasets/ whose Dockerfiles keep each task's
#   exact prebuilt swerebenchv2/* image and overlay the `jld` installation from
#   the locally built JLD_BASE_IMAGE (from base_dockerfiles/Dockerfile_julia),
#   removing `docker_image` from task.toml so Harbor always builds the overlay.
#
# Note on skill & agent instructions:
#   Harbor's mini-swe-agent adapter does not support `--skill`, so JL-AGENTS.md
#   and SKILL.md are appended to the task instruction via --extra-instruction-path.
#
# Common overrides:
#   SPLIT (hard|easy), TASKS_JSON, HARBOR_CACHE_DIR, HARBOR_DATASET, DATASET_DIR,
#   JLD_BASE_IMAGE, SKILL, JL_AGENTS_FILE,
#   HOST, PORT, MODEL_ID, API_KEY,
#   OUTPUT_LIMIT, EFFORT, CONTEXT,
#   N_CONCURRENT, N_ATTEMPTS, JOB_NAME, JOBS_DIR, AGENT_SETUP_TIMEOUT_MULTIPLIER.
#   Provider-specific GEN_* and NOZOMI_* overrides are also supported.
set -euo pipefail

cd "$(dirname "$0")"

# --- Provider configuration --------------------------------------------------

PROVIDER="${PROVIDER:-}"
API_KEY="${API_KEY:-EMPTY}"
case "$PROVIDER" in
  gen)
    HOST="${GEN_HOST:-${HOST:-192.168.50.134}}"
    PORT="${GEN_PORT:-${PORT:-8080}}"
    MODEL_ID="${GEN_MODEL}"
    N_CONCURRENT="${N_CONCURRENT:-2}"
    EFFORT="${EFFORT:-xhigh}"
    OUTPUT_LIMIT="${OUTPUT_LIMIT:-32000}"
    CONTEXT="${CONTEXT:-262144}"
    ;;
  nozomi)
    HOST="${NOZOMI_HOST:-${HOST:-192.168.50.157}}"
    PORT="${NOZOMI_PORT:-${PORT:-8000}}"
    # Check http://$HOST:$PORT/v1/models when the served model changes.
    MODEL_ID="${NOZOMI_MODEL}"
    N_CONCURRENT="${N_CONCURRENT:-8}"
    EFFORT="${EFFORT:-high}"
    OUTPUT_LIMIT="${OUTPUT_LIMIT:-32768}"
    CONTEXT="${CONTEXT:-300000}"
    ;;
  *)
    echo "FATAL: set PROVIDER=gen or PROVIDER=nozomi" >&2
    exit 1
    ;;
esac

# --- Split, dataset & jld base image ----------------------------------------

SPLIT="${SPLIT:-hard}"
case "$SPLIT" in
  hard)
    TASKS_JSON="${TASKS_JSON:-data/longtail_tasks.json}"
    HARBOR_DATASET="${HARBOR_DATASET:-longtail-swe/longtail-swe}"
    ;;
  easy)
    TASKS_JSON="${TASKS_JSON:-data/longtail_easy_tasks.json}"
    HARBOR_DATASET="${HARBOR_DATASET:-longtail-swe/longtail-swe-easy}"
    ;;
  *)
    echo "FATAL: unsupported SPLIT='$SPLIT' (expected hard or easy)" >&2
    exit 1
    ;;
esac

HARBOR_CACHE_DIR="${HARBOR_CACHE_DIR:-$HOME/.cache/harbor/tasks/packages/${HARBOR_DATASET%%/*}}"
JLD_BASE_IMAGE="${JLD_BASE_IMAGE:-julia_base:v2026-07-31-julia-1.12.6-rebench-py}"
DATASET_DIR="${DATASET_DIR:-$PWD/runs/.datasets/julia-jld-$SPLIT}"
JL_AGENTS_FILE="${JL_AGENTS_FILE-JL-AGENTS.md}"

if ! docker image inspect "$JLD_BASE_IMAGE" >/dev/null 2>&1; then
  echo "FATAL: local base image '$JLD_BASE_IMAGE' not found. Build it first:" >&2
  echo "  ./build_julia_image.sh" >&2
  exit 1
fi

if ! docker run --rm --entrypoint test "$JLD_BASE_IMAGE" -x /workspace/.julia/bin/jld; then
  echo "FATAL: '$JLD_BASE_IMAGE' is missing jld. Rebuild it:" >&2
  echo "  ./build_julia_image.sh" >&2
  exit 1
fi

# Build a local Harbor dataset directory overlaying jld from JLD_BASE_IMAGE onto
# each cached task's prebuilt swerebenchv2/* image.
# Keeping DATASET_DIR under runs/ ensures `harbor job resume` can still find it.
TASK_COUNT="$(
  TASKS_JSON="$TASKS_JSON" HARBOR_CACHE_DIR="$HARBOR_CACHE_DIR" \
  HARBOR_DATASET="$HARBOR_DATASET" JLD_BASE_IMAGE="$JLD_BASE_IMAGE" \
  DATASET_DIR="$DATASET_DIR" python3 - <<'PY'
import json
import os
import re
import shutil
import sys
import tomllib
from pathlib import Path

tasks_json = Path(os.environ["TASKS_JSON"])
cache_dir = Path(os.environ["HARBOR_CACHE_DIR"])
harbor_dataset = os.environ["HARBOR_DATASET"]
jld_base = os.environ["JLD_BASE_IMAGE"]
dataset_dir = Path(os.environ["DATASET_DIR"])

tasks = [t for t in json.loads(tasks_json.read_text(encoding="utf-8")) if t.get("language") == "Julia"]
if not tasks:
    sys.exit(f"FATAL: no Julia tasks found in {tasks_json}")

missing = [t["instance_id"] for t in tasks if not (cache_dir / t["instance_id"]).is_dir()]
if missing:
    sys.exit(
        f"FATAL: {len(missing)} cached Harbor task(s) missing under {cache_dir}: "
        f"{', '.join(missing[:5])}{' ...' if len(missing) > 5 else ''}\n"
        f"Download the dataset first, e.g.: harbor download -d {harbor_dataset}"
    )

def write_if_changed(path: Path, content: str) -> None:
    if path.exists() and path.read_text(encoding="utf-8") == content:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")

def strip_docker_image(toml_text: str, instance_id: str) -> str:
    out_lines = []
    in_env = False
    for line in toml_text.splitlines(keepends=True):
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            in_env = stripped == "[environment]"
        elif in_env and re.match(r"^docker_image\s*=", stripped):
            continue
        out_lines.append(line)
    updated = "".join(out_lines)
    parsed = tomllib.loads(updated)
    if parsed.get("environment", {}).get("docker_image"):
        sys.exit(f"FATAL: failed to remove docker_image from {instance_id}/task.toml")
    return updated

dataset_dir.mkdir(parents=True, exist_ok=True)
expected_ids = {t["instance_id"] for t in tasks}
for child in list(dataset_dir.iterdir()):
    if child.name not in expected_ids:
        shutil.rmtree(child) if child.is_dir() else child.unlink()

for task in tasks:
    iid = task["instance_id"]
    versions = sorted(p for p in (cache_dir / iid).iterdir() if p.is_dir())
    if not versions:
        sys.exit(f"FATAL: no cached version directory for {iid} under {cache_dir}")
    src = versions[-1]
    dst = dataset_dir / iid
    dst.mkdir(parents=True, exist_ok=True)

    # Copy task metadata and verifier files (small; skip if already identical).
    write_if_changed(dst / "instruction.md", (src / "instruction.md").read_text(encoding="utf-8"))
    write_if_changed(dst / "task.toml", strip_docker_image((src / "task.toml").read_text(encoding="utf-8"), iid))
    for subdir in ("solution", "tests"):
        src_sub = src / subdir
        dst_sub = dst / subdir
        if src_sub.is_dir():
            if dst_sub.exists():
                shutil.rmtree(dst_sub)
            shutil.copytree(src_sub, dst_sub)

    orig_df = (src / "environment" / "Dockerfile").read_text(encoding="utf-8").strip().splitlines()
    from_lines = [l for l in orig_df if l.startswith("FROM ")]
    workdir_lines = [l for l in orig_df if l.startswith("WORKDIR ")]
    if len(from_lines) != 1 or len(workdir_lines) != 1:
        sys.exit(f"FATAL: unexpected Dockerfile layout for {iid}: {orig_df}")

    # Overlay only the JuliaDaemon artifacts from JLD_BASE_IMAGE so we preserve
    # the exact prebuilt swerebenchv2/* repo, packages, and verifier env.
    # Package and precompile dirs are content-addressed and merge cleanly.
    df_lines = [
        f"FROM {jld_base} AS jld_src",
        from_lines[0],
        "",
        "COPY --from=jld_src /workspace/.julia/bin/jld /workspace/.julia/bin/jld",
        "COPY --from=jld_src /workspace/.julia/environments/apps/JuliaDaemon /workspace/.julia/environments/apps/JuliaDaemon",
        "COPY --from=jld_src /workspace/.julia/environments/jld-v1.12 /workspace/.julia/environments/jld-v1.12",
        "COPY --from=jld_src /workspace/.julia/packages /workspace/.julia/packages",
        "COPY --from=jld_src /workspace/.julia/compiled/v1.12 /workspace/.julia/compiled/v1.12",
    ]
    agents_file_dst = dst / "environment" / "AGENTS.md"
    if agents_file_dst.exists():
        agents_file_dst.unlink()
    df_lines.extend([
        "ENV PATH=/workspace/.julia/bin:$PATH",
        workdir_lines[0],
        "",
    ])
    write_if_changed(dst / "environment" / "Dockerfile", "\n".join(df_lines))

print(len(tasks))
PY
)"

# --- Model, job & skill staging ---------------------------------------------

N_ATTEMPTS="${N_ATTEMPTS:-3}"

MODEL_SLUG="$(
  MODEL_ID="$MODEL_ID" python3 -c '
import os, re
slug = re.sub(r"[^a-z0-9]+", "-", os.environ["MODEL_ID"].lower()).strip("-")
print(slug or "model")
'
)"

JOB_NAME="${JOB_NAME:-julia-${PROVIDER}-mini-swe-agent-julia-daemon-${MODEL_SLUG}-n${N_CONCURRENT}k${N_ATTEMPTS}}"
JOBS_DIR="${JOBS_DIR:-runs/$JOB_NAME}"
# With --api-format openai_chat_completions, Harbor's litellm_model_name()
# preserves slash-containing served IDs (e.g. "Qwen/...") verbatim.
MODEL="openai/$MODEL_ID"

SKILL="${SKILL:-skills/julia-daemon}"
SKILL_FILE="$SKILL/SKILL.md"
[[ -f "$SKILL_FILE" ]] || {
  echo "FATAL: skill file '$SKILL_FILE' not found" >&2
  exit 1
}

# Harbor's mini-swe-agent adapter does not declare capabilities.skills, so pass
# JL-AGENTS.md and SKILL.md via --extra-instruction-path (as absolute paths so
# `harbor job resume` works from any directory).
EXTRA_INSTRUCTION_ARGS=()
if [[ -n "$JL_AGENTS_FILE" && -f "$JL_AGENTS_FILE" ]]; then
  EXTRA_INSTRUCTION_ARGS+=(--extra-instruction-path "$(realpath "$JL_AGENTS_FILE")")
fi
EXTRA_INSTRUCTION_ARGS+=(--extra-instruction-path "$(realpath "$SKILL_FILE")")

# Do not pass litellm_model_registry: LiteLLM drops reasoning_effort for
# registered custom openai/ models without base_model.
AGENT_KWARGS=()
if [[ -n "$EFFORT" ]]; then
  AGENT_KWARGS+=(--ak "reasoning_effort=$EFFORT")
fi
if [[ -n "$OUTPUT_LIMIT" ]]; then
  AGENT_KWARGS+=(--ak "max_tokens=$OUTPUT_LIMIT")
fi
if [[ -n "$CONTEXT" ]]; then
  # Set model.context_window directly so mini-swe-agent's compaction works for
  # custom models absent from LiteLLM's map without registering a
  # litellm_model_registry (which drops reasoning_effort).
  AGENT_KWARGS+=(--ak "config={\"model\":{\"context_window\":$CONTEXT}}")
fi

SETUP_TIMEOUT_ARGS=()
if [[ -n "${AGENT_SETUP_TIMEOUT_MULTIPLIER:-}" ]]; then
  SETUP_TIMEOUT_ARGS=(--agent-setup-timeout-multiplier "$AGENT_SETUP_TIMEOUT_MULTIPLIER")
fi

echo "split=$SPLIT julia_tasks=$TASK_COUNT job=$JOB_NAME agent=mini-swe-agent model=$MODEL base_url=http://$HOST:$PORT/v1 skill=$SKILL jld_base=$JLD_BASE_IMAGE dataset=$DATASET_DIR n=$N_CONCURRENT k=$N_ATTEMPTS effort=${EFFORT:-default} output_limit=${OUTPUT_LIMIT:-default} context=${CONTEXT:-default} agent_setup_timeout_multiplier=${AGENT_SETUP_TIMEOUT_MULTIPLIER:-default}" >&2

export OPENAI_API_KEY="$API_KEY"
exec harbor run \
  -p "$DATASET_DIR" \
  --job-name "$JOB_NAME" --jobs-dir "$JOBS_DIR" -n "$N_CONCURRENT" -k "$N_ATTEMPTS" \
  "${SETUP_TIMEOUT_ARGS[@]}" \
  "${EXTRA_INSTRUCTION_ARGS[@]}" \
  -a mini-swe-agent -m "$MODEL" \
  --api-format openai_chat_completions \
  --base-url "http://$HOST:$PORT/v1" \
  --api-key-name OPENAI_API_KEY \
  "${AGENT_KWARGS[@]}" \
  "$@"
