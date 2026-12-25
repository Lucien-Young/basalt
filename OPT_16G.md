# Mistral 5 Nano 16GB 优化分支导航 — 当前：`opt/7-all-in-one`（全叠加版）

这是把 7 个核心优化 PR 全部合在一起的实验分支。

- **分支专属说明与“全叠加”利弊分析**：[`OPT_16G/README.md`](OPT_16G/README.md)
- **PR 分级总目录（最值得实验 / 可能有用 / 已内置 / 不推荐 全收录）**：[`OPT_16G/PR-CATALOG.md`](OPT_16G/PR-CATALOG.md)
- 完整调研报告：[`OPT_16G/PR-RESEARCH.md`](OPT_16G/PR-RESEARCH.md)
- 启动脚本：[`OPT_16G/start-5070ti.sh`](OPT_16G/start-5070ti.sh)、[`OPT_16G/start-5070ti.ps1`](OPT_16G/start-5070ti.ps1)
- 测速脚本：[`OPT_16G/run-bench.sh`](OPT_16G/run-bench.sh)、[`OPT_16G/run-bench.ps1`](OPT_16G/run-bench.ps1)
- 配置文件：[`basalt_config_16g.json`](basalt_config_16g.json)
- 新手总导读（在 `guide` 分支）：[START_HERE.md](https://github.com/Lucien-Young/basalt/blob/guide/START_HERE.md)

> 提示：本分支默认 7 个全开（含 `--kv-resident host`）。想不重编译关掉 #3780，用 `KV_RESIDENT=0 ./OPT_16G/start-5070ti.sh`（Windows 传 `-KV_RESIDENT "0"`）。
