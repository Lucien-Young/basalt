#!/usr/bin/env bash
# Benchmark helper for branch opt/4-longctx-kvhost (Mistral 5 Nano, RTX 5070 Ti 16GB)
# 用法：
#   ./OPT_16G/run-bench.sh             # 标准可比测试(59k ctx) + 400K 上下文测试
#   ./OPT_16G/run-bench.sh std         # 只跑 59,375 上下文标准测试（可直接和社区 d1b3cd07 对比）
#   ./OPT_16G/run-bench.sh ctx400k     # 只跑 409,600 上下文测试（含 1k/16k/64k prefill 与 decode）
#   ./OPT_16G/run-bench.sh deep        # 只跑 262,144 token 长 prompt prefill（检验深上下文 prompt staging）
set -euo pipefail
cd "$(dirname "$0")/.."

MODEL="${MODEL:-./models/Mistral-5-Nano-Preview-MXFP4.basalt}"
BENCH="${BENCH:-./bin/basalt-bench}"
MODE="${1:-all}"
STAMP="$(date +%Y%m%d_%H%M%S)"
OUTDIR="./bench-results/opt4_${STAMP}"
mkdir -p "$OUTDIR"

POOL_WORKERS="${POOL_WORKERS:-}"
EXTRA=()
if [ -n "$POOL_WORKERS" ]; then EXTRA+=(--pool-workers "$POOL_WORKERS"); fi
KV_RESIDENT="${KV_RESIDENT:-host}"
if [ "$KV_RESIDENT" = "host" ]; then EXTRA+=(--kv-resident host); fi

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

if [ "$MODE" = "deep" ]; then
  run_one "deep_pp256k" --seed 1 -r 1 -p 262144 -t conv -- \
    --gpu 0 --max-context 409600 --kv int8 --vram-reserve-mib "${VRAM_RESERVE_MIB:-512}" \
    --checkpoint-pool-mib 1024 --kv-pool on "${EXTRA[@]}"
fi

echo "完成，日志保存在 $OUTDIR。请把 conv / struct / prose 与 pp 数字填入 OPT_16G/BENCHMARKS.md。"
