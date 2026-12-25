# 实测记录表 — `opt/4-longctx-kvhost`

> 分支说明：400K 长上下文省显存版（opt/2 + #3780 `--kv-resident host`）
> 本文件供你在 5070 Ti 16GB 实机上记录每次 A/B 结果。建议每次测完顺手 `git add OPT_16G/BENCHMARKS.md && git commit` 或直接在你的笔记里归档。

## 参考基准（来自公开社区与 PR 作者实测，非本机实测）

### A. 与你完全同硬件（RTX 5070 Ti 16GB + Ryzen 7 9700X 8 核）的官方社区记录

| 来源文件（`docs/community/runs/mistral-5-nano/`） | 版本 / 系统 | GPU 功率 / PCIe | RAM 带宽 | `max-context` | conv t/s | struct t/s | prose t/s | pp16k t/s | pp64k t/s |
| --- | --- | --- | ---: | --- | ---: | ---: | ---: | ---: | ---: |
| `d1b3cd07`（`--kv int8`） | v0.11.0 / Linux | 300 W / PCIe 4.0 x16 (28.9 GB/s) | 54.7 GB/s | 59,375 | **153.7** | **602.3** | **172.7** | 8,759 | 10,376 |
| `0d702089`（`--kv int8`） | v0.10.0 / Linux | 300 W / PCIe 4.0 x16 | 53.5 GB/s | 59,375 | 102.6 | 210.9 | 112.3 | 7,638 | 7,579 |

注意 `basalt-bench` 内置夹具采样温度：`conv` 和 `prose` 是 **temperature = 0.6**，`struct` 是 **temperature = 0（greedy）**。
因此 `struct` 因为能触发最长 31 token 的后缀查找草稿（`draft_len` 高达 16.5）而远高于真实对话速度，**日常对话主要看 `conv` 和 `prose` 两列**。

### B. 其它 16GB 卡参考（看 Windows / Linux 差距与 PR 效果）

| 硬件 / 系统 / 版本 | conv | struct | prose | 备注 |
| --- | ---: | ---: | ---: | --- |
| RTX 5060 Ti 16GB / Linux / v0.11.0（`df2d868a`，9900X） | 124.9 | 577.1 | 121.1 | PCIe 5.0 x8，RAM BW 76.8 GB/s |
| RTX 5060 Ti 16GB / Windows / v0.11.0（`7248c014`，285K） | 111.4 | 470.1 | 112.1 | Windows 原生比 Linux 慢约 10~20% |
| RTX 5070 Ti 16GB 布局模拟（#4487 PR 基线 `3ee1e4fb`） | 133.2~136.1 | 433.5~436.7 | 169.5~170.0 | #4487 用限制显存模拟 85/512 专家在卡；#4487 后为 163~164 / 594~596 / 190~193 |
| RTX 5070 Ti 16GB，524K 上下文，66 副本/层（#4028 PR） | — | — | — | prefill 512 行 77→629 t/s；1,024 行 151→987；16K 行 2,102→3,454 |

## 你需要记录的实测表格

### 1. 标准可比测试（`max-context 59375`，`--kv int8`，用来和上面官方表格直接对）

| 日期 | 分支 / 版本 | 编译选项（CUDA 版本、znver5/PGO 等） | `conv` t/s | `struct` t/s | `prose` t/s | `pp16k` t/s | `pp64k` t/s | conv acc% / dl | 备注（功耗/线程数） |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | --- | --- |
| 待填 | 官方 v0.11.0（你自己原编译） | | | | | | | | |
| 待填 | `main`（`d7f166a2`） | | | | | | | | |
| 待填 | `opt/1-main-avx512-arena` | | | | | | | | |
| 待填 | `opt/2-main-4203-avx512` | | | | | | | | |
| 待填 | `opt/3-main-4203-dualbus` | | | | | | | | |
| 待填 | `opt/4-longctx-kvhost` | | | | | | | | |
| 待填 | `opt/5-routed-prefill` | | | | | | | | |
| 待填 | `opt/6-heat3676-on-b2` | | | | | | | | |

### 2. 你的目标场景测试（`max-context 409600`，400K 上下文，弹性 KV）

| 日期 | 分支 | 关键差异参数（如 `--kv-resident host`、`--pool-workers`） | `conv` t/s | `prose` t/s | `pp1024` | `pp16384` | `pp65536` | 每轮短追问 TTFT 体感 | 备注 |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | --- | --- |
| 待填 | 当前魔改版（0.11.0 + #3676 + #4203 等） | | | | | | | | |
| 待填 | `opt/2` | | | | | | | | |
| 待填 | `opt/3` | | | | | | | | |
| 待填 | `opt/4`（带 `--kv-resident host`） | | | | | | | | |
| 待填 | `opt/4`（同一编译产物设 `KV_RESIDENT=0` 关闭对比） | | | | | | | | |
| 待填 | `opt/5` | | | | | | | | |
| 待填 | `opt/6`（与 `opt/2` 直接比） | | | | | | | | |

### 3. 公平对比规则（强烈建议遵守）

1. **ABBA 交错顺序**：比较两个编译产物 A 和 B 时，按 `A1 -> B1 -> B2 -> A2` 各跑一轮取均值，消除显卡温度/功耗墙缓慢漂移造成的假象。
2. **同样的采样温度与种子**：`basalt-bench` 默认带 `--seed 1`；日常网页客户端对比时固定 `temperature` 和 seed（greedy 测 `temperature=0` 固定 seed），别把一次 greedy 和一次 temp 0.8 对比。
3. **保持冷机/同功耗墙**：每次测前让 GPU 温度接近，确认 `nvidia-smi -q -d POWER` 功率限制一致（5070 Ti 默认 300 W；也可固定 330 W，全程不变即可）。
4. **记录启动与 decode 日志关键行**：
   - `expert homes of 512 per layer: main card X, ... RAM Y, file Z`（Z 必须为 0）
   - 显存专家副本槽位数（#4203 会打印加权 `ext_` 槽位）
   - decode 行的 `hit=...%`（VRAM 命中率）、`acc=...%`、`dl=...`（草稿长度）、`pcie=...%` 和 CPU pool GB/s。
   - 若开 #4487（`opt/3`），启动日志里专家行末尾会多 `, beside the card, which reads its part from RAM` 字样。
