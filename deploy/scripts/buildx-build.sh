#!/usr/bin/env bash
# buildx-build.sh — cross-platform build helper for the Meritium node image.
#
# Targets Linux x86-64 (--platform linux/amd64) regardless of host arch.
# On Apple Silicon the build runs via QEMU emulation — slow but works.
#
# Usage:
#   deploy/scripts/buildx-build.sh                      # default: target runtime, tag :dev
#   deploy/scripts/buildx-build.sh cpp                  # only up to cpp-builder stage
#   deploy/scripts/buildx-build.sh runtime v0.1.0       # tag meritium-node:v0.1.0
#
# Env overrides:
#   DOCKERFILE          default: deploy/Dockerfile.node
#   IMAGE_NAME          default: meritium-node
#   PLATFORM            default: linux/amd64
#   CMAKE_BUILD_TYPE    default: Release (pass Debug for dev builds)
#   PUSH                default: 0 (set to 1 to push, requires --tag with registry)
#   BUILDER             default: meritium-builder (set to `default` to use docker driver)
#   BUILDER_DRIVER      default: docker-container (used only when creating non-default builder)
#   DOCKER_CONTEXT      optional docker context name (e.g. default, desktop-linux)
#   BUILD_RETRIES       default: 3 (retry count for buildx build)
#   RETRY_SLEEP_SEC     default: 20 (backoff between retries)

set -euo pipefail

# Repo root (parent of deploy/)
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

# ---------- inputs ----------
TARGET="${1:-runtime}"
TAG_SUFFIX="${2:-dev}"

DOCKERFILE="${DOCKERFILE:-deploy/Dockerfile.node}"
IMAGE_NAME="${IMAGE_NAME:-meritium-node}"
PLATFORM="${PLATFORM:-linux/amd64}"
CMAKE_BUILD_TYPE="${CMAKE_BUILD_TYPE:-Release}"
PUSH="${PUSH:-0}"
BUILD_RETRIES="${BUILD_RETRIES:-3}"
RETRY_SLEEP_SEC="${RETRY_SLEEP_SEC:-20}"

# Map friendly target names
case "$TARGET" in
  cpp|cpp-builder)   STAGE="cpp-builder" ;;
  rust|rust-builder) STAGE="rust-builder" ;;
  runtime|run|"")    STAGE="runtime" ;;
  *)                 STAGE="$TARGET" ;;  # allow raw stage names
esac

IMAGE_TAG="${IMAGE_NAME}:${TAG_SUFFIX}-${STAGE}"

# ---------- preflight ----------
if ! command -v docker >/dev/null 2>&1; then
  echo "ERROR: docker not on PATH" >&2
  exit 1
fi

DOCKER_CONTEXT_NAME="${DOCKER_CONTEXT:-}"
docker_cmd() {
  if [[ -n "$DOCKER_CONTEXT_NAME" ]]; then
    docker --context "$DOCKER_CONTEXT_NAME" "$@"
  else
    docker "$@"
  fi
}

if ! docker_cmd info >/dev/null 2>&1; then
  echo "ERROR: docker daemon not running. Start Docker Desktop first." >&2
  exit 1
fi

# buildx may be a plugin; check both `docker buildx` and fallback.
if ! docker_cmd buildx version >/dev/null 2>&1; then
  echo "ERROR: docker buildx plugin not installed." >&2
  echo "  Docker Desktop includes buildx by default; update Docker Desktop or install the plugin." >&2
  exit 1
fi

# Ensure a builder exists that supports linux/amd64.
BUILDER="${BUILDER:-meritium-builder}"
BUILDER_DRIVER="${BUILDER_DRIVER:-docker-container}"
CURRENT_BUILDER="$BUILDER"

