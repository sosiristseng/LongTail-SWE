#!/usr/bin/env bash
# Rebuild the Julia base Docker image (base_dockerfiles/Dockerfile_julia).
#
# Usage:
#   ./build_julia_image.sh
#   ./build_julia_image.sh --no-cache
#   JLD_REV=<commit-sha> ./build_julia_image.sh
#
# Optional env vars: PLATFORM (default: linux/amd64), JLD_REV.
# Extra arguments are passed directly to `docker build`.
set -euo pipefail

cd "$(dirname "$0")"

read -r TAG DOCKERFILE < <(python3 - <<'PY'
import sys, yaml
imgs = [i for i in yaml.safe_load(open("base_images.yaml"))["images"] if i.get("language") == "Julia"]
if len(imgs) != 1:
    sys.exit(f"FATAL: expected 1 Julia image in base_images.yaml, found {len(imgs)}")
print(imgs[0]["tag"], imgs[0]["dockerfile"])
PY
)

BUILD_ARGS=()
if [[ -n "${JLD_REV:-}" ]]; then
  BUILD_ARGS+=(--build-arg "JLD_REV=$JLD_REV")
fi

echo "Building $TAG from base_dockerfiles/$DOCKERFILE${JLD_REV:+ (JLD_REV=$JLD_REV)}" >&2
exec docker build \
  --platform "${PLATFORM:-linux/amd64}" \
  -f "base_dockerfiles/$DOCKERFILE" \
  "${BUILD_ARGS[@]}" \
  "$@" \
  -t "$TAG" \
  base_dockerfiles
