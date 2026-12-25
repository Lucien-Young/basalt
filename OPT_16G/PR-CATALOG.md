# Basalt Mistral 5 Nano 优化 PR 分级总目录（调研全记录）

> 调研时间：2026-12-25 ｜ 上游仓库：`jesdga95/basalt`
> 本目录整理这次调研里**所有重点阅读/评估过的 PR 和相关 Issue**，按用途分为六大类，方便你判断“下一个该试谁、谁不要碰”。
> 链接格式统一指向上游官方仓库的 PR/Issue 页面（点开即可看原始描述、作者实测表格、维护者与审查者评论）。

## 阅读前必知的 3 个概念

1. **已合并（Merged）**：官方作者 `jesdga95` 已经合进了 `main`。如果是 12-23 凌晨 v0.11.0 发布之后才合的，**官方 v0.11.0 里还没有**，但你切到最新 `main` 或本仓库任何 `opt/` 分支就自动有了。
2. **开放未合并（Open）**：社区成员提交、官方还没合并进 `main` 的改进提案。想用得手动 `git merge` 或 cherry-pick 到自己的分支。
3. **证据等级怎么看**：
   - **审查者 `giveen` 独立复核过**（重跑质量套件 417 会话、核对 `engine.log` 布局与泄漏、跑单元测试）：可信度最高；
   - **只有作者自己的 ABBA 数字**：方向有参考价值，但不同硬件上幅度可能差很多（本仓库不少 PR 作者只有 12GB 或 32GB 卡，没有真 16GB 卡）；
   - **没有实测的 PR**（作者机器没 GPU 只编译了 CPU 代码）：风险最高，我们只标注为“思路可参考”，不放进主力。

---

## 第一类：最值得实验的核心 PR（7 个，全部已合入 `opt/7-all-in-one`）

这 7 个就是 `opt/1`~`opt/6` 和全合并分支 `opt/7-all-in-one` 用到的全部核心优化。

