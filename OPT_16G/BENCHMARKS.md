# 基准测试规范与参考（`opt/10-main-dualbus-16g`）

## 社区同硬件参考基线

以下为上游社区公开提交的单卡 16GB Blackwell 基准记录（`docs/community/runs/mistral-5-nano/`），可用于横向对照：

| 硬件与环境 | 引擎版本 | 上下文 / KV | `conv` (tok/s) | `struct` (tok/s) | `prose` (tok/s) | `pp16k` (tok/s) | `pp64k` (tok/s) |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: |
| RTX 5070 Ti 16GB + Ryzen 7 9700X (Linux, 300 W, `d1b3cd07`) | v0.11.0 | 59,375 / `int8` | 153.7 | 602.3 | 172.7 | 8,759 | 10,376 |
| RTX 5060 Ti 16GB + Ryzen 9 9900X (Linux, `df2d868a`) | v0.11.0 | 59,375 / `int8` | 124.9 | 577.1 | 121.1 | — | — |
| RTX 5060 Ti 16GB + Core Ultra 9 285K (Windows, `7248c014`) | v0.11.0 | 59,375 / `int8` | 111.4 | 470.1 | 112.1 | — | — |

> 注：`basalt-bench` 内置夹具中 `conv` 与 `prose` 采用采样解码（`temperature = 0.6`），更能代表真实对话速度；`struct` 采用贪婪解码（`temperature = 0`），会触发最长 31 token 的后缀查找草稿窗口。

## 推荐测速命令

```bash
# Linux
./OPT_16G/run-bench.sh std       # 59,375 上下文，与上表同口径
./OPT_16G/run-bench.sh ctx400k   # 409,600 上下文（VRAM KV）
./OPT_16G/run-bench.sh hostkv    # 409,600 上下文（--kv-resident host + #5084/#5086）
```

```powershell
# Windows PowerShell
.\OPT_16G\run-bench.ps1 -Mode std
.\OPT_16G\run-bench.ps1 -Mode ctx400k
.\OPT_16G\run-bench.ps1 -Mode hostkv
```

## 公平对比原则

1. **ABBA 交错测试**：对比纯净上游 `main` 与 `opt/10-main-dualbus-16g` 时，按 `A -> B -> B -> A` 顺序在相同功耗墙与接近温度下取均值。
2. **核对启动日志**：确认 `expert homes of 512 per layer` 中 `file 0`（零 SSD 溢出）以及 `layers not pinned` 数量为 0。
3. **固定采样参数**：对比时保持 `--seed 1` 与相同温度设置，不跨温度比较解码速率。