use_default_builder_with_context_fallback() {
  if docker_cmd buildx use default >/dev/null 2>&1; then
    CURRENT_BUILDER="default"
    return 0
  fi

  if [[ -z "$DOCKER_CONTEXT_NAME" ]]; then
    echo "WARN: default builder unavailable in current context; retrying with DOCKER_CONTEXT=default" >&2
    DOCKER_CONTEXT_NAME="default"
    if docker_cmd buildx use default >/dev/null 2>&1; then
      CURRENT_BUILDER="default"
      return 0
    fi
  fi

  return 1
}

select_builder() {
  if [[ "$CURRENT_BUILDER" == "default" ]]; then
    if ! use_default_builder_with_context_fallback; then
      echo "ERROR: default builder unavailable in docker context '${DOCKER_CONTEXT_NAME:-current}'" >&2
      exit 1
    fi
    return 0
  fi

  if ! docker_cmd buildx inspect "$CURRENT_BUILDER" >/dev/null 2>&1; then
    echo "Creating buildx builder '$CURRENT_BUILDER' with driver '$BUILDER_DRIVER' ..."
    docker_cmd buildx create --name "$CURRENT_BUILDER" --driver "$BUILDER_DRIVER" --use
    docker_cmd buildx inspect --bootstrap
  else
    docker_cmd buildx use "$CURRENT_BUILDER"
  fi
}

select_builder

# Warn if building on non-x86 (QEMU emulation path).
HOST_ARCH="$(uname -m)"
case "$HOST_ARCH" in
  x86_64|amd64) ;;
  *)
    echo "WARN: host arch is $HOST_ARCH. linux/amd64 will run via QEMU emulation." >&2
    echo "WARN: expect 2-4x slowdown. For real iteration, use a Linux x86-64 dev box." >&2
    ;;
esac

# Git commit for provenance
GIT_COMMIT_HASH="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"

# ---------- build ----------
BUILD_ARGS=(
  --platform "$PLATFORM"
  --file     "$DOCKERFILE"
  --target   "$STAGE"
  --tag      "$IMAGE_TAG"
  --build-arg "CMAKE_BUILD_TYPE=$CMAKE_BUILD_TYPE"
  --build-arg "GIT_COMMIT_HASH=$GIT_COMMIT_HASH"
)

if [[ "$PUSH" == "1" ]]; then
  BUILD_ARGS+=(--push)
else
  # --load is incompatible with multi-platform; we force single platform above so this is fine.
  BUILD_ARGS+=(--load)
fi

echo "=================================================="
echo " Meritium node build"
echo "   stage:     $STAGE"
echo "   platform:  $PLATFORM"
echo "   image:     $IMAGE_TAG"
echo "   commit:    $GIT_COMMIT_HASH"
echo "   build_type:$CMAKE_BUILD_TYPE"
echo "=================================================="
echo

# ---------- retry wrapper ----------
attempt=1
while true; do
  if docker_cmd buildx build "${BUILD_ARGS[@]}" .; then
    break
  fi

  if (( attempt >= BUILD_RETRIES )); then
    echo "ERROR: build failed after ${attempt} attempt(s)." >&2
    exit 1
  fi

  echo "WARN: build attempt ${attempt}/${BUILD_RETRIES} failed." >&2

  # First failure on a named docker-container builder often recovers by
  # switching to docker/default builder in the local context.
  if [[ "$CURRENT_BUILDER" != "default" ]]; then
    echo "WARN: trying fallback builder 'default' before retry..." >&2
    CURRENT_BUILDER="default"
    if use_default_builder_with_context_fallback; then
      echo "INFO: switched to fallback builder '$CURRENT_BUILDER' (context: ${DOCKER_CONTEXT_NAME:-current})." >&2
    else
      echo "WARN: fallback builder unavailable; keeping previous builder settings." >&2
      CURRENT_BUILDER="$BUILDER"
      select_builder
    fi
  fi

  attempt=$((attempt + 1))
  echo "INFO: sleeping ${RETRY_SLEEP_SEC}s before retry..." >&2
  sleep "$RETRY_SLEEP_SEC"
done
