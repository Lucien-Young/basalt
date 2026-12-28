#!/usr/bin/env bash
# Benchmark helper for branch opt/10-main-dualbus-16g (Mistral 5 Nano, RTX 5070 Ti 16GB)
set -euo pipefail
cd "$(dirname "$0")/.."

MODEL="${MODEL:-./models/Mistral-5-Nano-Preview-MXFP4.basalt}"
BENCH="${BENCH:-./bin/basalt-bench}"
MODE="${1:-all}"
STAMP="$(date +%Y%m%d_%H%M%S)"
OUTDIR="./bench-results/opt10_${STAMP}"
mkdir -p "$OUTDIR"

POOL_WORKERS="${POOL_WORKERS:-}"
EXTRA=()
if [ -n "$POOL_WORKERS" ]; then EXTRA+=(--pool-workers "$POOL_WORKERS"); fi

run_one() {
  local tag="$1"; shift
  echo "=== Running $tag ===" | tee "$OUTDIR/${tag}.log"
  "$BENCH" --engine ./bin/basalt --model "$MODEL" "$@" 2>&1 | tee -a "$OUTDIR/${tag}.log"
}

if [ "$MODE" = "std" ] || [ "$MODE" = "all" ]; then
  run_one "std_ctx59375" --seed 1 -r 3 -p 16384,65536 -t conv,struct,prose -- \
    --gpu 0 --max-context 59375 --kv int8 --vram-reserve-mib "${VRAM_RESERVE_MIB:-512}" \
    --checkpoint-pool-mib 1024 --kv-pool on "${EXTRA[@]}"
fi

if [ "$MODE" = "ctx400k" ] || [ "$MODE" = "all" ]; then
  run_one "ctx400k" --seed 1 -r 3 -p 1024,16384,65536 -t conv,struct,prose -- \
    --gpu 0 --max-context 409600 --kv int8 --vram-reserve-mib "${VRAM_RESERVE_MIB:-512}" \
    --checkpoint-pool-mib 1024 --kv-pool on "${EXTRA[@]}"
fi

if [ "$MODE" = "hostkv" ]; then
  run_one "ctx400k_hostkv" --seed 1 -r 3 -p 1024,16384,65536 -t conv,struct,prose -- \
    --gpu 0 --max-context 409600 --kv fp8 --kv-resident host --vram-reserve-mib "${VRAM_RESERVE_MIB:-512}" \
    --checkpoint-pool-mib 1024 --kv-pool on "${EXTRA[@]}"
fi

if [ "$MODE" = "deep" ]; then
  run_one "deep_pp256k" --seed 1 -r 1 -p 262144 -t conv -- \
    --gpu 0 --max-context 409600 --kv int8 --vram-reserve-mib "${VRAM_RESERVE_MIB:-512}" \
    --checkpoint-pool-mib 1024 --kv-pool on "${EXTRA[@]}"
fi

echo "完成，日志保存在 $OUTDIR。"
