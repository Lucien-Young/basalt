# Mistral 5 Nano 16GB 显存优化分支导航

当前查看的是优化实验分支 **`opt/1-main-avx512-arena`**。

- 本分支完整调优说明（组成 PR、冲突处理记录、编译方法、启动参数）：[`OPT_16G/README.md`](OPT_16G/README.md)
- 一键启动脚本：[`OPT_16G/start-5070ti.sh`](OPT_16G/start-5070ti.sh)（Linux）、[`OPT_16G/start-5070ti.ps1`](OPT_16G/start-5070ti.ps1)（Windows）
- 标准测速脚本：[`OPT_16G/run-bench.sh`](OPT_16G/run-bench.sh)、[`OPT_16G/run-bench.ps1`](OPT_16G/run-bench.ps1)
- 配置文件：[`basalt_config_16g.json`](basalt_config_16g.json)（用 `bin/basalt serve --config basalt_config_16g.json` 启动）
- 完整 PR 调研报告与避坑清单：[`OPT_16G/PR-RESEARCH.md`](OPT_16G/PR-RESEARCH.md)
- 实测参考值与记录表：[`OPT_16G/BENCHMARKS.md`](OPT_16G/BENCHMARKS.md)
