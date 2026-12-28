# 16GB 显存本地运行大模型 Basalt 构建与部署指南（Mistral 5 Nano 95B-A7B / RTX 5070 Ti）

本文档面向 **单卡 16GB NVIDIA Blackwell GPU（RTX 5070 Ti / RTX 5080 / RTX 5060 Ti，`sm_120`）+ 64–96GB DDR5 内存** 环境，提供基于 [`opt/10-main-dualbus-16g`](https://github.com/Lucien-Young/basalt/tree/opt/10-main-dualbus-16g) 分支的精简构建、运行与基准测试说明。

## 1. 分支结构

| 分支 | 说明 |
| --- | --- |
| **`opt/10-main-dualbus-16g`** | **推荐主力分支**：基于 2026-12-28 上游 `main`（`16c67cbae`），叠加 `#4487`（DualBus）、`#5084` / `#5086`（Host-KV 缓存与 prefill staging）、`#5158`（末轮检查点保留）、`#5165`（CPU 专家池去竞争） |
| `guide` | 仓库首页文档入口分支（当前分支） |
| `opt/1` – `opt/9` | 历史实验分支存档，多数特性已合入上游或整合至 `opt/10-main-dualbus-16g` |

## 2. 精简构建（仅编译 `mistral5` 与 `sm_120`）

仅启用 `mistral5` 架构与 `sm_120` 目标，可将完整编译时间压缩至 1–2 分钟并减少无关模块开销。

### Linux（推荐原生 Linux，GCC 13+，CUDA 13.2+）

```bash
git clone https://github.com/Lucien-Young/basalt.git
cd basalt
git switch opt/10-main-dualbus-16g

cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release   -DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120   -DBASALT_HOST_TUNE=znver5 -DBUILD_TESTING=OFF
cmake --build build -j 16
```

> 非 Zen 5 CPU 请将 `-DBASALT_HOST_TUNE=znver5` 替换为对应架构或直接移除该项。

### Windows 11 原生（Visual Studio 2022+ / CUDA 13）

```powershell
git clone https://github.com/Lucien-Young/basalt.git
cd basalt
git switch opt/10-main-dualbus-16g

cmake --preset release -DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120
cmake --build --preset release
.\bin\basalt.exe doctor
```

> Windows 下建议在本地安全策略中开启「锁定内存页」、保持足够的系统页面文件容量，并在显存接显示器时将 `--vram-reserve-mib` 设为 `700`–`1024`。

## 3. 模型权重

下载官方 MXFP4 单文件包（`55.15 GiB`）：

```bash
hf download jesdga/Mistral-5-Nano-Basalt Mistral-5-Nano-Preview-MXFP4.basalt --local-dir models
```

## 4. 启动与长上下文模式

切换至 `opt/10-main-dualbus-16g` 后，可直接使用根目录配置或 `OPT_16G/` 启动脚本：

```bash
# 使用配置文件启动（默认 409,600 上下文、弹性 KV 池）
./bin/basalt serve --config basalt_config_16g.json

# 或使用一键脚本（Linux）
./OPT_16G/start-5070ti.sh

# 400K–1M 长上下文省显存模式（启用 #5084 4路 VRAM KV 缓存 + #5086 staging）
KV_RESIDENT=host ./OPT_16G/start-5070ti.sh
```

Windows PowerShell：

```powershell
.\OPT_16G\start-5070ti.ps1
# 启用 host-KV 模式：
.\OPT_16G\start-5070ti.ps1 -KvResident host
```

## 5. 关键调优原则

1. **保持自动专家放置**：不要手动固定 `--expert-cache <N>` 或 `--resident-budget-gib`，以免关闭弹性扩展槽与自动借用机制。
2. **避免 `--mmap-experts` 与 WSL2**：96GB 物理内存足以零溢出常驻全部路由专家，使用原生 Linux 或原生 Windows 锁页内存可最大化吞吐。
3. **基准对比方法**：使用 `OPT_16G/run-bench.sh`（或 `.ps1`）的 `std` / `ctx400k` / `hostkv` 模式，在固定功耗墙与相同采样种子下执行 ABBA 交错测试；日常对话关注 `conv` 与 `prose`（`temperature=0.6`），而非仅看 greedy 模式下的 `struct` 峰值。

更多硬件层与 Windows 提速方案（核显输出释放显存、AM5/9700X BIOS 推荐参数、RTX 5070 Ti 超频参考值与 Windows 11 系统调优）详见 **[`TUNING.md`](./TUNING.md)**。

接入本地编码 Agent（OpenCode v2.6+ 配置、推荐工具/MCP 与避坑指南）详见 **[`OPENCODE.md`](./OPENCODE.md)**。
