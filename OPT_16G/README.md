# 多轮短/中提示词 TTFT 加速版（opt/2 + #4028 路由专家按需暂存）

> 分支名：`opt/5-routed-prefill`
> 仓库： https://github.com/Lucien-Young/basalt/tree/opt/5-routed-prefill
> 适用硬件：RTX 5070 Ti 16GB（Blackwell sm_120）+ Ryzen 7 9700X（Zen 5 AVX-512）+ 96GB DDR5 双通道内存，目标上下文 400K（409,600）。

## 一句话定位

专门解决 Mistral 5 Nano 多轮聊天 / Agent 工具调用中“每轮追加几百到几千 token，却要把每层几百个 RAM 专家全拷上卡”的老大难（社区 Issue #3316、#3231、#3483）。同时保留 `opt/2` 的 TC WY scan prefill 加速和 #4203 的加权专家副本。

## 本分支组成

在 `opt/2-main-4203-avx512` 基础上再合并 **#4028**（`mistral5: a short read copies in its busiest experts, the CPU pool computes the others`）。

相对上游最新 `main`（`d7f166a2`）额外包含的 PR：

| PR | 标题 | 合并的 PR head |
| --- | --- | --- |
| [#3896](https://github.com/jesdga95/basalt/pull/3896) | kernels/mxfp4: eliminate AVX-512 STLF/sign-mask stalls and zero-spill sparse_down | `5131b27953bf` |
| [#4329](https://github.com/jesdga95/basalt/pull/4329) | mistral5: pack dense weights into one 256B-aligned arena | `88b6d5ab2166` |
| [#4203](https://github.com/jesdga95/basalt/pull/4203) | mistral5: single-GPU decode and prefill speedups (elastic weighted tiering, mixed-home sparse W_down, TC WY scan, vectorized streams/conv, coalesced relu2) | `225a3ddf0951` |
| [#4028](https://github.com/jesdga95/basalt/pull/4028) | mistral5: a short read copies in its busiest experts, the CPU pool computes the others | `6a91dfb60768` |

同时自动包含最新 `main` 相对官方 `v0.11.0` 的新增红利：**#4112**（持续 decode 借显存补 drafter 专家）、**#4180**（修复长 prompt 随机 Xid 31 GPU 页错误，0.11.0 有该 bug）、**#4407**（稀疏 W_down 列主序重排等）、**#4314**（多列表格查找草稿）以及 Windows 单卡 pin 预算优化（#3646 等）。

### 合并与冲突处理记录（与 #4203 在 5 个文件冲突，全部精细合并）
1. `docs/precision/mistral5.md`：合并为一段连贯的 Prompt 精度说明，同时保留 #4203 的 `tanh.approx.f32` / BF16 TC WY scan 说明和 #4028 的 routed 读取（CPU 部分走 q8_1 激活）说明。
2. `src/models/mistral5/mistral5.cmake`：`model_mistral5` 源文件列表**同时包含 `prompt_experts.cpp`（#4203 拆出）和 `prompt_routed.cpp`（#4028 新增）**，并保留 #4028 新增的两个测试目标（`mistral5_routed_split_test`、`mistral5_queued_copy_test`）。
3. `src/models/mistral5/prompt.cpp`（7 个冲突块）：
   - `begin()` 开头早退：同时保留 `!aged_`（#4028：期间跑过 decode 窗口则重开表）与 `tier_epoch_ == backing_epoch()`（#4203：专家层后备存储 epoch 变化则重开）；
   - 初始化变量：加 `off_host_`、`off_pin_`、`routed_` 赋值，**不重复声明 `bool shrunk`**（上方第 322 行已声明）；
   - 空间循环：把 `stage_of(most)`（#4028：routed 读暂存只需容纳一层路由专家）嵌入 #4203 完整的 `ext_eligible` / `skip_shrink` / `loan_extra` 借尾逻辑中；
   - 表拷贝后检查与 `end()`：保留 #4203 的显式 `cudaError_t` 捕获、`ext_guard.active = false`、`tier_epoch_` 记录、`se`/`ce` 检查，加入 #4028 的 `copy_` 流同步（清空暂存与填充防竞争）、`up_h_`/`dn_h_` 表留存、`cpu_fut_` 等待、routed 统计日志与 `aged_` 复位。
   - 文件末尾大冲突块：保留 HEAD 为空（#4203 已把 `PromptPath::experts`、`expert_products` 等移到 `prompt_experts.cpp`），在 **`prompt_experts.cpp` 的 `PromptPath::experts`** 中干净加入 `if (staging_ && routed_) return experts_routed(...)` 分支及 pass 计时，**保留 #4203 的 `.fmt(l).sparse_down` 写法**（不回退 #4203 的改动）。
   - 解完后 `prompt.cpp` 共 986 行（通过 1,000 行上限检查）。
4. `session_forward.cpp`：在 `moe_finish` 开头加入 `if (w.prompt_rows(rows)) prompt_->cpu_merge(...)`（合并 CPU 池算好的 routed 行），同时保留 #4203 的 `moe_merge` 省略守卫及 `pdl_state().plain = 1` 块。
5. `session_prompt.cpp`：先执行 #4203 的 `ext_lent_bytes() > 0` 时 `prompt_end` 回收，再执行 `if (m_.experts_off()) prompt_->windows_ran();`，两者顺序安全兼容；#4028 在其它位置的自动合并改动（`judge_routed()`、`prompt_->routed()` 限 chunk、`stopped` 时关路径、异常时 `prompt_end`）均已核对保留。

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
git checkout opt/5-routed-prefill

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
git checkout opt/5-routed-prefill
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

### 本分支关注点与行为特点
- **为什么快**：512~1,024 行这种长度，全量把 ~420 个 RAM 专家拷上卡每层要花固定的大笔 PCIe 时间；#4028 按路由结果只拷行数最多的那批专家（暂存最多 128 槽半区），剩下的交给 CPU 池用内存副本同时算，而且**不占用/不驱逐卡上已有的常驻专家副本**。
- **首轮冷读 vs 后续轮次**（作者明确说明的机制）：
  - 刚启动还没测过 routed 读取时间时，估计值只有 pass 的时间（偏高），第一轮会走普通 chunk pass；
  - 跑过一次之后引擎有了链路、CPU 池、卡片的真实计时，遇到合适长度的短/中提示词就会选 routed；如果连续多次读同样长度而一直没选，也会定期重试一次。
  - 看日志判断有没有走 routed：`prompt path: a routed read, ... experts a layer copied in, the pool computed ...`（在 `end()` 时打印每层平均拷入专家数、CPU 计算 pair 数和测量耗时）。
- **何时退回普通路径**：`--reproducible` 或 `--diag-tier-frozen` 开启时、第二张卡存在时、专家在 SSD 文件层或未 pin 的 pageable RAM 时、或者实测下来拷贝全量专家更快（比如 PCIe 很快的长 prompt）时，引擎自动走原路径，不会变慢（作者 x16 对比测试所有尺寸均不慢于基线）。
- **测试建议**：用客户端对同一个 50K~200K 上下文长文档连续发 4~5 轮不同长度的新增追问（比如分别追加 ~300、~800、~3,000、~15,000 token 的新内容），记录每轮的 **TTFT（首 token 延迟）**，对比 `opt/2` 与 `opt/5`。另外脚本也可以正常跑 prefill 基准。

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

如果你是 Agent / 编程工具调用场景（每轮工具返回几百到几千 token），这个分支的体感收益往往比单纯 decode tok/s 提升 10% 更明显（少等好几秒 TTFT）。

---

附注：本分支 `tools/check_file_lines.py` 的 `SOURCE` 后缀表仅新增登记了 `.ps1`（与 `.sh` 一样受 1,000 行上限检查），让自带 PowerShell 脚本能通过仓库文件分类检查。

## 验证范围诚实说明

这些分支已完成：git 三方合并与原 PR 提交历史保留、逐块人工审查冲突解决，并通过了上游的非编译类检查：
`tools/flags/gen.py --check`、`tools/check_file_lines.py`（所有源码 ≤ 1,000 行）、`tools/check_model_layering.py`、`tools/test_flag_table.py`、`serve/tests/test_config.py`（72 passed）、`tools/check_stderr_logging.sh`、`tools/check_platform_boundary.sh`、`tools/check_cu_includes.sh`；另外验证了修改过的 C++ 文件括号配对、无重复成员函数定义、无残留冲突标记，启动/测速脚本通过了 `bash -n` 或 PowerShell AST 语法解析、配置 JSON 通过了 schema 与 `load_config_file` 校验。

**尚未在 RTX 5070 Ti 实机上做 CUDA/C++ 编译与运行测试**（整理分支的环境无 nvcc/MSVC）。首次在 5070 Ti 机器上编译后请先跑一轮 `run-bench` 冒烟验证。如遇任何编译报错，请保留完整编译错误日志用于排查。
