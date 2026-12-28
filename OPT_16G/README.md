# 16GB 显存运行大模型 Basalt 调优分支 `opt/10-main-dualbus-16g`（Mistral 5 Nano 95B-A7B / RTX 5070 Ti）

面向 **单卡 16GB NVIDIA Blackwell GPU（RTX 5070 Ti / RTX 5080 / RTX 5060 Ti，`sm_120`）+ 64–96GB DDR5 内存** 的 [Basalt](https://github.com/jesdga95/basalt) 社区优化分支，目标是在 400K–1M 长上下文与单流推理场景下最大化 **Mistral 5 Nano（95B-A7B MXFP4）** 的解码与预填充效率。

## 按显存 × 内存选择 Basalt 量化版本

> **前提说明**：上游 Basalt 的 `mistral5` 架构**仅支持原生无损 MXFP4 包**（`Mistral-5-Nano-Preview-MXFP4.basalt`，含视觉 `55.15 GiB`，纯路由专家约 `46.3 GiB`），不直接加载 `IQ3_XXS` 等 GGUF 二次量化包。
> 因此：**内存 ≥ 64GB 时优先直接跑 Mistral 5 Nano 原生 MXFP4**；若显存或内存偏小、装不下 55 GiB，在**同一套 Basalt 引擎**下建议按硬件档位改用下列高保真 **STQ-Trellis / NVFP4 `.basalt` 量化包**（均为官方或社区已发布单文件包，不需额外换引擎）：

| 常见硬件档位（VRAM + RAM） | Basalt 首选方案（模型与量化包） | 载入体积与显存策略 | 备选方案 / 说明 |
| :--- | :--- | :--- | :--- |
| **16GB+ 显存 + 96GB+ 内存**<br>*(本仓库主力目标，如 5070 Ti + 96GB)* | **Mistral 5 Nano**（AA 34）<br>`Mistral-5-Nano-Preview-MXFP4.basalt` | `55.15 GiB`，96GB 零溢出极宽松；400K+ 可测 `--kv-resident host` | 也可跑 `Qwen3.8-FN-NVFP4-DQ6_K`（约 75–80 GiB）或 `Hy4.1-Flash-STQ-3.500/4.000bpw`（69.5–78.2 GiB，Engram 走 `--ple-io direct`） |
| **16GB / 24GB / 32GB 显存 + 64GB 内存** | **Mistral 5 Nano**<br>`Mistral-5-Nano-Preview-MXFP4.basalt` | `55.15 GiB`，64GB 内存需关多余后台 + `--checkpoint-pool-mib 1024`（或自转 `--no-vision` 省 ~3.1 GiB）以尽量避免 SSD 溢出 | 若 64GB 仍吃紧，可改跑 `Hy4.1-Flash-STQ-3.000bpw`（60.9 GiB）或 `Qwen3.8-FN-UD-IQ3_XXS`（~55 GiB）；或退回下方全显存 STQ 方案 |
| **24GB 显存 + 32GB / 48GB 内存**<br>*(显存大、内存装不下 55 GiB)* | **Muse Glimmer 1.5 30B**（AA 31）<br>`Muse-Glimmer-1.5-30B-STQ-3.50bpw-Attn4.00.basalt` | 文本 `11.93 GiB` + DFlash2 `1.74 GiB`，**100% 驻留显存、零内存依赖**，精度全维度优于官方 NVFP4 | 也可用官方 `Muse-Glimmer-1.5-30B-NVFP4.basalt`（14.6 GiB 文本）或 `Qwen4-35B-A3B-STQ-4.000bpw-24GB.basalt`（15.15 GiB 专家） |
| **16GB 显存 + 16GB / 32GB / 48GB 内存**<br>*(内存偏小，装不下 Mistral 5 Nano)* | **Muse Glimmer 1.5 30B**（AA 31）<br>`Muse-Glimmer-1.5-30B-STQ-3.00bpw-Attn3.50.basalt` | 文本 `10.47 GiB` + DFlash2 `1.74 GiB` + 128K INT8 KV `0.95 GiB`，**100% 装进 16GB 显存** | 或 **Qwen4-35B-A3B**（AA 24）`Qwen4-35B-A3B-STQ-3.000bpw-16GB.basalt`（专家 `11.40 GiB`，`--ple-io direct` 零额外内存占用） |
| **12GB 显存 + 64GB+ 内存**<br>*(显存偏小、内存充足)* | **Mistral 5 Nano**（MXFP4）或 **Muse Glimmer 1.5**（`STQ-2.50bpw`） | 跑 Mistral 5 Nano 需缩减 `--max-context` 至 `32768–65536`（更多专家落内存，速度低于 16GB 卡） | 追求纯显存极速可直接用 `Muse-Glimmer-1.5-30B-STQ-2.50bpw-Attn3.00.basalt`（9.00 GiB，`--spec 0`） |
| **12GB 显存 + 16GB / 32GB 内存** | **Muse Glimmer 1.5 30B**<br>`Muse-Glimmer-1.5-30B-STQ-2.00bpw-Attn2.50.basalt` | 文本 `7.54 GiB` + DFlash2 + 128K INT8 KV 全装进 12GB 显存（保真度略降，若关草稿 `--spec 0` 建议改用 `STQ-2.50bpw`） | 或 `Qwen4-35B-A3B-STQ-2.750bpw-12GB.basalt`（专家 `10.46 GiB`，`--ple-io direct`） |
| **8GB 显存 + 16GB / 32GB 内存** | **Qwen4-35B-A3B**<br>`Qwen4-35B-A3B-STQ-2.000bpw-6GB-8GB.basalt` | 专家 `7.65 GiB`，配合 `--drafter mtp --max-context 32768 --ple-io direct` | 32GB 内存可上 `Qwen4-35B-A3B-STQ-2.500bpw-8GB.basalt`（专家 `9.52 GiB`，少量专家落内存） |

> 提示：若硬件为 **48GB 内存** 且执意只跑 **Mistral 5 Nano**，因 Basalt 暂不支持其 3-bit GGUF，需改用 `llama.cpp` / `chonk.cpp` 加载 `IQ3_XXS`（~41 GB，相对原生 MXFP4 Top-1 约 95%，AA 约低 1.5–3 分）；**只要内存达到 64–96GB，强烈建议坚持 Basalt 原生 MXFP4，不要做二次量化**。

## 基底与集成改动

- **上游基底**：`jesdga95/basalt` `main`（`16c67cbae`，2026-12-28），已原生包含 `#4203`（弹性加权专家副本）、`#3896`（AVX-512 MXFP4 内核）、`#4329`（256B dense arena）、`#4028`（routed prefill）、`#3780`（`--kv-resident host`）、`#3502`（VMM 分段借用）、`#4626`（Tensor-Core GDP 16-chunk prefill）及 `#4969`（快速构建）。
- **额外集成的 5 项上游未合并 PR**：

| PR | 内容 | 收益说明 |
| --- | --- | --- |
| [#4487](https://github.com/jesdga95/basalt/pull/4487) | DualBus（`ram_mapped`）+ `backing_epoch_` / `d_split` 并发同步修正 | 允许 GPU 通过 PCIe 与 CPU 专家池并行计算内存专家，缓解 16GB 显存未命中瓶颈 |
| [#5084](https://github.com/jesdga95/basalt/pull/5084) | `--kv-resident host` 16K 4 路组相联 VRAM KV 缓存（Fibonacci 哈希 + 批处理接线） | 在长上下文将 KV 驻留内存时保留热点 KV 在显存，显著降低 PCIe 读延迟（未启用 `--kv-resident host` 时零开销） |
| [#5086](https://github.com/jesdga95/basalt/pull/5086) | `PromptPath::begin` 统一规划 host-KV prompt staging | 修复 `--kv-resident host` 与自动专家放置同时开启时的长上下文 prefill 退化 |
| [#5158](https://github.com/jesdga95/basalt/pull/5158) | 保留末轮 user/tool prompt-cache 检查点 | 编辑或重试最后一条用户输入时复用此前长上下文缓存，避免回退至根节点重算 |
| [#5165](https://github.com/jesdga95/basalt/pull/5165) | `ExpertPool` 64B 缓存行对齐、消除热点原子计数争用与短对齐切分修复 | 降低多线程 CPU 专家池伪共享与同步尾延迟 |

## 构建指南

推荐仅编译 `mistral5` 架构与 `sm_120` 目标（完整编译约 1–2 分钟）：

### Linux（推荐，GCC 13+，CUDA 13.2+）

```bash
git switch opt/10-main-dualbus-16g
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120 \
  -DBASALT_HOST_TUNE=znver5 -DBUILD_TESTING=OFF
cmake --build build -j 16
```

> 若主机 CPU 非 Zen 5 架构，请替换 `-DBASALT_HOST_TUNE=<cpu>` 或移除该选项。

### Windows 11 原生（PowerShell，Visual Studio 2022+ / CUDA 13）

```powershell
git switch opt/10-main-dualbus-16g
cmake --preset release -DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120
cmake --build --preset release
.\bin\basalt.exe doctor
```

## 运行方式

下载官方权重包至 `models/Mistral-5-Nano-Preview-MXFP4.basalt`（`55.15 GiB`）：

```bash
hf download jesdga/Mistral-5-Nano-Basalt Mistral-5-Nano-Preview-MXFP4.basalt --local-dir models
```

使用配置文件或启动脚本运行（默认 `409600` 上下文、弹性 KV 池、MTP `--spec 4`）：

```bash
# Linux
./bin/basalt serve --config basalt_config_16g.json
# 或使用启动脚本：
./OPT_16G/start-5070ti.sh
# 启用 host-KV 长上下文模式（#5084 + #5086）：
KV_RESIDENT=host ./OPT_16G/start-5070ti.sh
```

```powershell
# Windows PowerShell
.\OPT_16G\start-5070ti.ps1
# 启用 host-KV 长上下文模式：
.\OPT_16G\start-5070ti.ps1 -KvResident host
```

### 关键配置建议

- **保持自动放置**：不设置固定 `--expert-cache <N>` 或 `--resident-budget-gib`，以保留弹性扩展槽与自动显存借用。
- **Windows 显存与内存配置**：若 GPU 同时连接显示器，建议将 `--vram-reserve-mib` 设为 `700`–`1024` 避免 WDDM 共享内存分页；同时在系统策略中开启「锁定内存页」并保持充足页面文件容量。
- **避免 WSL2 与 `--mmap-experts`**：WSL2 会大幅限制锁页内存上限；96GB 物理内存足以零溢出常驻全部路由专家，无需文件映射回退。
- **进阶硬件与 Windows 调优**：核显输出、AM5/9700X BIOS 推荐参数、RTX 5070 Ti 显存/核心超频数值及 Windows 11 必做配置见 **[`OPT_16G/TUNING.md`](./TUNING.md)**。
- **OpenCode 编码 Agent 接入**：推荐版本、`opencode.json` 模板、LSP/MCP 选型与避坑见 **[`OPT_16G/OPENCODE.md`](./OPENCODE.md)**。

## 基准测试

使用自带脚本在固定功耗墙与相同种子下对比（详见 [`BENCHMARKS.md`](./BENCHMARKS.md)）：

```bash
./OPT_16G/run-bench.sh std       # 59,375 上下文，与社区官方基准同口径
./OPT_16G/run-bench.sh ctx400k   # 409,600 上下文（默认 VRAM KV）
./OPT_16G/run-bench.sh hostkv    # 409,600 上下文（--kv-resident host）
```

## 验证状态

本分支已完成上游静态与配置校验（`git diff --check`、`tools/flags/gen.py --check`、`tools/check_model_layering.py`、`tools/check_file_lines.py`、`tools/test_flag_table.py`、配置 JSON 与 PowerShell AST 校验）。由于构建环境无 CUDA 工具链，建议在目标 Blackwell 主机首次编译后执行一次 `std` 冒烟测试。
