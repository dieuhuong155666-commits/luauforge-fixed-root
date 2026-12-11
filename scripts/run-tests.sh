#!/usr/bin/env bash
# Build the Render API image. Its Dockerfile RUN stage executes the full
# project validation and regression smoke-test set before an image is emitted.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
IMAGE_NAME="${IMAGE_NAME:-luauforge-api:validation}"
DOCKER_ARGS=()

usage() {
  cat <<EOF
Usage: $0 [--no-cache] [--tag IMAGE]

Build and validate the Render API Docker image. All build-time regression
checks are executed by Dockerfile before the image is produced.

Options:
  --no-cache    Rebuild every Docker layer
  --tag IMAGE   Set the output image tag (default: $IMAGE_NAME)
  -h, --help    Show this help
EOF
}

while (($#)); do
  case "$1" in
    --no-cache) DOCKER_ARGS+=(--no-cache); shift ;;
    --tag)
      if (($# < 2)) || [[ -z "$2" ]]; then echo "--tag requires an image name" >&2; exit 2; fi
      IMAGE_NAME="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

command -v docker >/dev/null 2>&1 || { echo "Docker CLI is required" >&2; exit 127; }
echo "=== Building and validating $IMAGE_NAME ==="
docker build "${DOCKER_ARGS[@]}" --tag "$IMAGE_NAME" --file "$PROJECT_DIR/Dockerfile" "$PROJECT_DIR"
echo "=== Build-time validation and regression checks passed ==="
