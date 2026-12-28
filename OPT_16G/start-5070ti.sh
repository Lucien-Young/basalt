#!/usr/bin/env bash
# Mistral 5 Nano on RTX 5070 Ti 16GB + 96GB DDR5 + Ryzen 7 9700X (Zen 5)
# Branch: opt/10-main-dualbus-16g
set -euo pipefail

cd "$(dirname "$0")/.."

MODEL="${1:-${MODEL:-./models/Mistral-5-Nano-Preview-MXFP4.basalt}}"
BIN="${BIN:-./bin/basalt}"

MAX_CONTEXT="${MAX_CONTEXT:-409600}"
SPEC="${SPEC:-4}"
KV="${KV:-fp8}"
KV_POOL="${KV_POOL:-on}"
# 可选 "host" 启用 #5084(16K 4-way VRAM KV cache) + #5086(host-KV prefill staging)
KV_RESIDENT="${KV_RESIDENT:-}"
MAX_RUNNING="${MAX_RUNNING:-1}"
VRAM_RESERVE_MIB="${VRAM_RESERVE_MIB:-512}"
RAM_RESERVE_MIB="${RAM_RESERVE_MIB:-8192}"
CHECKPOINT_POOL_MIB="${CHECKPOINT_POOL_MIB:-1024}"
POOL_WORKERS="${POOL_WORKERS:-}"
PORT="${PORT:-8080}"

ARGS=(
  "$MODEL"
  --gpu 0
  --max-context "$MAX_CONTEXT"
  --kv "$KV"
  --kv-pool "$KV_POOL"
  --spec "$SPEC"
  --max-running "$MAX_RUNNING"
  --vram-reserve-mib "$VRAM_RESERVE_MIB"
  --ram-reserve-mib "$RAM_RESERVE_MIB"
  --checkpoint-pool-mib "$CHECKPOINT_POOL_MIB"
  --port "$PORT"
)
if [ -n "$KV_RESIDENT" ]; then
  ARGS+=(--kv-resident "$KV_RESIDENT")
fi
if [ -n "$POOL_WORKERS" ]; then
  ARGS+=(--pool-workers "$POOL_WORKERS")
fi

if [ ! -x "$BIN" ]; then
  echo "找不到可执行文件 $BIN，请先编译（参考 OPT_16G/README.md）。" >&2
  exit 1
fi

echo "=== Starting $MODEL on branch opt/10-main-dualbus-16g ==="
exec "$BIN" serve "${ARGS[@]}"
