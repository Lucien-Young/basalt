# 激进冲刺版（opt/2 + #4487 DDR5+PCIe 双总线专家分担）

> 分支名：`opt/3-main-4203-dualbus`
> 仓库： https://github.com/Lucien-Young/basalt/tree/opt/3-main-4203-dualbus
> 适用硬件：RTX 5070 Ti 16GB（Blackwell sm_120）+ Ryzen 7 9700X（Zen 5 AVX-512）+ 96GB DDR5 双通道内存，目标上下文 400K（409,600）。

## 一句话定位

冲击 16GB 显存下日常对话 decode 速度的旗舰实验分支。把原本“GPU 干等 CPU 算未命中专家”改成“GPU 自己通过 PCIe 从内存读一部分专家来算 + CPU 同时算剩下的”，并且按窗口实际耗时自适应调整两边份额。

## 本分支组成

在 `opt/2-main-4203-avx512` 基础上再合并 **#4487**（`mistral5: let the card compute part of a layer's experts in RAM`）。

相对上游最新 `main`（`d7f166a2`）额外包含的 PR：

| PR | 标题 | 合并的 PR head |
| --- | --- | --- |
| [#3896](https://github.com/jesdga95/basalt/pull/3896) | kernels/mxfp4: eliminate AVX-512 STLF/sign-mask stalls and zero-spill sparse_down | `5131b27953bf` |
| [#4329](https://github.com/jesdga95/basalt/pull/4329) | mistral5: pack dense weights into one 256B-aligned arena | `88b6d5ab2166` |
| [#4203](https://github.com/jesdga95/basalt/pull/4203) | mistral5: single-GPU decode and prefill speedups (elastic weighted tiering, mixed-home sparse W_down, TC WY scan, vectorized streams/conv, coalesced relu2) | `225a3ddf0951` |
| [#4487](https://github.com/jesdga95/basalt/pull/4487) | mistral5: let the card compute part of a layer's experts in RAM | `d5759c30e96f` |

同时自动包含最新 `main` 相对官方 `v0.11.0` 的新增红利：**#4112**（持续 decode 借显存补 drafter 专家）、**#4180**（修复长 prompt 随机 Xid 31 GPU 页错误，0.11.0 有该 bug）、**#4407**（稀疏 W_down 列主序重排等）、**#4314**（多列表格查找草稿）以及 Windows 单卡 pin 预算优化（#3646 等）。

### 合并与冲突处理记录（#4487 与 #4203 共 4 个文件、6 个冲突块，全部保留双方功能）
1. `docs/precision/mistral5.md`：两边各加了一节质量报告 → **两节全部保留**（先 #4203 节，后 #4487 `Experts in RAM on the card` 节）。
2. `include/basalt/core/expert_tier.hpp`：`ExpertTierSpec` 里 #4203 加了 `weight_home_copies` 和 `prefer_copy_on_cold_tie`，#4487 加了 `ram_mapped` → **三个字段全部保留**（已确认 `#4203` 原代码无 `ram_mapped` 字段，不存在重复成员）。
3. `src/core/expert_tier_ram.cpp`：#4203 加 `++backing_epoch_;`，#4487 加 `ram_device_` 设备地址表初始化 → **两段同时保留**（顺序执行互不干扰）。
4. `src/models/mistral5/experts.cpp`（3 块）：
   - `place()`：保留 #4487 在非增量全量更新时上传 `d_split` RAM 指针表（含 `cudaError_t` 检查与 `residency.fail()`），并保留 #4203 的 `seen_res`/`seen_ram` 增量与全量 `remember()` 同步逻辑；
   - `ring()`：保留 #4203 在全部专家驻留卡上时的 `moe_ring` 空跑省略（该条件成立时 `p.splits()` 必为 false，逻辑完全兼容），同时保留 `RamSplit split` 构造并传给 `moe_ring`；
   - `merge()`：保留 #4203 的全驻留 `moe_merge` 省略，同时采用 #4487 的 `window_tab(l)`（未开启 split 时它就是 `tab(l)`）和末尾参数 `p.splits()`。
- `session_forward.cpp` 中 #4487 自动合入的 `off ? ex.window_tab(...) : ex.tab(...)` 与该改法完全自洽。

## 本 fork 分支导航

仓库地址：https://github.com/Lucien-Young/basalt

| 分支 | 定位 | 包含的额外 PR（相对最新 main `d7f166a2`） |
| --- | --- | --- |
| [`main`](https://github.com/Lucien-Young/basalt/tree/main) | 纯净上游最新 main（未加任何改动，纯净基线） | 无（自带 0.11.0 之后的 #4112、#4180、#4407、#4314 等） |
| [`opt/1-main-avx512-arena`](https://github.com/Lucien-Young/basalt/tree/opt/1-main-avx512-arena) | 最小侵入增强版 | #3896、#4329 |
| [`opt/2-main-4203-avx512`](https://github.com/Lucien-Young/basalt/tree/opt/2-main-4203-avx512) | **推荐主力稳定版**（你现有路线的现代升级版） | #3896、#4329、#4203（最新 head `225a3ddf`） |
| [`opt/3-main-4203-dualbus`](https://github.com/Lucien-Young/basalt/tree/opt/3-main-4203-dualbus) | 激进冲刺版（DDR5+PCIe 双总线） | `opt/2` 全部 + #4487 |
| [`opt/4-longctx-kvhost`](https://github.com/Lucien-Young/basalt/tree/opt/4-longctx-kvhost) | 400K 长上下文省显存版（KV 行驻留内存） | `opt/2` 全部 + #3780 |
| [`opt/5-routed-prefill`](https://github.com/Lucien-Young/basalt/tree/opt/5-routed-prefill) | 多轮短/中提示词 TTFT 加速版 | `opt/2` 全部 + #4028 |
| [`opt/6-heat3676-on-b2`](https://github.com/Lucien-Young/basalt/tree/opt/6-heat3676-on-b2) | #3676 留存对照版（检验 #3676 是否该留） | `opt/2` 全部 + #3676 |

每个分支根目录都有：
- `basalt_config_16g.json`：可直接使用的配置文件（模型路径默认 `models/Mistral-5-Nano-Preview-MXFP4.basalt`，按需改文件名）。
- `OPT_16G/README.md`：当前分支的组成、冲突处理记录、编译方法、启动参数逻辑、实机测试方法。
- `OPT_16G/start-5070ti.sh` / `start-5070ti.ps1`：Linux / Windows 一键启动脚本（变量集中在脚本顶部/param 块里，方便改）。
- `OPT_16G/run-bench.sh` / `run-bench.ps1`：标准测速脚本（结果自动保存到 `./bench-results/`）。
- `OPT_16G/BENCHMARKS.md`：同硬件社区参考数据 + 空白实测记录表。
- `OPT_16G/PR-RESEARCH.md`：完整 PR 调研报告（含哪些 PR 不推荐、为什么 #3676/#4203 叠加要小心、自编译 PGO 等优化）。


---

## 一、编译方法（只编 Mistral 5 + sm_120，最省时间）

### Linux（强烈推荐原生 Linux 用于 16GB 显存卸载；GCC 13+，建议 CUDA 13.2 或 13.5）

```bash
# 1) 切到本分支
git checkout opt/3-main-4203-dualbus

# 2) 快速 Release 构建：只编 mistral5 架构和 sm_120，关闭测试目标加快编译
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120 -DBUILD_TESTING=OFF

cmake --build build -j 16
# 构建会自动通过 python_env 目标运行 uv 创建 .venv（需 python3.12+ 环境支持，uv 不在 PATH 时 cmake 会自动下载校验版 uv）
```

**Zen 5（9700X）专属编译增强（可选，Linux GCC 专属）**：
- 想加 Zen 5 `-mtune` 指令调度优化：在 configure 时加 `-DBASALT_HOST_TUNE=znver5`。
- 想做 PGO（对 CPU 池与 host 调度有额外收益）：见本分支 `OPT_16G/PR-RESEARCH.md` 第 5.3 节的分步命令（`BASALT_PGO=GENERATE` → 跑 bench 和真实负载 → `BASALT_PGO=USE`）。PGO 编译的模型不要换源码路径和编译选项。

### Windows 11 原生（Visual Studio 2022 17.x+ / VS 18，MSVC 19.44+，CUDA 13）

在普通 PowerShell 里（官方 preset 使用 Visual Studio 生成器，不需要先开 Developer Prompt）：

```powershell
git checkout opt/3-main-4203-dualbus
cmake --preset release -DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120
cmake --build --preset release
```

编译产物在 `./bin/basalt.exe` 和 `./bin/basalt-bench.exe`，并自动创建 `.venv`。
运行前确保系统找得到 CUDA 13 的 `cublas64_13.dll` 和 `cublasLt64_13.dll`（安装 CUDA 13 toolkit，或把对应 `bin/x64` 放到 PATH / 拷到 `bin/` 下）。先跑一次自检：

```powershell
.inasalt.exe doctor
```

### 下载模型权重包（如果还没有 `.basalt` 包）

官方 MXFP4 pack（55.15 GiB 含视觉，纯文本运行时不加载视觉编码器）：

```bash
# 装 huggingface_hub 后：
hf download jesdga/Mistral-5-Nano-Basalt Mistral-5-Nano-Preview-MXFP4.basalt --local-dir models
```

把文件放在仓库根目录的 `models/Mistral-5-Nano-Preview-MXFP4.basalt`（或者启动脚本用第一个参数指定你自己的模型路径；改配置文件则改 `basalt_config_16g.json` 里的 `"model"` 字段，路径相对于配置文件所在目录）。

---

## 二、启动方法（已按你的 400K + 96GB 内存调好安全默认）

### 方式 A：一键脚本（推荐，参数集中好改）

Linux：

```bash
chmod +x OPT_16G/*.sh
./OPT_16G/start-5070ti.sh
# 指定模型路径：
./OPT_16G/start-5070ti.sh ./models/Mistral-5-Nano-Preview-MXFP4.basalt
# 测试 CPU 线程数（9700X 建议测 7 / 9 / 10 / 11）：
POOL_WORKERS=10 ./OPT_16G/start-5070ti.sh
```

Windows PowerShell：

```powershell
powershell -ExecutionPolicy Bypass -File .\OPT_16G\start-5070ti.ps1
# 或直接带参数：
.\OPT_16G\start-5070ti.ps1 -PoolWorkers 10
```

### 方式 B：配置文件启动

仓库根目录自带 `basalt_config_16g.json`（与本分支脚本默认参数一致，已用 JSON Schema 和 `serve/config.py` 校验）：

```bash
# Linux:
./bin/basalt serve --config basalt_config_16g.json
# Windows:
.inasalt.exe serve --config basalt_config_16g.json
```

注意：用 `--config` 时**不要再同时传位置参数模型或 `--model`**（配置文件的 `"model"` 字段已经指定了模型，路径相对于 JSON 文件所在目录）。命令行参数优先级高于配置文件。

启动后浏览器打开 `http://127.0.0.1:8080`（或脚本里设定的 `--port`），也支持 OpenAI `/v1/chat/completions` 和 Anthropic `/v1/messages` 兼容接口（接入你自己的客户端）。

### 本分支关注点与生效条件
- **生效前提**：
  - 对应 RAM 专家层必须被 CUDA pin 住（`pinned_blob` 非空才进 GPU 直读表，未 pin 的层自动退回 CPU 计算，不会出错但吃不到那层的双总线收益）。
  - 没有第二张卡（`gpu-mode one`，脚本固定 `--gpu 0`），没有 SSD 文件层专家（`--reproducible` 时份额固定在一半，`--diag-tier-frozen` 时关闭）。
  - 本分支在 `model.cpp` 自动设置了 `s.ram_mapped = true`（单卡且非 frozen），让 RAM 专家按映射方式注册固定内存。
- **PCIe 带宽直接决定上限**：GPU 每多算一个 RAM 专家就要从内存搬 3.19 MiB 权重上卡。PCIe 5.0 x16（H2D ~50 GB/s）比 PCIe 4.0 x16（~28 GB/s）宽裕得多。启动后观察日志里 `pcie=` 占用与自适应份额是否稳定、CPU 层末等待是否减少。
- **数值说明**：GPU 算 `W_down` 时输入按 `q8_1` 舍入，稀疏 CPU 内核读 FP32 输入，所以专家分给哪边算会带来极微小舍入差异（作者 417 会话质量套件 KLD/top-1 配对差异在噪声内）。不要用 `--reproducible`（会让它固定份额失去自适应调优意义）。
- **建议测试方法**：与 `opt/2` 用**完全相同的启动参数**（直接拿 `opt/2` 的脚本跑两个分支）做 ABBA 对比，看 `conv`/`prose` 的实际 tok/s 和 `ms/window`。

### 为什么脚本默认这样配（重要避坑清单）

1. **`--max-context 409600`**：必须写整数，`400k` 会被拒（`exit 78`）。配 `--kv-pool on`（弹性 KV 池），未用到的上下文空间先借给专家副本，对话真变长了再还给 KV。
2. **`--max-running 1` + `--spec 4`**：单槽 + 3 草稿是开启 32 行验证窗口、#4112 临时借显存补全 drafter 专家的条件。`--max-running` 不要为单流提速而调高。
3. **不加 `--expert-cache <数字>`、不加 `--resident-budget-gib`**：这些会关闭自动放置机制（`automatic_copies()` 为 false），让 #4112 和弹性借用失效。96GB 内存全部专家驻留 RAM（`spill/file = 0`）是最佳形态。
4. **不加 `--mmap-experts`**：它的含义是“退出常驻 RAM 模式改用文件映射”，对你 96GB 内存是负优化。
5. **不加 `--reproducible`**：它会关掉 #4112 临时副本，还会关掉 `opt/5` 的 routed 读取；只在你要验证“两次运行逐 token 一致”时才临时加。
6. **`--checkpoint-pool-mib 1024`**：比默认 4,096 少固定 3 GiB 内存，给 Windows 的专家层固定内存（pin）让位（Linux 也有益）。
7. **采样温度与速度的关系**：网页里把 `temperature` 设为 `0` 时才能触发最长 31 token 的后缀/重复序列查找草稿（遇到代码、JSON、重复格式会看到速度突然飙到几百 t/s）；`temperature > 0` 时走 MTP 3 草稿，速度主要看 `conv`/`prose` 基线。**比速度时务必固定 temperature 对比。**

---

## 三、测速与结果记录

```bash
# Linux（结果自动 tee 到 ./bench-results/ 下）：
./OPT_16G/run-bench.sh std       # 与社区同硬件官方基准完全同口径（59375 ctx, kv int8）
./OPT_16G/run-bench.sh ctx400k   # 你的 409600 上下文目标场景
./OPT_16G/run-bench.sh deep      # 256K 长 prompt prefill（可选，测深上下文 staging）
```

```powershell
# Windows：
.\OPT_16G
un-bench.ps1 -Mode std
.\OPT_16G
un-bench.ps1 -Mode ctx400k
```

把测到的数字填进本分支的 [`OPT_16G/BENCHMARKS.md`](BENCHMARKS.md)（里面已附同硬件 5070 Ti+9700X 的官方社区参考值）。完整的各 PR 取舍分析、不推荐 PR 黑名单、BIOS/核显/EXPO/Windows pin 调优见 [`OPT_16G/PR-RESEARCH.md`](PR-RESEARCH.md)。

## 下一步对比建议

若 #4487 在你的 PCIe 和内存条件下提升明显，它就应当成为日常对话的主力候选；若想再叠加 `--kv-resident host`（长上下文）或 `#4028`（短 prompt），可在确认单独收益后自行把对应分支 merge 进来（`#4487` 与 `#3780` 已验证互相干净合并无冲突）。

---

附注：本分支 `tools/check_file_lines.py` 的 `SOURCE` 后缀表仅新增登记了 `.ps1`（与 `.sh` 一样受 1,000 行上限检查），让自带 PowerShell 脚本能通过仓库文件分类检查。

## 验证范围诚实说明

这些分支已完成：git 三方合并与原 PR 提交历史保留、逐块人工审查冲突解决，并通过了上游的非编译类检查：
`tools/flags/gen.py --check`、`tools/check_file_lines.py`（所有源码 ≤ 1,000 行）、`tools/check_model_layering.py`、`tools/test_flag_table.py`、`serve/tests/test_config.py`（72 passed）、`tools/check_stderr_logging.sh`、`tools/check_platform_boundary.sh`、`tools/check_cu_includes.sh`；另外验证了修改过的 C++ 文件括号配对、无重复成员函数定义、无残留冲突标记，启动/测速脚本通过了 `bash -n` 或 PowerShell AST 语法解析、配置 JSON 通过了 schema 与 `load_config_file` 校验。

**尚未在 RTX 5070 Ti 实机上做 CUDA/C++ 编译与运行测试**（整理分支的环境无 nvcc/MSVC）。首次在 5070 Ti 机器上编译后请先跑一轮 `run-bench` 冒烟验证。如遇任何编译报错，请保留完整编译错误日志用于排查。
