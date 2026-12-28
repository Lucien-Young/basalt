# 实测记录表 — `opt/10-main-dualbus-16g`

> 基底：上游最新 `main`（`16c67cbae`，2026-12-28）+ PR `#4487`（DualBus）+ `#5084`（16K 4-way VRAM KV cache）+ `#5086`（host-KV prompt staging）+ `#5158`（末轮 checkpoint 保留）+ `#5165`（ExpertPool 去竞争）

| 日期 | 分支 / 配置 | `conv` t/s | `struct` t/s | `prose` t/s | `pp16k` t/s | `pp64k` t/s | 备注 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| 参考 | 社区 `d1b3cd07`（5070 Ti + 9700X, v0.11.0, Linux） | 153.7 | 602.3 | 172.7 | 8,759 | 10,376 | 59k ctx, int8 |
| 待填 | 上游纯净 `main`（`16c67cbae`） | | | | | | ABBA 对照 |
| 待填 | `opt/9-dualbus-local`（12-25 基底） | | | | | | 旧版对照 |
| 待填 | `opt/10-main-dualbus-16g`（默认 VRAM KV） | | | | | | 400K ctx |
| 待填 | `opt/10-main-dualbus-16g`（`--kv-resident host`） | | | | | | 400K + #5084/#5086 |