| PR | 名称 / 作用 | 上游状态 | 关键实测与收益（测试条件见后） | 在本仓库哪些分支 | 一句话建议 |
| --- | --- | --- | --- | --- | --- |
| **[#4203](https://github.com/jesdga95/basalt/pull/4203)** | Mistral 5 单卡 decode 与 prefill 综合提速：加权弹性 `ext_` 专家副本放进空闲 prompt 工作区、prompt 期间尾部部分借出不丢热副本、单卡 Tensor Core WY 扫描、向量化 stream/conv、`relu2` 合并写回 | OPEN（未合官方） | **审查者独立复核**：副本命中率 86.8%→94.0%，5090 上 decode +21.2%、prompt +32.1%；24GB 卡 conv +31.5%、struct +50%。最新版已 rebase 到 12-24 main | `opt/2`~`opt/7` | 主力核心。只在自动放置（不传固定 `--expert-cache` 数字）下生效 |
| **[#3896](https://github.com/jesdga95/basalt/pull/3896)** | AVX-512 MXFP4 CPU 内核去 STLF 停顿、去寄存器溢出、单趟 `sparse_down` | OPEN（未合官方） | 7800X3D 实测 CPU 池带宽 ~44→70 GB/s（+60%），conv +20.7%、prose +25.5%、struct +43.1%。greedy 64/64 一致 | `opt/1`~`opt/7` | 最适合你的 9700X（Zen 5 原生 512 位 AVX-512 VNNI） |
| **[#4329](https://github.com/jesdga95/basalt/pull/4329)** | dense 权重打进一个 256B 对齐 arena | OPEN（未合官方） | 回收 **289.8 MiB VRAM**（消除 ~600 次分配的 2 MiB 对齐浪费），加载 9s→6s，输出完全一致 | `opt/1`~`opt/7` | 零风险白捡显存，16GB 卡上每 MiB 都值钱 |
| **[#4487](https://github.com/jesdga95/basalt/pull/4487)** | 层内未命中专家 **DDR5 + PCIe 双总线分担**：GPU 直接从固定内存读一部分专家来算，CPU 同时算剩下的，自适应份额 | OPEN（未合官方） | **专测 16GB 布局（85/512 在卡）**：conv **+21%**、struct **+37%**、prose **+13%**；极低命中布局 conv +28%。有 417 会话质量验证 | `opt/3`、`opt/7` | 冲刺对话 tok/s 的头号候选；需要 RAM 层 pin 住、PCIe 链路宽 |
| **[#3780](https://github.com/jesdga95/basalt/pull/3780)** | 新增 `--kv-resident host`：稀疏注意力 K/V 行放内存，卡上只留 indexer，按需流式取 top-2,048 个 key | OPEN（未合官方） | 1M 上下文卡上 KV 从 5.45→1.33 GiB（省 4.2 GiB），每层 VRAM 专家 133→185。16GB 卡实测跑通 1M token 检索全对 | `opt/4`、`opt/7` | 长上下文省显存大招；代价是流式读 KV 可能让 decode 略慢 |
| **[#4028](https://github.com/jesdga95/basalt/pull/4028)** | 短/中提示词（321~16,384 行）routed 读取：只拷最热专家上卡，其余交 CPU 池并行算 | OPEN（`main` 可干净合并） | **同硬件 5070 Ti 16GB、524K 上下文**：512 行 prefill **77→629 t/s（8倍）**、1K 行 151→987、16K 行 2,102→3,454 | `opt/5`、`opt/7` | 多轮短追问 / Agent 工具调用的 TTFT 神器 |
| **[#3676](https://github.com/jesdga95/basalt/pull/3676)** | 连续指数衰减专家热度 `heat_` + 相对/绝对迟滞 + 修 `uses_` 在迟滞拒绝时被清零的“奇数次 miss 死区” | OPEN（未合官方） | 作者在 12GB 卡测 auto conv +3.6%、prose +1.9%，pp16k 略降 0.9%。审查者要求把 `uses_` 修复和 heat 策略拆开测（未见后续） | `opt/6`、`opt/7` | 修 bug 的部分可靠，heat 策略请用 `opt/6` vs `opt/2` 实测决定去留 |

---

## 第二类：可能有用的 PR（场景特化 / 第二梯队，看场景选，未默认塞进全合并）

这些 PR 在**特定条件**下很有价值，但有些和第一梯队冲突、有些在你的硬件上用不到、有些只适合诊断或特定痛点。我们没把它们默认放进 `opt/7` 是为了避免功能重叠或互相打架，但你可以按需叠加或单独试。

### 2.1 解决“内存 pin 不住 / 冷启动慢 / 画像保存”

1. **[#3496](https://github.com/jesdga95/basalt/pull/3496) — pageable RAM 专家层通过 64 MiB pinned 中转环做后台晋升**
   - **场景**：Windows 原生下 DXGI 固定内存预算不够，导致部分 RAM 专家层没被 CUDA pin 住（日志报 `layers not pinned`）。默认代码直接跳过这些层的晋升，那几层缓存永远冻死在启动时的冷专家上。
   - **实测**：64GB Windows 机器上 pageable 层 CPU 耗时降低 **59.8%**，整体 VRAM 命中率 +7.8 个百分点，`struct` +11.1%。
   - **为什么没进 `opt/7`**：和 #4203 在 `expert_tier_lookup.cpp`/`expert_tier_ram.cpp` 冲突，且**治本方法是先把所有层 pin 住**（用我们脚本里的 `--checkpoint-pool-mib 1024`、关 vision 或换 Linux）。只有当你做了这些还有层 pin 不住时，它才值得手动移植。

2. **[#3877](https://github.com/jesdga95/basalt/pull/3877)** 与 **[#3983](https://github.com/jesdga95/basalt/pull/3983)** — 把学习到的热专家画像保存到磁盘（`--expert-profile-save`）
   - **场景**：你每次重启 `basalt serve` 后，前几百 token 明显比聊热了之后慢（显存里初始放的是默认画像的专家，不是你的常用领域专家）。这两个 PR 允许定期或退出时把学到的专家分布存成 `.prof` 文件，下次启动直接按这个画像摆放。
   - **区别**：#3877 更完整（定期在请求间保存 + 退出保存 + 复用上游 profile 排名逻辑，测试扎实、实测无开销）；#3983 更简单（只在正常退出 `model.cpp` 里保存一次）。
   - **注意**：都标了 `rebase-needed`，主要冲突在自动生成的 `flag_table.inc`（合并后运行 `python tools/flags/gen.py` 重新生成即可）。**另外 #3877 内部也定义了 `heat_` 向量做统计，和 #3676 的 `heat_` 同名但语义不同，不要和 #3676 同时硬合。**

### 2.2 提示词读取路径的其它改进（与 #4028/#4203 有重叠）

3. **[#4089](https://github.com/jesdga95/basalt/pull/4089) — 小显存卡/多槽时长 prompt 在卡上放 2 个 chunk 时退而求其次，以及多槽空闲时合并 pass**
   - **场景**：16GB 卡放不下 3 个完整 chunk 的 residual 流、只能放 2 个时，旧代码直接退成每次 1 个 chunk 一个 pass（多付一次全量专家拷贝）；多槽服务器 (`--max-running 2`) 永远一次只送 1 个 chunk。
   - **实测**（RTX 5070 Ti 16GB，2 槽）：29,681 行 2,067→3,988 t/s；单槽 44,506 行 2,062→3,005 t/s（+46%）。两个槽都放满时短请求会多等约 0.7 秒。
   - **为什么没进 `opt/7`**：它重写 `PromptPath::begin()` 的早退逻辑，和 #4028 冲突（作者自己也说“#4028 和这个改了同一处早退，谁后合谁负责解”）。**如果你是 `--max-running 1` 单槽，大部分收益 #4028 已经覆盖**；如果你是多槽跑长文档，可以拿它和 `opt/5` 对比。

4. **[#4330](https://github.com/jesdga95/basalt/pull/4330) — ≤1,024 行中等提示词用“单 bank 按需暂存”路径（只拷路由到的专家）**
   - **实测**（256K 上下文 5090）：pp256 +68%、pp512 +76%、pp1024 +44.6%，greedy 完全一致。
   - **为什么没进 `opt/7`**：功能与 #4028 高度重叠，#4028 覆盖宽度到 16,384 行且有 5070 Ti 同卡实测。只有当你觉得 #4028 在你的机器上触发率太低时，才值得换它试试（与 #4203 在 `prompt.cpp` 有小冲突）。

5. **[#3570](https://github.com/jesdga95/basalt/pull/3570) — chunk 临界宽度放不下 extra 流时，先试窄一档 chunk 再放弃共享 pass**
   - **场景**（Issue #3483 / #3509）：显存刚好卡在临界线上，差 1 MiB 放不下第二个 chunk 的流，导致每次只跑 1 个 chunk 一个 pass，prefill 直接慢一半甚至更多。
   - **现状**：开放 `rebase-needed`，作者曾关闭又重开过。不想打代码时有个**免编译缓解办法**：把 `--vram-reserve-mib` 从 `512` 降到 **`384`** 实测（有用户在 16GB 5080 上用这招让后续长读一直保持宽 chunk 计划）。

6. **[#3624](https://github.com/jesdga95/basalt/pull/3624) — `--tiled-prefill`（显存极度不够时把专家分小组流式处理）**
   - **场景**：**8GB 显存卡**（如 RTX 5060 8GB）连最小两层专家 staging 都放不下、被迫退回 decode 窗口读 prompt 的情况，能提速 **7 倍**（TTFT 88s→12s）。
   - **为什么对你优先级低**：你 16GB 卡有我们脚本和 #4329/#4203 腾出的空间，基本落不到“两层都放不下”的绝境。而且它是 `opt-in`（默认关），有轻微精度舍入差异（417 会话 top-1 下降略超 1 倍标准误所以默认关），还带 `rebase-needed`。

### 2.3 草稿（Drafter / Speculative Decoding）方向的其它 PR

7. **[#3405](https://github.com/jesdga95/basalt/pull/3405) — 让 MTP 第 2、3 步也通过 doorbell 算 RAM 专家（不丢草稿层的专家）+ 允许 CLI 调 `--suffix-draft`**
   - **机制价值**：在显存只够放少量专家时，MTP 第 2、3 步默认丢掉 ~85–90% 的 RAM 专家，导致草稿质量差（接受率低）。#3405 让它算全，并跟踪 MTP 层的路由选择用于学习晋升。
   - **实测矛盾点**：draft len 确实大涨（prose 从 0.63 涨到 1.06），但**每次窗口耗时也变长**（多算了专家），所以作者实测 `conv` 60.0→59.8 t/s（**持平略降**），`struct` +7.7%，`prose` +5.5%。
   - **什么时候值得实验**：等你用了 **#3896（CPU 专家快了 50%）或 #4487（部分专家 GPU 直读）** 把“算 RAM 专家”变便宜之后，#3405 算全草稿专家的代价就小了，值得做一次小范围 A/B（它本身和 `experts.cpp` 冲突需手动解，标签 `rebase-needed`）。
   - 小知识：Mistral 5 的内部查找草稿（prompt lookup）默认本来就是开的（`engine_info` 里 `lookup: 3`），只是 `--suffix-draft` 命令行参数没对 mistral5 开放覆盖数值（[#4499](https://github.com/jesdga95/basalt/pull/4499) 是官方准备修正文档说明哪些模型支持 `--suffix-draft` 的纯文档 PR）。

8. **[#3852](https://github.com/jesdga95/basalt/pull/3852) — 采样随机草稿（`drawn_drafts`）** —— **已从候选降级到不推荐**（理由见第四类），列在这里提醒你不要被“接受数 +21%”的标题误导。

9. **[#3678](https://github.com/jesdga95/basalt/pull/3678) — 自适应推测验证宽度 + 重用临时卸载专家（大合集旧 PR）**
   - **与历史渊源**：作者 slow4cyl 把其中“持续 decode 借显存补专家”的部分拆出去单独提成了 **#4112（已合进最新 main）**；“用空闲 KV 空间放专家副本 + 更长 greedy 验证”的一部分也在 0.11.0 之前合进了主干（commit `2bbb8ef2`）。
   - **现状**：原 PR 本体还挂着 OPEN `rebase-needed`，111 个文件混杂改动且与 main 严重冲突。**不要再去合这个原始大 PR**，用 main 已合入的干净子集即可。

### 2.4 调优/诊断辅助类 PR

10. **[#3878](https://github.com/jesdga95/basalt/pull/3878) — 汇报未命中专家（off-card）占比以及冷窗口/图捕获窗口耗时**
    - **作用**：不直接提速，而是给你**诊断瓶颈用的观测数据**（看清 CPU 份额和图捕获开销到底占多少）。`rebase-needed`，如果你以后想用 nsys/日志精细拆解 decode 每毫秒花在哪，可以单独看它的小补丁。

11. **[#4331](https://github.com/jesdga95/basalt/pull/4331) — 为 Mistral 5 稀疏注意力增加 `--kv nvfp4`**
    - **为什么只列第三选择**：Mistral 5 Nano 是单 KV head（1 KV head × 256 维），FP8 每行才 528 字节，本来就很瘦。`nvfp4` 省的显存比起 **#3780 直接把 K/V 行放内存（每位置省 4,224 B）** 少得多，且涉及索引/注意力舍入变化，和 `main` 有 `flag_table.inc` 冲突。

---

## 第三类：已经内置在官方代码里，**不用再去打 PR**（很多人重复劳动的地方）

### 3.1 已在最新 `main` 里（你的 `main` 和全部 `opt/` 分支都自带），但**官方 v0.11.0 里没有**

| PR / Commit | 作用 | 为什么对你重要 |
| --- | --- | --- |
| **[#4112](https://github.com/jesdga95/basalt/pull/4112)** | `DecodeCopies`：持续 draft 时借空闲显存临时补全 MTP drafter 的 RAM 专家和早期 4 层专家（作者测 conv ~294→361 t/s） | **你问的“神秘第三 PR / 190 t/s 高峰”头号候选**！已在 `main`、最新 #4203 和所有 `opt/` 分支里（需自动放置、单槽、MTP、0 SSD 专家） |
| **[#4180](https://github.com/jesdga95/basalt/pull/4180)** | 修复 `sampled top-k` 少一道 barrier 导致长 prompt 随机 Xid 31 页错误（审查者在 5070 Ti 16GB 实测 10/10 复现，修复后 0/10） | **强烈建议你别再在纯 0.11.0 上跑 400k 长 prompt 的原因之一**（0.11.0 带此 bug） |
| **[#4407](https://github.com/jesdga95/basalt/pull/4407)** | VRAM-home 稀疏 `W_down` 列主序重排（GPU 批量 permute）+ 无文件专家时跳过无用的 RAM swap spare 槽 | 最新 #4203 作者专门 rebase 采用上游这套并删掉了自己的重复实现 |
| **#4403 / #4404** | 让 `--resident-budget-gib` 正确传给共享规划器和 GPU 内存计划（修复 #3652 设预算反而缓存少 5 倍专家的问题） | 修正内存规划；你 96GB 内存依然不建议设该参数 |
| **#3646 / #4335 / #4400 / `b741b9dba`** | Windows 单卡 host VMM pin 预留从 5% 降到 `2% + 512 MiB`、按映射卡范围算预算、把自身槽位算作空闲 | 减少 Windows 下 RAM 专家层 pin 不住（pageable）的概率 |
| **[#4314](https://github.com/jesdga95/basalt/pull/4314)** | 查找草稿支持从多个 prompt 列中识别重复行（多字段同时变化的表格也能长草稿） | 配合 greedy 查找窗口提升表格/结构化输出速度 |
| **[#4193](https://github.com/jesdga95/basalt/pull/4193)**（修复被撤回的 #4095） | 长行（prompt chunk）top-k 按统一 cutoff 过滤 chunk，且支持负分数，修复了旧版的减速问题 | **注意：#4095 初版和它的 revert 都在 v0.11.0 里，所以 0.11.0 实际没有这个加速！** 修复版在最新 main / 最新 #4203，对深上下文 prefill 有利 |
| **[#4472](https://github.com/jesdga95/basalt/pull/4472)** | 稀疏注意力选 key 时 4 个 prompt 面板一组处理 | 已在最新 main，加速 prompt 稀疏 key 选择 |
| **[#4376](https://github.com/jesdga95/basalt/pull/4376)** | 新增可选 `--late-edit-checkpoint`（默认关） | 长文档靠近末尾处做小编辑时，多留一个 checkpoint 不用整篇重读（需 `--prompt-cache>=4` 等条件，见脚本注释） |
| **[#4408](https://github.com/jesdga95/basalt/pull/4408)** | 把 `--mmap-experts` 参数对 `mistral5` 开放 | 功能已内置，但**你 96GB 内存别用这个开关**（它会关掉常驻内存模式改文件映射） |
| **#4514 / `397483e5`** | 当 fused greedy pick 不能跑时 `draft_rows` 回退到普通 pick 而不是失败 | 容错修复，已在最新 main |

### 3.2 官方 **v0.11.0 已经自带**（你的 0.11.0 魔改版本来就有，不用重复合）

| PR | 作用 | 备注/实测 |
| --- | --- | --- |
| **[#3827](https://github.com/jesdga95/basalt/pull/3827)** | **0.11.0 单卡大提速主体**：AVX-512 稀疏 `W_down`、Tensor Core 稀疏注意力（SM120 SDSA）、TMA MXFP8 dense prefill、decode 融合 | 官方 16GB 卡 conv 117.5→153.9 t/s、struct 392.8→637.8 t/s 就是它带来的。你的分支基底（最新 main）自然也包含它 |
| **#3949 / #4104** | AVX2 稀疏 `W_down` 支持、MXFP4 CPU 权重预取 | 已进 0.11.0 |
| **#4035** | prompt pass 按实际已分配的缓冲计算还能塞进多少 chunk（让多个 chunk 共享一次专家拷贝） | 已进 0.11.0（就是上面 #4089 作者一直说“配合 #4035”的那个 #4035，不用重复打） |
| **#4047** | 短尾段读 borrow 一个完整块，不再因差一点空间退回 decode 小窗 | 作者 3,941 行新提示词 TTFT 从 15.2s → 1.8s，已进 0.11.0 |
| **#4017** | MTP 第 0 步（首步草稿）允许使用 RAM 专家（之前第 0 步也漏掉 RAM 专家） | 作者 16GB 5070 Ti 上对话 138.1→144.8 t/s，已进 0.11.0 |
| **#4029** | 重复长文档后面的短追问复用文档前缀 checkpoint | 作者 TTFT 从 515ms → 31ms，已进 0.11.0 |
| **#4079** | 单卡两段式 verify head（先 2-bit 粗筛再精算候选行，省输出头打分带宽） | **经 git 核验已进 v0.11.0**（240 MiB 2-bit 副本，和注意力/sampling 条件触发） |
| **#3376 / #3370 / #3386 / #3324 / #3501 / #3308 / #3748 / #3411 / #3584 / #3842 / #4080 / #4093 / #3910 / #3613** | prompt 共享 attention launch、短尾搭车、等待时短读走 batch 窗、原地更新循环状态、prompt 借还槽位、KV 增长借用 prompt reserve、图缓存按上下文尺寸重建、WSL2 批量拷贝地址修复、idle 门铃退避等 | 0.11.0 更新日志列出的内置改进，全都在你基底里了 |

---

## 第四类：不推荐 / 已证伪 / 对你的硬件无意义（避坑清单）

| PR 或参数 | 状态 | 为什么不建议你用 |
| --- | --- | --- |
| **[#3852](https://github.com/jesdga95/basalt/pull/3852)**（采样随机草稿 `drawn_drafts`） | OPEN | 作者实测 T=0.6 速度基本持平（接受数多但窗口数也多）；审查者 `giveen` 实测 T=0.8 k=20 的 conv 从 68.16 → 65.28 t/s **反而变慢**，总耗时 115.08s vs 115.11s 无差别，明确按住不合。不要被“接受 +21%”标题迷惑 |
| **#3982** / **#4290**（用空闲 prompt reserve 填可收缩 `ext_` 副本） | OPEN | **#4203 的核心功能就是这个**（把弹性副本放进 prompt 工作区并在 prompt 时部分借出），叠上去只会冲突。只有不用 #4203 时才考虑它们 |
| **[#4568](https://github.com/jesdga95/basalt/pull/4568)**（按观测复用自适应调整 RAM 层淘汰） | OPEN | 它调整的是 **RAM 层里该留哪些专家**。你 96GB 内存把全部专家都放进了 RAM 层，RAM 层根本不淘汰专家，完全触发不到 |
| **[#4049](https://github.com/jesdga95/basalt/pull/4049)**（canonical sharing 下的自适应 swap） | OPEN | 面向多副本 `pool` 模式共享专家表的场景，你单卡 `gpu 0` 用不上 |
| **[#4333](https://github.com/jesdga95/basalt/pull/4333)**（≤1,024 行短读直接在 decode 窗口里读） | OPEN | 在 16GB 卡上把本该批量并行的读拆成 16 行小窗串行跑。作者自己的对比评论也表明窗口每行成本远高于 routed 拷贝，直接不如 #4028 |
| **[#3702](https://github.com/jesdga95/basalt/pull/3702)**（非混合 CPU 的 SMT 自动调 worker 数） | OPEN `rebase-needed` | 结论有用（11 workers 比 7 快 ~4–6%），但代码多处冲突。**直接用现成参数 `--pool-workers 9 / 10 / 11` 手动测**就行，不用改代码 |
| **#3191 / #3303**（从 pinned RAM 流式读稀疏 KV 的早期 PR） | OPEN（#3303 标 `rebase-needed`） | **被更新、测试更完整的 #3780 取代了**（#3303 有 10 条迭代讨论仍在改基础问题）。要用 KV 驻留内存直接选 #3780 |
| **#4055 / #3213 / #3213 相关 `--kv-pool full` 做法** | OPEN / 参数 | 多槽固定 KV 下限的思路。你要单流最高 tok/s，固定 KV floor 或 `--kv-pool full` 会把显存提前从专家副本手里抢走（文档明确说“A floor held from start is VRAM the expert tier does not get”） |
| **#3502**（`ExpertTier` `ext_` arena 的 VMM 分段部分借出） | OPEN（24 文件大改） | 方向与 #4203 的 `ext_` 尾部借出保留机制重叠，且 `mistral5` 与 #4203 在 6 个核心文件冲突。本 fork 已采用 #4203 方案，不必再叠 |
| **#3725**（fence RAM-tier refills） | Draft 草稿 PR，且代码极旧 | 作者自己标了 `draft: true` 未完成，不要碰 |
| **`--mmap-experts`**（命令行开关） | 已内置 | 退出常驻 RAM 模式改文件映射，96GB 内存下负优化（详见第二类/第五类说明） |

---

## 第五类：看过但和你的“单卡 16GB 纯文本速度”无关的 PR（按类别归纳）

调研过程中还扫到了约 150~200 个开放 PR，大部分属于以下几类，对你的单卡 5070 Ti 场景不适用，列出代表编号方便你以后自查：

1. **双卡 / 多卡专属（`--gpu-mode tensor` / `tp2` / `peer` / `split`）**：
   - 你只有一张 5070 Ti，下面这些都用不上：
     - 双卡 Tensor 并行相关：**#3828**（已在 0.11.0 的 tensor 模式本体）、#4082 / #4083 / #4084（tp2 多槽/冷专家分流到其它卡）、#4165 / #4166（tp2 专家 refill/自标记字交换）、#4201 / #4202 / #4241 / #4246（tp2 晋升/驻留调整）、#4507 / #4506 / #4505 / #4504 / #4503（tensor 模式支持 Mistral 5 Flash 422B 或更多槽，属于后续大模型 Flash 方向）。
     - 多卡 peer/split 支持：#4159（mistral5 支持最多 6 卡 split）、#3245（peer-resident 专家在 prompt 也在副卡算）、#4369（把 vision/drafter 放第二张卡）。
   - 补充一句（如果你以后加第二张 16GB 卡）：0.11.0 自带的 `--gpu 0,1 --gpu-mode tensor` 官方在 2×16GB 卡上测到对话 339 t/s（P2P 链路下），远高于任何单卡软件优化——那属于硬件加卡路线了。
2. **多槽 / 并发批处理（`--max-running > 1`）或 pool 模式专属**：
   - 例如 #4416 / Issue #4377（pool 多副本共享 RAM 专家层）、#4456 / #4457（多卡/多槽批处理）、#4574 / #4436（多槽 checkpoint 保留策略）、#3780 以外的 multi-slot KV 弹性工作（#4055）。你追单流最高 tok/s 用 `--max-running 1`，这些基本无感。
3. **Mistral 5 Flash（422B）或其它全新模型**：
   - #4278 / #4503 / #3503（给 Basalt 加 Mistral 5 Flash 422B，422B 专家体积大得多，16GB 显存玩法完全不同）；
   - 其余大量 `qwen4exp`、`museglimmer`、`deepseek41`、`gemma4`、`glm5next` 专用 PR（如 LoRA、grammar 解析器修复、特定量化格式 STQ/EXL3 等）与 Mistral 5 Nano MXFP4 无关。
4. **工具链 / 转换器 / Web UI / 安全 / 工具调用解析（不影响 tok/s）**：
   - 例如 #4231（LoRA 支持）、#4411（HTTPS 证书）、#4513（空闲时热加载配置）、#4541（工具调用 token 不进 JSON 字符串）、#4571（普通 UTF-8 文本与工具调用 token 区分）、#4570（磁盘会话记录 KV 格式）。这些提升易用性或正确性，不会提高生成 tokens/s。

---

## 第六类：看过且对你很有用的 Issue（不是 PR，但直接影响调优与避坑）

| Issue | 主题 | 对你的直接价值 |
| --- | --- | --- |
| **[#4354](https://github.com/jesdga95/basalt/issues/4354)** | Mistral 5 16GB 单卡 conv/prose decode 还有 1.5x~1.8x 余量的分析路线图（作者 `tjm8874` 对照了自己的 LeanSonic 实验） | **#4487 就是它列的第 1 点（DDR5+PCIe 双总线）**，作者原话也说与 #4203 互补。它列的第 2 点（**预留逻辑 CPU 余量给门铃自旋线程和 CUDA 驱动**，防止自旋 worker 被 OS 抢占导致每层卡 4–10ms）和第 3 点（MTP history KV 只切尾部 512 行少算 Q、按 logit margin 门控第 2/3 步草稿）给了我们**手动 A/B `--pool-workers` 不要拉满 16 线程**的理论依据 |
| **[#4401](https://github.com/jesdga95/basalt/issues/4401)** | Mistral 5 深上下文（约 256K 以上）配置下 prefill 出现 >10 倍悬崖（报 `no room for prompt buffers and staging` 退回 decode 窗口） | 你跑 400k 上下文务必实测一次长文档冷读（可用脚本 `run-bench deep` 测 256K prefill），看日志有没有 `reading in decode windows` 警告。若出现，说明 staging 被挤爆，试调小 `--expert-cache`（不推荐，会关自动）不如试 `opt/4` 腾 KV 显存或 `opt/5` |
| **[#3483](https://github.com/jesdga95/basalt/issues/3483)** 与 **[#3509](https://github.com/jesdga95/basalt/issues/3509)** | 最宽 chunk 刚好放下导致每个 chunk 单独一个 pass（最多慢 3 倍）/ 生成超过 ~4.1K token 后 prompt 变慢 ~19% 直到重启 | 根因都是 pass 规划临界宽度差一点点余量。免编译应急法：把 `--vram-reserve-mib` 从 512 微调到 `384` 试试；代码层面 #4089 / #3570 试图解 |
| **[#3316](https://github.com/jesdga95/basalt/issues/3316)** 与 **[#3231](https://github.com/jesdga95/basalt/issues/3231)** | 大多数专家在 RAM 时短 prompt 读很慢（每轮 150~200 token 走小窗、超 320 行全量拷专家固定 1.4s）/ 16GB 卡 prompt 只有 174 t/s 的原因 | **#4028 就是冲着这类 Issue 来的**。另外 #3231 揭示了“文件层（SSD）有专家 + prompt staging 不够回落 decode 窗”会让 prefill 暴跌到几十 t/s——再次提醒你的 96GB 内存务必保持 `file 0` |
| **[#3480](https://github.com/jesdga95/basalt/issues/3480)** | WSL2 下第一次请求 `stream_step` illegal memory access（分页内存误判 pinned 导致批量拷贝读错地址） | 修复 **#3578 和 #4080 已在 v0.11.0**（有用户在 WSL2 524k 上下文实测确认修复）。如果你用 WSL2 跑 0.11.0 还崩在第一个长 prompt，按评论建议单开 Issue 区分是原生 Linux 还是单卡新问题 |
| **[#4300](https://github.com/jesdga95/basalt/issues/4300)** | `adaptive_bus_count` 在“只 miss 1 个专家”时过早把这一个专家也走 PCIe 拉过来（不如 CPU 直接算快） | 涉及核心 `adaptive_bus_count` 的通用逻辑（作者提议 `m == 1` 时阈值从 0.55 提到 0.80，deepseek41 上快 2.6%）。与 #4487 的“层内总份额自适应”是不同粒度，属于可单独做的小实验 |
| **[#4378](https://github.com/jesdga95/basalt/issues/4378)**（已关闭修复） | Windows 上 #4271 之后 RAM 专家层只 pin 了一部分导致 prompt 慢 35~40% | #4271 是 0.11.0 之后才进 main 的提交，后续已修复并配合 #3646 等优化。提醒我们：**不要把任意日期的 main 盲目拉下来用**，用本仓库锁定的 `d7f166a2` 或验证过的 PR 基线更稳 |
| **[#3652](https://github.com/jesdga95/basalt/issues/3652)** 与 **[#3917](https://github.com/jesdga95/basalt/issues/3917)** | `--resident-budget-gib` 让显存缓存少 5 倍 / Windows 内存预测与 RAM guard 误停 | #3652 已由 #4403/#4404 修复规划逻辑；#3917 解释了 Windows 下“commit charge（含页面文件）”和“物理可用 RAM”的区别，以及 `--ram-reserve-mib` 默认 2,048 MiB guard 在页缓存增长时停请求的原因（新 main 已把两者分开判断，我们的脚本把 `--ram-reserve-mib` 设为 8192 MiB 余量充足） |
| **[#4540](https://github.com/jesdga95/basalt/issues/4540)** | 在 `--max-running > 1` 时，背靠背两个 ~380K 冷 prompt，第 2 个会先在显存里给新 slot 分配 KV（+4.3 GiB），**把专家缓存从 4,119 槽挤到 1,532 槽**，等读完了才驱逐旧 slot | **对你 400K 场景极强的一条证据**：只要多槽并发大上下文，显存专家缓存就会被临时分配的 KV 池重创。这就是为什么我们脚本里坚定给你设 `--max-running 1`！ |

---

## 总结：怎么选最省事

- **不想折腾研究每个 PR，只想快点试到提速**：按 `opt/2` → `opt/3` →（看场景加 `opt/5` 或 `opt/4`）的顺序测，最后用 **`opt/7-all-in-one`（全叠加版）** 和它们对比一次，看“全加”在你的机器上到底更强还是更弱。
- **想在全叠加里自己加减功能**：
  - `--kv-resident host`（#3780）不需要重编译，直接用 `opt/7` 脚本里的 `KV_RESIDENT=0` 就能关；
  - 其它 PR（如 #4487、#4028、#3676）是代码级合入的，想单独去掉某一项，用分支树回退对应分支（比如想要“除了 #3676 全加”的版本，就是把 `opt/3`、`opt/4`、`opt/5` 合到一起而不合 `opt/6`）。需要哪几个的任意子集组合，告诉我 PR 编号，我可以直接帮你建好分支推到你的 GitHub。