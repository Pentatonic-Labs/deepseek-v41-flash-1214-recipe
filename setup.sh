#!/usr/bin/env bash
# Build llama.cpp at the pinned commit and download and check the weights.
# Needs: git, cmake, a C/C++ compiler, CUDA (nvcc), and the Hugging Face CLI (`pip install -U huggingface_hub`).
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=versions.env
. "$HERE/versions.env"

WORK=${WORK:-$HERE/work}
WEIGHTS_DIR=${WEIGHTS_DIR:-$WORK/weights}
JOBS=${JOBS:-$(nproc)}

mkdir -p "$WORK"

echo "==> llama.cpp $LLAMA_CPP_COMMIT"
if [ ! -d "$WORK/llama.cpp" ]; then
  git clone "$LLAMA_CPP_REPO" "$WORK/llama.cpp"
fi
git -C "$WORK/llama.cpp" fetch --tags origin
git -C "$WORK/llama.cpp" checkout --detach "$LLAMA_CPP_COMMIT"
cmake -S "$WORK/llama.cpp" -B "$WORK/llama.cpp/build" -DGGML_CUDA=ON -DCMAKE_BUILD_TYPE=Release
cmake --build "$WORK/llama.cpp/build" --config Release -j "$JOBS" --target llama-server

echo "==> weights $WEIGHTS_REPO @ $WEIGHTS_REVISION ($WEIGHTS_VARIANT)"
hf download "$WEIGHTS_REPO" \
  --revision "$WEIGHTS_REVISION" \
  --local-dir "$WEIGHTS_DIR" \
  --include "$WEIGHTS_VARIANT/*" \
  --include "mmproj-*.gguf" \
  --include "components/*" \
  --include "chat_template.jinja" \
  --include "SHA256SUMS"

echo "==> checking SHA256SUMS (files we did not download are skipped)"
( cd "$WEIGHTS_DIR" && sha256sum -c --ignore-missing SHA256SUMS )

echo "==> ready: ./serve.sh"
