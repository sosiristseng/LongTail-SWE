#!/usr/bin/env bash
# Run the LongTail-SWE Julia split with mini-swe-agent and the julia-daemon skill
# (JuliaDaemon.jl / `jld`).
#
# Usage:
#   PROVIDER=gen ./run_julia.sh
#   PROVIDER=nozomi ./run_julia.sh
#   PROVIDER=nozomi NOZOMI_MODEL=<model-id> ./run_julia.sh
#
# How stock images are used:
#   Runs directly against the upstream Harbor dataset (-d "$HARBOR_DATASET")
#   and its prebuilt stock swerebenchv2/* images, filtered to Julia tasks via
#   -i (unless you pass -i/--include-task-name/-t/--task yourself). No local
#   dataset overlay or custom Julia base image is built.
#   - `jld` install and `jld setup` run inside agent setup via
#     lib.mini_swe_jld:MiniSweJldAgent (a thin MiniSweAgent subclass).
#   - Harbor's mini-swe-agent adapter does not support `--skill`, so
#     JL-AGENTS.md and SKILL.md are appended via --extra-instruction-path.
#
# Common overrides:
#   SPLIT (hard|easy), TASKS_JSON, HARBOR_DATASET,
#   JLD_REV, SKILL, JL_AGENTS_FILE,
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

# --- Split, dataset & jld revision ------------------------------------------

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

JLD_REV="${JLD_REV:-f05c9dfd14411de8427c2a77edf263d64166a552}"
JL_AGENTS_FILE="${JL_AGENTS_FILE-JL-AGENTS.md}"

mapfile -t JULIA_TASK_IDS < <(
  TASKS_JSON="$TASKS_JSON" python3 - <<'PY'
import json
import os
import sys
from pathlib import Path

tasks_json = Path(os.environ["TASKS_JSON"])
tasks = [t["instance_id"] for t in json.loads(tasks_json.read_text(encoding="utf-8")) if t.get("language") == "Julia"]
if not tasks:
    sys.exit(f"FATAL: no Julia tasks found in {tasks_json}")
for iid in tasks:
    print(iid)
PY
)
TASK_COUNT="${#JULIA_TASK_IDS[@]}"

# Only add default Julia task filters when the caller did not pass their own.
HAS_TASK_FILTER=0
for arg in "$@"; do
  case "$arg" in
    -i|--include-task-name|--include-task-name=*|-t|--task|--task=*)
      HAS_TASK_FILTER=1
      break
      ;;
  esac
done

TASK_FILTER_ARGS=()
if [[ "$HAS_TASK_FILTER" -eq 0 ]]; then
  for iid in "${JULIA_TASK_IDS[@]}"; do
    TASK_FILTER_ARGS+=(-i "*${iid}")
  done
fi

# --- Model, job & skill staging ---------------------------------------------

N_ATTEMPTS="${N_ATTEMPTS:-3}"

MODEL_SLUG="$(
  MODEL_ID="$MODEL_ID" python3 -c '
import os, re
slug = re.sub(r"[^a-z0-9]+", "-", os.environ["MODEL_ID"].lower()).strip("-")
# Drop a duplicated vendor prefix, e.g. "qwen-qwen4-35b-a3b" -> "qwen4-35b-a3b"
parts = slug.split("-")
if len(parts) >= 2 and (parts[0] == parts[1] or parts[1].startswith(parts[0])):
    slug = "-".join(parts[1:])
print(slug or "model")
'
)"

# Job naming convention (short form, as used in RESULTS.md):
#   jl-<provider>-msa-jld-<model-slug>-n<concurrent>[-k<attempts>]
# `msa` = mini-swe-agent, `jld` = julia-daemon. The -k suffix is omitted
# when N_ATTEMPTS is the default 3 and kept otherwise.
if [[ "$N_ATTEMPTS" == "3" ]]; then
  ATTEMPTS_SUFFIX=""
else
  ATTEMPTS_SUFFIX="k${N_ATTEMPTS}"
fi
JOB_NAME="${JOB_NAME:-jl-${PROVIDER}-msa-jld-${MODEL_SLUG}-n${N_CONCURRENT}${ATTEMPTS_SUFFIX}}"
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

echo "split=$SPLIT julia_tasks=$TASK_COUNT job=$JOB_NAME agent=mini-swe-agent(jld) model=$MODEL base_url=http://$HOST:$PORT/v1 skill=$SKILL jld_rev=$JLD_REV dataset=$HARBOR_DATASET n=$N_CONCURRENT k=$N_ATTEMPTS effort=${EFFORT:-default} output_limit=${OUTPUT_LIMIT:-default} context=${CONTEXT:-default} agent_setup_timeout_multiplier=${AGENT_SETUP_TIMEOUT_MULTIPLIER:-default}" >&2

export OPENAI_API_KEY="$API_KEY"
export JLD_REV
export PYTHONPATH="$PWD${PYTHONPATH:+:$PYTHONPATH}"
exec harbor run \
  -d "$HARBOR_DATASET" \
  "${TASK_FILTER_ARGS[@]}" \
  --job-name "$JOB_NAME" --jobs-dir "$JOBS_DIR" -n "$N_CONCURRENT" -k "$N_ATTEMPTS" \
  "${SETUP_TIMEOUT_ARGS[@]}" \
  "${EXTRA_INSTRUCTION_ARGS[@]}" \
  -a lib.mini_swe_jld:MiniSweJldAgent -m "$MODEL" \
  --api-format openai_chat_completions \
  --base-url "http://$HOST:$PORT/v1" \
  --api-key-name OPENAI_API_KEY \
  "${AGENT_KWARGS[@]}" \
  "$@"
