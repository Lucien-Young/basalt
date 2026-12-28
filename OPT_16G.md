# Mistral 5 Nano 16GB 显存优化分支导航（`opt/10-main-dualbus-16g`）

当前查看的是最新一代综合优化分支 **`opt/10-main-dualbus-16g`**（基于 2026-12-28 上游最新 `main` `16c67cbae`）。

- 本分支完整调优说明（基底变化、合入 PR、编译方法、启动与 400K 调优）：[`OPT_16G/README.md`](OPT_16G/README.md)
- 一键启动脚本：[`OPT_16G/start-5070ti.sh`](OPT_16G/start-5070ti.sh)（Linux）、[`OPT_16G/start-5070ti.ps1`](OPT_16G/start-5070ti.ps1)（Windows）
- 标准测速脚本：[`OPT_16G/run-bench.sh`](OPT_16G/run-bench.sh)、[`OPT_16G/run-bench.ps1`](OPT_16G/run-bench.ps1)
- 配置文件：[`basalt_config_16g.json`](basalt_config_16g.json)（用 `bin/basalt serve --config basalt_config_16g.json` 启动）
- 实测记录表：[`OPT_16G/BENCHMARKS.md`](OPT_16G/BENCHMARKS.md)
