# 16GB 显存本地运行大模型 Basalt 调优分支 `opt/10-main-dualbus-16g`（Mistral 5 Nano 95B-A7B / RTX 5070 Ti）

> **16GB VRAM Basalt Optimization (`opt/10-main-dualbus-16g`)** — 基于上游 `jesdga95/basalt` `main`（`16c67cbae`，2026-12-28）构建的单卡 16GB NVIDIA Blackwell（RTX 5070 Ti / 5080 / 5060 Ti，`sm_120`）+ 64–96GB DDR5 专项优化分支，集成 DualBus（`#4487`）、Host-KV 16K 4 路 VRAM 缓存（`#5084` / `#5086`）、末轮检查点保留（`#5158`）与 CPU 专家池去竞争（`#5165`），面向 **Mistral 5 Nano（95B-A7B MXFP4）** 单流解码与 400K–1M 长上下文推理。

**Keywords:** `16GB VRAM local LLM` · `16G显存本地大模型` · `Basalt调优` · `RTX 5070 Ti 16GB` · `RTX 5080 16GB` · `RTX 5060 Ti 16GB` · `Blackwell sm_120` · `Mistral 5 Nano 95B-A7B` · `NemoChonk-Nano-95B-A7B` · `Muse Glimmer 1.5 30B STQ` · `Qwen4-35B-A3B` · `96GB DDR5` · `DualBus ram_mapped` · `400K context` · `host-KV 4-way cache` · `Ryzen 7 9700X AVX-512` · `Windows 11`

- **完整分支说明、编译与启动参数**：[`OPT_16G/README.md`](./OPT_16G/README.md)
- **基准测试方法与参考口径**：[`OPT_16G/BENCHMARKS.md`](./OPT_16G/BENCHMARKS.md)
- **硬件、BIOS、显卡超频与系统级提速指南**：[`OPT_16G/TUNING.md`](./OPT_16G/TUNING.md)
- **OpenCode 搭配 Basalt 最佳实践**：[`OPT_16G/OPENCODE.md`](./OPT_16G/OPENCODE.md)
- **默认 400K 配置文件**：[`basalt_config_16g.json`](./basalt_config_16g.json)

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


---

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/basalt-lockup-dark.png"><img src="assets/basalt-lockup-light.png" alt="Basalt" width="480"></picture></p>

