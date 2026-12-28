# Opt10：2026-12-28 最新上游 main + DualBus + Host-KV 4路缓存 + CPU池去竞争

> 分支名：`opt/10-main-dualbus-16g`
> 适用硬件：RTX 5070 Ti 16GB（Blackwell `sm_120`）+ Ryzen 7 9700X（Zen 5 AVX-512）+ 96GB DDR5 双通道内存，目标上下文 400K（`409600`）。

## 一句话定位

`opt/10-main-dualbus-16g` 取代旧的 12-25 基底分支（`opt/2` / `opt/3` / `opt/7` / `opt/9`）：
1. **同步到 2026-12-28 最新上游 `main`（`16c67cbae`，比旧基底领先 400 个 commit）**——旧分支里的 `#4203`、`#3896`、`#4329`、`#4028`、`#3780` 全部已被上游原生吸收，同时自动获得上游新增的 `#3502`（VMM 分段借用）、`#4626`（Tensor-Core GDP 16-chunk prefill）、`#4333`（1024 行内短 prompt 走 decode 窗口）、`#4874`、输出投影/gate norm 重叠（`32c94d5`）、CPU L3 切片交错（`ef33fb9`）、单卡预取热保护（`f0c2f85`）以及 2 分钟内净编优化（`#4969`）。
2. **在此之上精选合入 5 个尚未合入上游、对 16GB + 9700X + 400K 最有益的未合并 PR**，零多余包袱。

## 相对上游最新 `main`（`16c67cbae`）合入的 PR

| PR | 内容 | 对 5070 Ti 16GB + 9700X 的价值 |
| --- | --- | --- |
| [#4487](https://github.com/jesdga95/basalt/pull/4487) | `mistral5: let the card compute part of a layer's experts in RAM`（DualBus `ram_mapped`，基于 12-26 新版并保留 `opt9` 对 `backing_epoch_` 顺序与 `d_split` 增量同步的两处并发修复） | GPU 走 PCIe 与 CPU 专家池并行计算内存专家，在 400K 深上下文/显存紧张时补充约 3%–10% decode 吞吐 |
| [#5084](https://github.com/jesdga95/basalt/pull/5084) | `mistral5: add 16K 4-way VRAM KV cache for --kv-resident host` + 批处理接线与 Fibonacci 哈希优化 | 开启 `--kv-resident host` 把 400K/1M 长上下文 KV 放内存省显存时，用 16K 4 路组相联 VRAM 缓存兜底热点 KV 行，大幅缓解 PCIe 读 KV 降速（不开 `--kv-resident host` 时零开销） |
| [#5086](https://github.com/jesdga95/basalt/pull/5086) | `mistral5: plan and own host-KV prompt staging in PromptPath::begin` | 修复 `--kv-resident host` 搭配自动专家放置时，因显存被专家填满导致 KV staging 分配失败、长上下文 prefill 暴跌 30 倍以上的问题 |
| [#5158](https://github.com/jesdga95/basalt/pull/5158) | `serve: retain the last user/tool turn as a prompt-cache checkpoint` | 多轮对话/Agent 修改或微调最后一条用户消息时，不再把整个长上下文缓存打回起点重算 |
| [#5165](https://github.com/jesdga95/basalt/pull/5165) | `ExpertPool` 64B 缓存行对齐 + 消除热点原子计数器竞争 + 短对齐任务切分修复（含 AVX-VNNI-INT8 IQ 扩展） | 消除 CPU 专家池多线程伪共享与热路径原子争用，降低 9700X 同步尾延迟 |

## 编译方法（只编 `mistral5` + `sm_120`，最快且最省运行期模块开销）

### Linux（推荐原生 Linux，GCC 13+，建议 CUDA 13.2+）

```bash
git checkout opt/10-main-dualbus-16g
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
  -DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120 \
  -DBASALT_HOST_TUNE=znver5 -DBUILD_TESTING=OFF
cmake --build build -j 16
```

### Windows 11 原生（PowerShell，VS 2022+ / CUDA 13）

```powershell
git checkout opt/10-main-dualbus-16g
cmake --preset release -DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120
cmake --build --preset release
.\bin\basalt.exe doctor
```

## 启动与测速

```bash
# Linux 默认启动（400K 上下文，弹性 KV 驻留 VRAM）：
chmod +x OPT_16G/*.sh
./OPT_16G/start-5070ti.sh

# 如需测试 400K/1M 极限省显存（开启 #5084 + #5086 的 host-KV 4路缓存加速）：
KV_RESIDENT=host ./OPT_16G/start-5070ti.sh

# 标准测速 & 400K 测速：
./OPT_16G/run-bench.sh std
./OPT_16G/run-bench.sh ctx400k
./OPT_16G/run-bench.sh hostkv
```

```powershell
# Windows PowerShell：
powershell -ExecutionPolicy Bypass -File .\OPT_16G\start-5070ti.ps1
# 开启 host-KV 模式：
.\OPT_16G\start-5070ti.ps1 -KvResident host
# 测速：
.\OPT_16G\run-bench.ps1 -Mode std
.\OPT_16G\run-bench.ps1 -Mode ctx400k
.\OPT_16G\run-bench.ps1 -Mode hostkv
```

> 提示：Windows 下若 RTX 5070 Ti 同时接显示器，建议把 `-VramReserveMib` 调至 `700` 或 `1024` 防止 WDDM 共享内存分页掉速。

## 静态与配置检查记录

本分支合并与冲突解决后，已通过上游静态/配置检查：
- `git diff --check`（无残留冲突标记与空白错误）
- `tools/flags/gen.py --check`
- `tools/check_model_layering.py`
- `tools/test_flag_table.py`
- `serve/tests/test_config.py`
- `basalt_config_16g.json` Schema 校验与脚本语法检查

注：打包环境无 CUDA 编译器，首次在 5070 Ti 实机编译后建议先跑 `run-bench` 的 `std` 与 `ctx400k` 对照测试。
