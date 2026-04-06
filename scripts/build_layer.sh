#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
BUILD_DIR="${PROJECT_DIR}/build"
LAYER_DIR="${BUILD_DIR}/layer"

echo "==> Building Lambda layer..."

# Docker creates files as root; use a container to clean them on re-runs
if [ -d "$LAYER_DIR" ]; then
  docker run --rm -v "$LAYER_DIR:/layer" alpine rm -rf /layer/python
  rm -rf "$LAYER_DIR"
fi
mkdir -p "$LAYER_DIR/python"

docker run --rm \
  --platform linux/amd64 \
  --entrypoint bash \
  -v "${LAYER_DIR}/python:/out" \
  -v "${PROJECT_DIR}/lambdas/shared/requirements.txt:/requirements.txt:ro" \
  public.ecr.aws/lambda/python:3.12 \
  -c "pip install -r /requirements.txt -t /out --quiet && rm -rf /out/__pycache__ /out/*.dist-info && chown -R $(id -u):$(id -g) /out"

cd "$LAYER_DIR"
zip -r "${BUILD_DIR}/layer.zip" python/ -q

echo "==> Layer built: ${BUILD_DIR}/layer.zip ($(du -h "${BUILD_DIR}/layer.zip" | cut -f1))"