Basalt is a local inference engine for large language models: **Qwen3.8-Flash-Next**, **DeepSeek-V4.1-Flash**, **Qwen3.8-27B**, **Qwen4-35B-A3B**, **Qwen3.6-35B-A3B** (opt-in), **Hy4.1-flash**, **Hy4-flash**, **Inkling 2 Mini**, **ERNIE-5.5-Flash**, **Gemma 4**, **GLM-5.3-Flash**, **Mistral 5 Nano** and **Muse Glimmer 1.5**. It runs
on an NVIDIA Blackwell GPU (sm_120) on Linux and Windows x64, and on the integrated Blackwell of the DGX Spark and the RTX Spark
(Arm64, sm_121), with what does not fit in VRAM
(the experts of a mixture-of-experts model) in system RAM, and optionally on more GPUs. The server speaks the OpenAI and Anthropic APIs. Website: [basaltllm.com](https://basaltllm.com).

<p align="center"><img src="docs/img/frontend.webp" alt="The Basalt web UI while a reply streams" width="720"></p>

**Help wanted:** spare Blackwell compute for testing? See [Contributing](CONTRIBUTING.md#other-ways-to-help).

Questions, help or just hanging out: join the [Discord](https://discord.gg/HMakYWw9G6).

<p align="center">
  <a href="https://github.com/sponsors/jesdga95"><img src="assets/donate/github.svg" height="44" alt="Sponsor on GitHub"></a>
  <a href="https://ko-fi.com/jesdga"><img src="assets/donate/kofi.svg" height="44" alt="Support on Ko-fi"></a>
  <a href="https://paypal.me/jesdga"><img src="assets/donate/paypal.svg" height="44" alt="Donate on PayPal"></a>
</p>

Installing a release for the first time? Follow the [step-by-step installation guide](docs/install.md).

## Requirements

- Linux x86-64 with AVX2, or Windows 10 1903+ x64, with an NVIDIA Blackwell GPU (compute capability 12.0) ([platforms](docs/platforms.md)).
- Or a DGX Spark or another GB10 machine: Linux Arm64 with its integrated Blackwell GPU (12.1) ([Arm64](docs/arm64.md)).
- Or an RTX Spark laptop: Windows on Arm with the N1X's integrated Blackwell GPU (12.1) and CUDA 13.4+ ([Arm64](docs/arm64.md#windows-on-arm)).
- Use an R580 or newer NVIDIA driver on x64 and Linux Arm64. Windows Arm64 needs R616 or newer. See [driver and library requirements](docs/platforms.md#release-archives).
- Native installs need CUDA 13 cuBLAS at runtime. Source builds need the CUDA 13 toolkit, CMake 3.30+ for presets or 3.24+ for [manual configuration](docs/building.md), and GCC 13+ on Linux or MSVC 19.44+ on Windows. The presets use Ninja on Linux and Visual Studio 2022+ with the C++ workload on Windows.
- Check [memory sizing](docs/metrics.md) and [GPU placement](docs/configuration/gpus.md) before downloading a pack. With `-DPEER_ADA=ON` or `-DPEER_AMPERE=ON`, [supported older cards](docs/configuration/gpus.md#an-older-peer-card) can handle experts for selected models. The main GPU must be Blackwell.
- The prebuilt Linux archives need glibc 2.38 and a libstdc++ with `GLIBCXX_3.4.32` (GCC 13's), so they do not run on Ubuntu 22.04 (glibc 2.35). Build from source or use the container image there ([platforms](docs/platforms.md#release-archives)).
- For the v0.9.0 Windows archives, install the
  [Visual C++ v14 Redistributable](https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist)
  matching the archive (x64 or Arm64). Without it, even `basalt.exe doctor` can exit silently with `0xC0000135`.
  Current source builds link the MSVC runtime statically by default.

## Quick start

Choose a [release](#prebuilt-release), [Docker](#docker) or a [source build](#build-from-source), then [load Qwen4](#load-qwen4).
This README follows `main`. For example, Hy4.1-flash support arrived after [v0.11.0](https://github.com/jesdga95/basalt/releases/tag/v0.11.0).
Check the README at your release tag for the features in that archive.

### Prebuilt release

Download the [latest archive](https://github.com/jesdga95/basalt/releases/latest) for your OS and CPU (Linux or Windows, x64 or Arm64).
Extract it and install [uv](https://docs.astral.sh/uv/getting-started/installation/). Substitute your extracted folder name below.
Run `uv sync` in the folder containing `pyproject.toml`, `uv.lock` and `serve/`.

```sh
cd basalt-vX.Y.Z-linux-x64
uv sync                                 # .venv with the packages uv.lock pins, and a Python 3.12-3.14 if the machine has none
```

Continue with [the native installation check](#check-a-native-installation).

### Docker

Install Docker and the NVIDIA container runtime on the host. From a clean checkout, build the image before adding local
configuration or secrets. It includes the Python environment, cuBLAS and FFmpeg runtime libraries.

```sh
git clone https://github.com/jesdga95/basalt
cd basalt
docker build -t basalt .
mkdir -p appdata/basalt models
```

To build just the Qwen4 and Flash-Next adapter, add `--build-arg BASALT_MODELS=qwen4exp` before the final dot.
See [architecture IDs](docs/building.md#building-only-some-models) for other choices. Skip ahead to [load Qwen4](#load-qwen4).

### Build from source

The release preset creates `.venv` and fetches uv if needed.

```sh
git clone https://github.com/jesdga95/basalt
cd basalt
cmake --workflow --preset release       # default models: bin/basalt, bin/basalt-bench, bin/basalt-vision, and .venv
```

See [building](docs/building.md#building-only-some-models) to select architectures or opt into the deprecated Qwen3.6-35B-A3B with `-DBASALT_MODELS=qwen35moe`.

### Check a native installation

Run `bin/basalt doctor` (PowerShell `.\bin\basalt.exe doctor`) after installing a release or building from source.
It checks the driver, GPU, cuBLAS and Python packages and warns if FFmpeg is missing. See the
[installation guide](docs/install.md) and [cuBLAS setup](docs/platforms.md#release-archives) for missing libraries.

### Load Qwen4

This example uses one Blackwell card. From the Basalt folder on the host, use [uv](https://docs.astral.sh/uv/getting-started/installation/) to download the [Qwen4 NVFP4 pack](docs/models/qwen4-35b-a3b.md):

```sh
uv tool run --from huggingface-hub hf download jesdga/Qwen4-35B-A3B-Basalt Qwen4-35B-A3B-NVFP4.basalt --local-dir models
```

`uv tool run` runs the Hugging Face CLI in a separate Python environment. If CMake fetched `uv` during a source build,
replace `uv` in the command with the executable path printed after `made by` in the configure output. Quote the path if it
contains spaces. In PowerShell, use `& "<path-to-uv.exe>" tool run ...`.

For a native install, save this as `basalt_config.json` in the Basalt folder. Relative paths start at the config file's directory.
For Docker, save it as `appdata/basalt/basalt_config.json` and change `model` to `/models/Qwen4-35B-A3B-NVFP4.basalt`.

```json
{
  "version": 2,
  "models": [{ "model": "models/Qwen4-35B-A3B-NVFP4.basalt", "alias": "qwen4", "gpu": 0, "kv": "int8", "max-context": 8192 }],
  "server": { "port": 8080 }
}
```

### Start the server

For **native installs**, [check the configuration](docs/configuration/config-check.md) before starting. In PowerShell use `.\bin\basalt.exe` in both commands.

```sh
bin/basalt config check basalt_config.json
bin/basalt serve --config basalt_config.json
```

For **Docker**, make sure UID 1000 can write to `appdata/basalt` (mounted at `/data`) and read the pack under `models/`.
Run these commands from the checkout. See [container permissions](docs/platforms.md#container-image) and [hardened deployment](docs/platforms.md#hardened-deployment).

```sh
docker run --rm -v "$PWD/appdata/basalt:/data" -v "$PWD/models:/models:ro" \
  --entrypoint basalt basalt config check /data/basalt_config.json

docker run --rm --runtime=nvidia \
  -e NVIDIA_VISIBLE_DEVICES=all \
  -v "$PWD/appdata/basalt:/data" \
  -v "$PWD/models:/models:ro" \
  -p 127.0.0.1:8080:8080 \
  basalt
```

### Try a chat

The server can answer requests at <http://127.0.0.1:8080/health> while weights are loading. Wait for `"loaded": true`,
then open the [web console](docs/console.md) at <http://127.0.0.1:8080> or use a second terminal.

Send the first message with the OpenAI-compatible API:

```sh
curl -sS http://127.0.0.1:8080/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model":"qwen4","messages":[{"role":"user","content":"Reply with the word ready."}],"max_tokens":32,"reasoning_effort":"none"}'
```

In PowerShell:

```powershell
$body = '{"model":"qwen4","messages":[{"role":"user","content":"Reply with the word ready."}],"max_tokens":32,"reasoning_effort":"none"}'
(Invoke-RestMethod -Uri 'http://127.0.0.1:8080/v1/chat/completions' -Method Post -ContentType 'application/json' -Body $body).choices[0].message.content
```

See [configuration](docs/configuration/index.md) and [example configurations](docs/configuration/examples.md) for other context sizes and multi-GPU setups.
The server's own API reference is at `/openapi.json`, rendered as Swagger UI at `/docs` and ReDoc at `/redoc` ([api](docs/api.md)).

## Models

| Model | Context | Drafter | Images | Pack | Precision |
|---|---|---|---|---|---|
| [Qwen3.8-Flash-Next](docs/models/qwen38-flash-next.md) | 262K, longer with YaRN | MTP | yes | [Hugging Face](https://huggingface.co/jesdga/Qwen3.8-Flash-Next-Basalt) | [precision](docs/precision/qwen38-flash-next.md) |
| [DeepSeek-V4.1-Flash](docs/models/deepseek41.md) | 1M | DSpark | yes | [1214](https://huggingface.co/jesdga/DeepSeek-V4.1-Flash-1214-Basalt), [1017](https://huggingface.co/jesdga/DeepSeek-V4.1-Flash-1017-Basalt) ([STQ](docs/models/deepseek41.md#community-stq-packs)) | [precision](docs/precision/deepseek41.md) |
| [Qwen3.8-27B](docs/models/qwen38-27b.md) | 262K | DFlash 2 | yes | [Hugging Face](https://huggingface.co/jesdga/Qwen3.8-27B-Basalt) | [precision](docs/precision/qwen38-27b.md) |
| [Qwen4-35B-A3B](docs/models/qwen4-35b-a3b.md) | 1M | DFlash 2, MTP | yes | [Hugging Face](https://huggingface.co/jesdga/Qwen4-35B-A3B-Basalt) ([STQ](docs/models/qwen4-35b-a3b.md#community-stq-packs)) | [precision](docs/precision/qwen4-35b-a3b.md) |
| [Qwen3.6-35B-A3B (deprecated, opt-in)](docs/models/qwen36-35b-a3b.md) | 262K | MTP | yes | [Hugging Face](https://huggingface.co/jesdga/Qwen3.6-35B-A3B-Basalt) | [precision](docs/precision/qwen36-35b-a3b.md) |
| [Hy4.1-flash](docs/models/hy41-flash.md) | 1M | DFly2.1 | yes | [NVFP4](https://huggingface.co/jesdga/Hy4.1-flash-Basalt), [standard Q6_K/Q5_K conversion](docs/models/hy41-flash.md#convert-from-bf16), or [community STQ](docs/models/hy41-flash.md#community-stq-packs) | [precision](docs/precision/hy41-flash.md) |
| [Hy4-flash](docs/models/hy4-flash.md) | 1M | DFly2 | yes | [Hugging Face](https://huggingface.co/jesdga/Hy4-flash-Basalt) ([hybrids](docs/models/hy4-flash.md#community-hybrid-packs), [STQ](docs/models/hy4-flash.md#community-stq-packs)) | [precision](docs/precision/hy4-flash.md) |
| [Inkling 2 Mini](docs/models/inkling2.md) | 1M | DSpark | yes | [Hugging Face](https://huggingface.co/jesdga/Inkling-2-Mini-Basalt) | [precision](docs/precision/inkling2.md) |
| [ERNIE-5.5-Flash](docs/models/ernie55.md) | 1M | DSpark | no | [Hugging Face](https://huggingface.co/florian862-art/ERNIE-5.5-Flash-Preview-Basalt) ([STQ](docs/models/ernie55.md#community-stq-packs)) | [precision](docs/precision/ernie55.md) |
| [Gemma 4](docs/models/gemma4.md) | 262K | assistant drafter | 26B A4B and 31B | [Hugging Face](https://huggingface.co/jesdga/Gemma-4-Basalt) | [precision](docs/precision/gemma4.md) |
| [Mistral 5 Nano](docs/models/mistral5.md) | 1M | MTP | yes | [Hugging Face](https://huggingface.co/jesdga/Mistral-5-Nano-Basalt) | [precision](docs/precision/mistral5.md) |
| [Muse Glimmer 1.5](docs/models/museglimmer.md) | 1M | DFlash 2 | yes | [Hugging Face](https://huggingface.co/jesdga/Muse-Glimmer-1.5-Basalt) ([STQ](docs/models/museglimmer.md#stq-packs)) | [precision](docs/precision/museglimmer.md) |
| [GLM-5.3-Flash](docs/models/glm-5-3-flash.md) | the pack's own | next-n, off by default | no | [convert from Unsloth's GGUFs](docs/models/glm-5-3-flash.md#pack) | [precision](docs/models/glm-5-3-flash.md#against-the-bf16-reference) |

Every model reads documents (PDF, text), and its drafter is on by default unless the table says otherwise.

STQ-Trellis packs reduce memory use by storing weights at lower bit rates. Compare [pack sizes and quality against BF16](docs/precision/index.md),
including [DeepSeek 1214 and 1017](docs/precision/deepseek41.md#1214-stq-packs) and [ERNIE 5.5](docs/precision/ernie55.md).
Check the [model guide](docs/models/index.md) for supported GPU layouts and context limits.

## Video

Qwen4-35B-A3B, Qwen3.8-Flash-Next, Qwen3.8-27B, Muse Glimmer 1.5 and the opt-in Qwen3.6-35B-A3B support video.
Enable `--vision` (`--vision dynamic` for Muse Glimmer) and install the FFmpeg runtime libraries for native installs.
See [video requests and limits](docs/running.md#video).

## Documentation

- **About:** [what Basalt is and who makes it](docs/about.md).
- **Setup:** [web console](docs/console.md), [GPU configuration](docs/configuration/gpus.md), [configuration validation](docs/configuration/config-check.md).
- **Run:** [running](docs/running.md), [metrics for sizing](docs/metrics.md), [configuration](docs/configuration/index.md), [models and the router](docs/configuration/models.md),
  [sampling](docs/configuration/sampling.md), [image sources](docs/configuration/image-sources.md),
  [documents](docs/configuration/documents.md),
  [diagnostics](docs/configuration/diagnostics.md), [platforms](docs/platforms.md).
- **Models:** [models](docs/models/index.md), [Flash-Next](docs/models/qwen38-flash-next.md), [DeepSeek](docs/models/deepseek41.md),
  [Qwen3.8-27B](docs/models/qwen38-27b.md), [Qwen4-35B-A3B](docs/models/qwen4-35b-a3b.md), [Qwen3.6-35B-A3B](docs/models/qwen36-35b-a3b.md), [Hy4.1-flash](docs/models/hy41-flash.md), [Hy4-flash](docs/models/hy4-flash.md), [Inkling 2 Mini](docs/models/inkling2.md),
  [ERNIE-5.5-Flash](docs/models/ernie55.md), [Gemma 4](docs/models/gemma4.md), [Mistral 5 Nano](docs/models/mistral5.md), [Muse Glimmer 1.5](docs/models/museglimmer.md),
  [GLM-5.3-Flash](docs/models/glm-5-3-flash.md), [the `.basalt` file](docs/model-file.md), [file format changes](docs/basalt-file-changelog.md).
- **Quality:** [precision](docs/precision/index.md), [method](docs/precision/quality-suite.md).
- **Build and develop:** [building](docs/building.md), [adding a model](docs/architecture/adding-a-model.md), [community runs](docs/community.md),
  [changelog](docs/changelog/index.md), [contributing](CONTRIBUTING.md).
- **Coding agents:** In a Basalt checkout, ask your agent to read [AGENTS.md](AGENTS.md) and follow [CONTRIBUTING.md](CONTRIBUTING.md) before changing or benchmarking Basalt.

## Credits

- **Code:** [Strata](https://github.com/Niko1221/Strata) (MIT), where Basalt started; [Infernix](https://github.com/Wallawalla47/Infernix)
  (Ian Ranson and contributors, Apache-2.0), whose kernels are adapted; [ggml and llama.cpp](https://github.com/ggml-org/llama.cpp)
  (MIT); and [NInfer](https://github.com/Neroued/ninfer) (Neroued and contributors, Apache-2.0), whose FP8, int8 and expert
  kernels are adapted. Licences: [THIRD_PARTY_LICENSES](THIRD_PARTY_LICENSES).
- **Models:** [Qwen](https://huggingface.co/Qwen), [DeepSeek](https://huggingface.co/deepseek-ai), [Tencent](https://huggingface.co/tencent) (Hy4.1-flash and Hy4-flash), Thinking Machines Lab (Inkling 2 Mini), [Baidu](https://huggingface.co/baidu) (ERNIE-5.5-Flash), [Google](https://huggingface.co/google) (Gemma 4), [Mistral AI](https://huggingface.co/mistralai) (Mistral 5 Nano) and [Meta](https://huggingface.co/meta-models) (Muse Glimmer 1.5), under the licences on their cards;
  [Unsloth](https://huggingface.co/unsloth)'s GGUFs; [NVIDIA](https://huggingface.co/nvidia)'s NVFP4 checkpoints;
  [QUASAR-QAT](https://huggingface.co/QUASAR-QAT/Qwen3.8-27B-QUASAR-NVFP4)'s NVFP4 27B (Apache-2.0); [z-lab](https://huggingface.co/z-lab/Qwen3.8-27B-DFlash2)'s DFlash 2 drafter.
- **Salty:** the animated Salty in the chat is [Cobble](https://github.com/DumiFlex/pixel-mascots), drawn by [DumiFlex](https://github.com/DumiFlex) (MIT).

Thank you to everyone who has [contributed](https://github.com/jesdga95/basalt/graphs/contributors) or
left a [tip](https://github.com/sponsors/jesdga95).

## License

MIT, see [LICENSE](LICENSE).
