# 全叠加实验版（7 个核心优化 PR 全部合进一个分支）

> 分支名：`opt/7-all-in-one`
> 仓库： https://github.com/Lucien-Young/basalt/tree/opt/7-all-in-one
> 适用硬件：RTX 5070 Ti 16GB（Blackwell sm_120）+ Ryzen 7 9700X（Zen 5 AVX-512）+ 96GB DDR5 双通道内存，目标上下文 400K（409,600）。

## 一句话定位

**这是你要的“全部加上”版本**：把第一类最值得实验的 7 个 PR（#3896、#4329、#4203、#4487、#3780、#4028、#3676）全部合并到一个可编译分支里。你可以直接拿它和 `opt/2`（主力基准）或 `opt/3`（双总线）对比，实测“全加”在你的 5070 Ti 上是更强还是互相拖后腿。

## 本分支组成

以 `opt/2-main-4203-avx512`（最新 main + #3896 + #4329 + 最新 #4203）为起点，依次把其余 4 个并行实验分支 `opt/3`（#4487）、`opt/4`（#3780）、`opt/5`（#4028）、`opt/6`（#3676）合并进来，最终包含全部 7 个 PR。

相对上游最新 `main`（`d7f166a2`）额外包含的 PR：

| PR | 标题 | 合并的 PR head |
| --- | --- | --- |
| [#3896](https://github.com/jesdga95/basalt/pull/3896) | kernels/mxfp4: eliminate AVX-512 STLF/sign-mask stalls and zero-spill sparse_down | `5131b27953bf` |
| [#4329](https://github.com/jesdga95/basalt/pull/4329) | mistral5: pack dense weights into one 256B-aligned arena | `88b6d5ab2166` |
| [#4203](https://github.com/jesdga95/basalt/pull/4203) | mistral5: single-GPU decode and prefill speedups (elastic weighted tiering, mixed-home sparse W_down, TC WY scan, vectorized streams/conv, coalesced relu2) | `225a3ddf0951` |
| [#4487](https://github.com/jesdga95/basalt/pull/4487) | mistral5: let the card compute part of a layer's experts in RAM | `d5759c30e96f` |
| [#3780](https://github.com/jesdga95/basalt/pull/3780) | mistral5: add hybrid --kv-resident host with incremental prompt KV staging | `c1de1c4870ec` |
| [#4028](https://github.com/jesdga95/basalt/pull/4028) | mistral5: a short read copies in its busiest experts, the CPU pool computes the others | `6a91dfb60768` |
| [#3676](https://github.com/jesdga95/basalt/pull/3676) | core, mistral5: opt-in smooth exponential-decay expert heat and hysteresis | `71c072363f13` |

同时自动包含最新 `main` 相对官方 `v0.11.0` 的新增红利：**#4112**（持续 decode 借显存补 drafter 专家）、**#4180**（修复长 prompt 随机 Xid 31 GPU 页错误，0.11.0 有该 bug）、**#4407**（稀疏 W_down 列主序重排等）、**#4314**（多列表格查找草稿）以及 Windows 单卡 pin 预算优化（#3646 等）。

### 全合并的真实合并过程与冲突处理记录
为尽量复用已验证过的合并结果，我们没有把 7 个裸 PR 从零乱揉，而是从 `opt/2` 出发依次合入 `opt/3`、`opt/4`、`opt/5`、`opt/6`（共同祖先都是 `opt/2`，所以 git 只需处理新增功能之间的交叉，不会重复触发 #4203 的文件拆分冲突）：

1. **并入 `opt/3`（#4487 双总线）**：正式源码与测试 **0 冲突**（仅 `OPT_16G` 分支说明文档因分支名不同冲突，已跳过并在最后统一写入本分支专属文档）。
2. **并入 `opt/4`（#3780 `--kv-resident host`）**：正式源码与测试 **0 冲突**。
3. **并入 `opt/5`（#4028 短 prompt routed 读）**：只有 **2 个文件、各 1 块冲突**（其余像 `prompt.cpp` 的 `begin()`、`session_forward.cpp` 的 `cpu_merge` 等 #4487 与 #4028 不重叠的部分全部自动干净合并）：
   - `src/models/mistral5/prompt.cpp` 析构函数 `~PromptPath()`：#3780 新增了 `kv_src_ready_`、`kv_copied_` 事件，#4028 新增了 `routed_close()` 调用和 `pass_ev_[0..1]`、`link_ev_[0..1]` 事件 → **保留 `routed_close()` 并把全部 10 个事件合并进同一个销毁列表**，外层的 `copy_`、`kv_copy_` 流销毁也原样保留。
   - `tests/models/mistral5/memory_plan_test.cpp` 末尾：#3780 加了 host KV 内存规划断言块（用局部变量 `h_ask`），#4028 加了双卡场景 `want(None, "a second card")` 断言（用变量 `ask`）→ **两组独立测试全部保留**，先跑 `ask` 再跑独立的 `h_ask` 块，状态互不污染。
4. **并入 `opt/6`（#3676 热度衰减）**：由于 #3676 早已被我们移植到 `expert_tier_fetch.cpp`，它与 #4487/#3780/#4028 触及的行**完全不重叠，正式源码自动干净合并（0 代码冲突）**。
5. **合并后跨功能源码断言（全部通过）**：已用脚本逐项核实合并后的 `model.cpp` 中 `s.admit_ratio`、`s.admit_floor`（#3676）、`s.ram_mapped`（#4487）、`s.weight_home_copies`、`s.prefer_copy_on_cold_tie`（#4203）**全部同时在位**，没有旧 `admit_margin` 残留；`lookup.cpp` 没有重复出现搬去 `expert_tier_fetch.cpp` 的函数；`prompt.cpp` 没有重复出现 `PromptPath::experts`；全目录重复方法定义数为 **0**；`prompt.cpp` 行数 ≤ 1,000 行。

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
| [`opt/7-all-in-one`](https://github.com/Lucien-Young/basalt/tree/opt/7-all-in-one) | **全叠加实验版**（7 个 PR 全部合进一个） | #3896、#4329、#4203、#4487、#3780、#4028、#3676 |

每个分支根目录都有：
- `basalt_config_16g.json`：可直接使用的配置文件（模型路径默认 `models/Mistral-5-Nano-Preview-MXFP4.basalt`，按需改文件名）。
- `OPT_16G/README.md`：当前分支的组成、冲突处理记录、编译方法、启动参数逻辑、实机测试方法。
- `OPT_16G/start-5070ti.sh` / `start-5070ti.ps1`：Linux / Windows 一键启动脚本（变量集中在脚本顶部/param 块里，方便改）。
- `OPT_16G/run-bench.sh` / `run-bench.ps1`：标准测速脚本（结果自动保存到 `./bench-results/`）。
- `OPT_16G/BENCHMARKS.md`：同硬件社区参考数据 + 空白实测记录表。
- `OPT_16G/PR-CATALOG.md`：**PR 分级总目录**（最值得实验 / 可能有用的场景特化 PR / 官方已内置 / 避坑黑名单 / 关键 Issue 全收录）
- `OPT_16G/PR-RESEARCH.md`：完整 PR 调研报告（含哪些 PR 不推荐、为什么 #3676/#4203 叠加要小心、自编译 PGO 等优化）。


---

## 一、编译方法（只编 Mistral 5 + sm_120，最省时间）

### Linux（强烈推荐原生 Linux 用于 16GB 显存卸载；GCC 13+，建议 CUDA 13.2 或 13.5）

```bash
# 1) 切到本分支
git checkout opt/7-all-in-one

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
git checkout opt/7-all-in-one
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

### 全叠加效果预期：不是 7 个百分比直接相加！
先建立合理预期：把 7 个 PR 全打开，**结果通常是“互补协同 + 收益稀释”混合**，可能出现三种情况：
- **协同互补的部分**：
  - `#4487`（GPU 直读 RAM 专家）和 `#3896`（CPU 算得更快）同时作用于同一层未命中专家：GPU 走 PCIe 带宽，CPU 走 DDR5 带宽，**两条带宽管道并行**，互不抢硬件资源（只会抢一点内存控制器总线带宽，但比串行强）。
  - `#4028`（短 prompt 用小 staging、不驱逐卡上热副本）和 `#4203`（`ext_` 弹性副本留存）协同：短追问不怎么做大规模专家搬运，decode 热副本留存更稳。
- **收益互相稀释的部分**：
  - `#4203` 把显存命中率推高后（作者测提升 7 个百分点），剩下的未命中专家变少 → `#4487` 和 CPU 池可分的“剩余 miss”变小，所以 `#4487` 在全叠加里的**边际增幅通常会比单独加在小基线上小一些**（这是正常的物理规律，不是失效）。
  - `#3676` 的迟滞提高了晋升门槛（`cand >= victim*1.25+1.0`），而我们为它选的 `oldest_slot` 热度分支侧重热度排序，与 #4203 的 `prefer_copy_on_cold_tie` 平局替换细节不完全同路——在全叠加里它可能帮倒忙，也可能配合。
- **资源争用点（尤其在 Windows 上）**：
  - `#3780`（`--kv-resident host`）会把 KV 行也放进**固定内存（host VMM）**。400k 上下文时大约多固定 **1.6 GiB** 系统内存。
  - 前面刚说过：**#4028 要求所有不在卡上的专家全部 pinned 才会开启 routed 读取**（差 1 层没 pin 住就全局关掉），**#4487 未 pin 的层也吃不到 GPU 直读**。
  - 所以在 **Windows 原生**下，如果 `#3780` 多占的 1.6 GiB 固定内存把某 1 层 RAM 专家挤出 pin 预算，会出现“**加了 #3780，结果连带把 #4028 全局关掉了**”的连锁反应！**在 Linux 原生下没有这个 DXGI pin 上限问题**，全叠加更容易全部生效。

### 本分支超实用的“免重编译开关”：`KV_RESIDENT`
#3780 是唯一一个不用重新编译就能开关的功能：
- **7 个全开（默认）**：直接运行 `start-5070ti.sh`（或 `.ps1`）——默认带 `--kv-resident host`。
- **关掉 #3780（其余 6 个照开）**：在 `opt/7` 上设 `KV_RESIDENT=0`（Linux：`KV_RESIDENT=0 ./OPT_16G/start-5070ti.sh`；Windows：`.\OPT_16G\start-5070ti.ps1 -KV_RESIDENT "0"`）。
- 配置文件 `basalt_config_16g.json` 默认写了 `"kv-resident": "host"`，想关就把值改成 `0`（或删掉该行）。

### 启动后怎么在日志里逐一确认 7 个功能都在工作？
| PR | 启动或运行日志里看什么确认它生效了 |
| --- | --- |
| #3896（CPU AVX-512） | 编译时目标文件是 `mxfp4_avx512.cpp`（启动日志 CPU pool 带宽 GB/s 或窗口耗时对比基线） |
| #4329（arena） | 启动加载权重耗时变短；dense 权重区占用少 ~290 MiB（用 `--gpu-plan` dry run 可看 weights 字节数对比） |
| #4203（加权副本） | 启动专家槽位日志里 `ext_` 槽数明显增加；decode 行 `hit=` 命中率提升 |
| #4487（双总线） | 启动 `experts:` 行末尾出现 `beside the card, which reads its part from RAM`；decode 时 `pcie=` 占比上升 |
| #3780（KV 放内存） | `KV_RESIDENT=host` 时启动 KV pool 日志带 `host-VMM` 字样；且 `expert homes` 每层卡上专家数比 `KV_RESIDENT=0` 时多 |
| #4028（短读路由） | **从第 2 次合适长度的读起**，日志打印 `prompt path: a routed read, ... experts a layer copied in, the pool computed ...`（首轮没打印是正常预热，不代表坏了） |
| #3676（热度衰减） | 无独立日志行（参数在 `pack.hpp` 编译进去），通过晋升命中曲线体现 |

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
.\OPT_16Gun-bench.ps1 -Mode std
.\OPT_16Gun-bench.ps1 -Mode ctx400k
```

把测到的数字填进本分支的 [`OPT_16G/BENCHMARKS.md`](BENCHMARKS.md)（里面已附同硬件 5070 Ti+9700X 的官方社区参考值）。完整的各 PR 取舍分析、不推荐 PR 黑名单、BIOS/核显/EXPO/Windows pin 调优见 [`OPT_16G/PR-RESEARCH.md`](PR-RESEARCH.md)。

## 下一步对比建议

- 把它和 `opt/2-main-4203-avx512`（没有双总线/#3780/#4028/#3676 的主力基准）以及 `opt/3-main-4203-dualbus`（只有双总线）对比 `conv`、`prose` 和 `struct`。
- 在 `opt/7` 上再分别用 `KV_RESIDENT=0` 跑一轮，看 #3780 在全叠加里是加分还是减分。
- 测完欢迎把数据填进 `BENCHMARKS.md`，或贴到 [Issue #1](https://github.com/Lucien-Young/basalt/issues/1)。需要“除了某 2 个 PR 以外全加”的其它子集组合，告诉 AI 助手编号即可生成新分支。

---

## 验证范围诚实说明

这些分支已完成：git 三方合并与原 PR 提交历史保留、逐块人工审查冲突解决，并通过了上游的非编译类检查：
`tools/flags/gen.py --check`、`tools/check_file_lines.py`（所有源码 ≤ 1,000 行）、`tools/check_model_layering.py`、`tools/test_flag_table.py`、`serve/tests/test_config.py`（72 passed）、`tools/check_stderr_logging.sh`、`tools/check_platform_boundary.sh`、`tools/check_cu_includes.sh`；另外验证了修改过的 C++ 文件括号配对、无重复成员函数定义、无残留冲突标记，启动/测速脚本通过了 `bash -n` 或 PowerShell AST 语法解析、配置 JSON 通过了 schema 与 `load_config_file` 校验。

**尚未在 RTX 5070 Ti 实机上做 CUDA/C++ 编译与运行测试**（整理分支的环境无 nvcc/MSVC）。首次在 5070 Ti 机器上编译后请先跑一轮 `run-bench` 冒烟验证。如遇任何编译报错，请保留完整编译错误日志用于排查。
