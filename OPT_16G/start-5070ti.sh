#!/usr/bin/env bash
# Mistral 5 Nano on RTX 5070 Ti 16GB + 96GB RAM + Ryzen 7 9700X (Zen 5)
# Branch: opt/4-longctx-kvhost
# 用法：
#   chmod +x OPT_16G/start-5070ti.sh
#   ./OPT_16G/start-5070ti.sh [模型文件路径]
# 环境变量覆盖示例：
#   POOL_WORKERS=10 ./OPT_16G/start-5070ti.sh ./models/Mistral-5-Nano-Preview-MXFP4.basalt
set -euo pipefail

cd "$(dirname "$0")/.."

MODEL="${1:-${MODEL:-./models/Mistral-5-Nano-Preview-MXFP4.basalt}}"
BIN="${BIN:-./bin/basalt}"

# ---- 核心参数（保持自动副本与弹性 KV 全部开启）----
# 注意：--max-context 只接受十进制整数，不要写 400k！
MAX_CONTEXT="${MAX_CONTEXT:-409600}"
# MTP 默认 --spec 4（anchor + 3 草稿）；greedy(temperature=0) 下还会触发最长 31 token 的后缀查找草稿
SPEC="${SPEC:-4}"
# fp8 与 int8 字节数相同（社区基准表常用 int8，模型默认 fp8），显存占用不变
KV="${KV:-fp8}"
# 弹性 KV 池：on = 随对话增长扩张/收缩（默认 on）。不要设 full 或固定 floor，否则会提前吃掉专家副本的显存。
KV_POOL="${KV_POOL:-on}"
# 单槽是开启 #4112 借显存补 drafter 专家、弹性 KV 借用显存副本、32 行验证窗口的前提。为单流速度不要调大。
MAX_RUNNING="${MAX_RUNNING:-1}"
# 保留在专家副本之外的空闲显存地板 MiB（Mistral 5 默认 512；卡 chunk 临界时有人测 384 更稳，可 A/B）
VRAM_RESERVE_MIB="${VRAM_RESERVE_MIB:-512}"
# 留给系统/浏览器的物理 RAM MiB（默认 2048）。96GB 内存宽裕，默认留 8 GiB 防 OS 和文件缓存压力。
RAM_RESERVE_MIB="${RAM_RESERVE_MIB:-8192}"
# 启动时固定内存检查点池 MiB（默认 4096 = 4 GiB！）。降到 1024 可在 Windows 省 3 GiB 固定内存额度给专家层 pin，
# 仍够放多个检查点；Linux 下也能降低固定内存开销。
CHECKPOINT_POOL_MIB="${CHECKPOINT_POOL_MIB:-1024}"
# CPU 专家池 worker 数：留空 = 自动（9700X 自动为 7）。建议手动 A/B 测 7 / 9 / 10 / 11（doorbell 与 host 线程也占核）。
POOL_WORKERS="${POOL_WORKERS:-}"
PORT="${PORT:-8080}"

# [仅 opt/4] --kv-resident host：稀疏注意力 K/V 行放内存，卡上只留 indexer，按需流式读 top-2048 keys。
# 支持 "host"（开启）或 "0"（关闭，等同于 opt/2 的 KV 行为）。
KV_RESIDENT="${KV_RESIDENT:-host}"

# 故意【不设置】的参数及原因：
#   --expert-cache <数字> : 写死正整数会关闭 automatic_copies（连带关闭 #4112 临时借显存等自动机制），保持默认 auto。
#   --resident-budget-gib : 96GB 内存足够放下全部 ~46.3 GiB 专家，不需要限制 RAM 预算（设置后也会影响自动副本条件）。
#   --mmap-experts        : 退出常驻内存模式改文件映射，在 96GB 内存机器上反而慢。
#   --reproducible        : 会关闭 #4112 DecodeCopies；在 opt/5 上也会关闭 routed 读取。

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
if [ -n "$POOL_WORKERS" ]; then
  ARGS+=(--pool-workers "$POOL_WORKERS")
fi
# 可选进阶开关（默认关闭，按需取消注释）：
#   ARGS+=(--late-edit-checkpoint)   # 长文档尾部附近小改动多存一个 checkpoint 复用（需 --prompt-cache>=4 等条件）
#   ARGS+=(--vision dynamic)         # 需要看图时打开（会在内存固定约 3.1 GiB 编码器权重，Windows pin 紧时慎开）

if [ "${KV_RESIDENT:-0}" = "host" ]; then
  ARGS+=(--kv-resident host)
fi

if [ ! -x "$BIN" ]; then
  echo "找不到可执行文件 $BIN，请先编译（参考 OPT_16G/README.md），并可运行 $BIN doctor 自检依赖。" >&2
  exit 1
fi

echo "=== Starting $MODEL on branch opt/4-longctx-kvhost ==="
echo "=== 启动后请检查日志：expert homes 的 file 必须为 0；以及是否有 layers not pinned 警告 ==="
exec "$BIN" serve "${ARGS[@]}"
