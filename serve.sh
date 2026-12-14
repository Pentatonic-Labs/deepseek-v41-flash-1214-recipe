#!/usr/bin/env bash
# Serve DeepSeek-V4.1-Flash-1214 (GSQ-RCO IQ1_M) on one DGX Spark (GB10) with llama.cpp,
# in the measured configuration.
#
#   ./serve.sh              start the server on 127.0.0.1:8080 (foreground)
#   ./serve.sh print        print the command, run nothing
#
# Every setting below can be overridden from the environment.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
# shellcheck source=versions.env
. "$HERE/versions.env"

WORK=${WORK:-$HERE/work}
BIN=${BIN:-$WORK/llama.cpp/build/bin/llama-server}
WEIGHTS_DIR=${WEIGHTS_DIR:-$WORK/weights}
HOST=${HOST:-127.0.0.1}            # keep it on loopback; put an authenticating proxy in front for anything else
PORT=${PORT:-8080}
NAME=${NAME:-dsv41-1214-iq1m}      # the model name clients send
CONTEXT=${CONTEXT:-65536}          # tokens one conversation can hold
PARALLEL=${PARALLEL:-8}            # conversations decoded at once
THREADS=${THREADS:-10}
NCMOE=${NCMOE:-8}                  # layers whose experts stay mmapped on the CPU (see RESULTS.md)
VISION=${VISION:-1}                # 0: text only
OPOFFLOAD=${OPOFFLOAD:-1}          # 1: --no-op-offload, which real documents needed (see RESULTS.md)
CPUSET=${CPUSET-5-9,15-19}         # the GB10's Cortex-X925 cores; CPUSET= runs unpinned

MODEL="$WEIGHTS_DIR/$WEIGHTS_VARIANT/DeepSeek-V4.1-Flash-1214-GSQ-RCO-$WEIGHTS_VARIANT-00001-of-00007.gguf"
MMPROJ="$WEIGHTS_DIR/mmproj-DeepSeek-V4.1-Flash-1214-BF16.gguf"

ARGS=(
  -m "$MODEL"
  --host "$HOST" --port "$PORT" --alias "$NAME"
  -t "$THREADS"
  -ngl 99 -ncmoe "$NCMOE"
  -c "$CONTEXT" -np "$PARALLEL"
  -fa on -fit off --jinja --cache-ram 0
  --load-mode mmap                # required: the default read the whole model into RAM
  --no-warmup
)
if [ "$VISION" = 1 ]; then ARGS+=(--mmproj "$MMPROJ"); fi
if [ "$OPOFFLOAD" = 1 ]; then ARGS+=(--no-op-offload); fi

PIN=()
if [ -n "${CPUSET:-}" ]; then PIN=(taskset -c "$CPUSET"); fi

if [ "${1:-}" = print ]; then
  printf '%s ' ${PIN[@]+"${PIN[@]}"} "$BIN" "${ARGS[@]}"
  printf '\n'
  exit 0
fi

exec ${PIN[@]+"${PIN[@]}"} "$BIN" "${ARGS[@]}"
