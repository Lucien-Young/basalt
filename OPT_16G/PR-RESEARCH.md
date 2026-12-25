# Mistral 5 Nano 在 RTX 5070 Ti 16GB 上的 PR 与调优调研报告

> 调研日期：2026-12-25。上游仓库 `jesdga95/basalt`：
> - 官方 `v0.11.0` tag commit：`14a54d72362ff3c92d15acc19fd3054cf20bc3b6`（发布于 2026-12-23 03:42 UTC）
> - 调研时最新 `main`：`d7f166a2bbbbb36b6ff986a314fc6ddaad6be1f2`（2026-12-25 00:37 UTC）
> - 本 fork 的 `main` 分支保持与上游 `main` 完全一致（纯净基线，未加任何改动）。
> 本报告只涉及公开开源推理引擎 Basalt 与 Mistral 5 Nano 大模型推理性能优化。

---

> 想按“最值得实验 / 可能有用的场景特化 / 已内置 / 不推荐”分类快速查所有看过的 PR，直接看 **[PR-CATALOG.md](./PR-CATALOG.md)**。

---

## 1. 先解开你遇到的三个现象

### 1.1 为什么“刚开始能到 190 t/s”，后面日常对话 160 t/s、较长任务 190 t/s？

先看和你**完全同硬件（RTX 5070 Ti 16GB + Ryzen 7 9700X）**的官方社区基准记录
（`docs/community/runs/mistral-5-nano/d1b3cd07.json`，Linux，官方 v0.11.0，`--max-context 59375 --kv int8`）：

| 指标 | 官方 v0.11.0 实测（5070 Ti + 9700X） | 同机 0.10.0（`0d702089`） |
| --- | ---: | ---: |
| `conv` 对话 decode (tok/s) | **153.7** | 102.6 |
| `prose` 散文 decode (tok/s) | **172.7** | 112.3 |
| `struct` 结构化 decode (tok/s) | **602.3** | 210.9 |
| `draft_len`（conv / struct / prose） | 1.2 / **16.5** / 1.2 | 1.0 / 2.5 / 1.0 |
| `accept%`（conv / struct / prose） | 60.9% / 97.9% / 56.0% | 61.3% / 85.3% / 53.8% |
| `pp16384` / `pp65536` prefill (tok/s) | 8,759 / 10,376 | 7,638 / 7,579 |
| 备注 | PCIe 4.0 x16（H2D 28.9 GB/s），RAM 带宽 54.7 GB/s，功率 300 W | 功率 300 W |

**关键认知：**
1. `basalt-bench` 里 `conv` 和 `prose` 默认 **temperature = 0.6（采样）**，`struct` 默认 **temperature = 0（greedy）**。
2. Basalt 在 **greedy（temperature = 0）** 下，单卡单槽且 3 个 MTP 草稿（`--spec 4`）时，除了 MTP 草稿外还能做**长后缀/循环序列查找草稿**（单次最多提出 31 个 token 放进 32 行验证窗口验证）。所以 `struct`（JSON/表格/重复结构）会出现 `draft_len` 16.5、500~800 t/s 的“爆表”速度。
3. 日常对话只要 `temperature > 0`（哪怕 0.6），**长后缀查找窗口不启用**，只走 MTP 块自身的 3 个草稿（verify 窗口 `--spec 4`），`draft_len` 约 1.0~1.5，每步还要算 CPU/PCIe 上的未命中专家——所以真实对话稳定在 150~190 t/s 是完全正常且已经很好的水平。
4. 你在 **400k 上下文**（比测试基准的 59k 大近 7 倍）下做到日常 160 t/s、长任务 190 t/s，本身已经超过了官方 0.11.0 在同硬件 59k 上下文下的 `conv` 153.7 / `prose` 172.7。

**想进一步提升真实对话（非 greedy 场景），核心瓶颈有三个：**
- **每次 verify 窗口里 CPU 未命中专家太慢**（GPU 算完自己卡上的专家后要等 CPU 池算完剩余专家）→ 对策：#3896（AVX-512 CPU 内核加速）+ **#4487（DDR5 与 PCIe 双总线同时算，GPU 直接从内存拉一部分专家算，不再干等 CPU）**。
- **16GB 显存里专家命中率受挤压**（KV 缓存、prompt 暂存区、dense 权重碎片各占一块）→ 对策：#4203（加权弹性 `ext_` 副本 + 部分借出不丢热副本）+ #4329（arena 省 290 MiB 显存）+ #3780（把稀疏 KV 行放内存，400k 省 ~1.6 GiB 显存给专家缓存）。
- **草稿接受率与冷启动热度** → 对策：#4112（已在 main 和最新 #4203 里：持续 decode 时临时借显存补全 MTP drafter 专家）+ #3676 验证（本 fork 单独做了 `opt/6` 分支供你实测是否保留）。

### 1.2 “GPT 参考了一个不知道什么的 PR，把速度提到刚开始高峰 190 t/s”最可能是哪一个？

按可能性排序：

- **头号嫌疑：PR #4112（`mistral5: borrow spare VRAM for expert copies during sustained decode`）或其前身 #3678 的局部补丁。**
  - **#4112 不在官方 v0.11.0 里**（它是 12-23 之后才合入 main 的）。
  - 机制：单卡、单槽、MTP 开启、0 文件（SSD）专家、自动放置模式下，从第 8 个 draft 窗口起，临时借用超过 reserve 的空闲显存（保留至少 512 MiB 地板以上余量），先把 **MTP drafter 层剩余的 RAM 专家补全到卡上**，再补 **最多 4 个早期 MoE 层**（1, 2, 4, 0）的 RAM 专家；每层拷完后台切换设备表，prompt 读取、KV 压力或休眠时归还空间。
  - 实测效果（作者 PR 数据）：5090 上 conv 从 293.8 → 360.6 t/s、prose 330.3 → 398.6 t/s，草稿接受率上升。特点是“聊着聊着/持续 draft 后变快，遇到 prompt 读取或显存压力又释放”，完全符合你描述的“刚开始高峰 / 长任务能冲到 190 t/s”的现象特征。
  - **好消息：最新 `main` 和最新 `pr/4203` 里都已经包含了 #4112！** 只要你用本 fork 的 `opt/` 分支（基于最新 main 和最新 #4203），就自动带有它，不需要再找 GPT 当时那个补丁。但要注意触发条件（见下），不满足条件时它是关着的。
- **二号可能：#3678 原 PR 里的“更长 greedy 草稿验证（32 行宽窗口）”或“借用 KV 空间做专家副本”。**
  - #3678 只有部分进了 0.11.0（commit `2bbb8ef2`），#4112 的 PR 描述也写明自己是 split from #3678 的子集。完整 32 行验证窗口（`model.cpp` 的 `verify_window_rows` 在 `sessions<=1 && drafts==3` 时返回 `kSoloRows=32`）在最新 main 和最新 #4203 里也都有。
- **如何在你自己电脑上的旧魔改目录里 10 秒查出 GPT 当时到底打了什么补丁：**
  ```bash
  # 在你的魔改源码目录里执行：
  git log --oneline 14a54d72362ff3c92d15acc19fd3054cf20bc3b6..HEAD
  # 如果不是干净 git 历史（比如直接 copy 文件覆盖），看哪些文件与官方 v0.11.0 不同：
  git diff 14a54d72362ff3c92d15acc19fd3054cf20bc3b6 --stat -- src/ include/ data/flags.toml
  ```
  看 diff 里有没有 `decode_copies.hpp` / `experts.cpp`（对应 #4112）、`expert_tier_lookup.cpp` / `tier_policy.hpp`（对应 #3676）、`session_mtp.cpp`（MTP 相关）即可确认。

### 1.3 “400k上下文 reverse mb512” 是什么参数？

- 全仓库代码、`data/flags.toml` 和 PR 标题中**没有叫 `--reverse` 的 flag**。
- 最大可能是 **`--vram-reserve-mib 512`**（`reserve` 被听成/拼成 `reverse`）：即给显存副本外保留 512 MiB 空闲余量。这正是 Mistral 5 的默认值（`tier->free_floor` = 512 MiB）。你报出来“reverse mb512”说明 GPT 当时就是给你设了显存保留 512 MB。
- 另一个重要细节：**`--max-context` 只接受十进制整数**（`src/program/cli/arguments.cpp` 按十进制读整数），必须写 `409600` 或 `400000`，**写 `400k` 会直接报参数错误拒启**（`exit 78`）。（只有 `--kv-pool` 的 floor 值支持 `300k` / `1M` 这种后缀写法。）

---

## 2. 你已用的两个 PR 的最新状态（重要：#4203 已经不在 0.11.0 代码线上了）

### 2.1 PR #4203（最新 head `225a3ddf`，2026-12-24 13:40 更新）
- **最新版已经 rebase 到 12-24 的 main（merge-base `3ee1e4fb`），不是 0.11.0 代码线。**
  - 也就是说，如果你把 GitHub 上最新的 #4203 分支 merge 进 `v0.11.0`，实际会把 12-23 到 12-24 上午的大量 main 提交一起带进来（其中就包括 #4112、#4180、#4407、#3646 等，全部是好事！）。
- 最新版主动协调了上游已合并的 **#4407**：删掉了自己原来重叠的 `colmajor_down_mxfp4` 私有 kernel 和 `mixed_sparse_layers` 路径，改用上游的 VRAM-home 稀疏 `W_down` GPU 重排。
- 为了过仓库 1,000 行代码行数上限（`tools/check_file_lines.py`），它把大文件拆开：
  - `prompt.cpp` 拆出 **`prompt_experts.cpp`**；
  - `expert_tier_lookup.cpp` 拆出/拆进 **`expert_tier_fetch.cpp`** 和 **`expert_tier_lend.cpp`**。
  - **这也是为什么老的基于 0.11.0 的 PR（如 #3676）直接 `git merge` 会和 #4203 冲突，甚至把函数重复塞进旧文件——本 fork 的分支已经专门按这个新文件布局处理好了这些冲突。**
- 最新实测（作者 + 审查者 `giveen` 复核通过）：
  - active mixed-home 布局（233 VRAM homes + 279 RAM/层）：副本从均匀 532 槽 → 加权 1,484 槽，decode VRAM 命中率 **86.80% → 94.00%（+7.2 个百分点）**，decode **457.2 → 553.9 t/s（+21.2%）**，prompt **2,529.8 → 3,342.5 t/s（+32.1%）**。
  - 24 GB 卡上 `conv` 164 → 216（+31.5%）、`struct` 595 → 894（+50%）、`pp16384` +12.9%。
  - 质量：417 会话（491,059 assistant 行）配对 BF16 参考测试 KLD / Top-1 / PPL 差异均在标准误内；冻结布局控制组 bit-exact 一致。
  - 注意：这些是 24GB/32GB 5090 上的绝对数字，你 16GB 卡不能直接对数字，看相对提升方向即可（16GB 卡上副本基数小，加权分配 `kLayerSlotWeights` 后的收益在 `opt/2` 里实测）。

### 2.2 PR #3676（你正在用：平滑热度衰减 + 迟滞 + 修 `uses_` 清零）
- 真正有价值的**确定性 bug 修复**是：`lookup()` 里旧代码在迟滞拒绝晋升时也把 `uses_` 清零了，导致第 3、5、7（奇数）次 miss 永远攒不够 `admit_uses=2`（晋升死区）；#3676 改成 `uses_` 饱和计数、**只有真正 `claim()` 拿到槽位才清零**。
- `heat_` 连续指数衰减（`kVictimHalfLife` 从 256 改成 64）+ 迟滞 `cand >= victim * 1.25 + 1.0` 是**策略调优**，不保证在所有显存档位都正收益：
  - 作者自测环境是 **RTX 5070 12GB（每层只放 40~54 个专家）**：auto 模式 conv +3.63%、prose +1.93%、struct +1.27%，但 `pp16384` 下降约 0.9%。
  - 审查者 `giveen` 在评论区要求作者把“`uses_` 修复”和“heat 新策略”拆开做对照测量（截至调研日未见新补充数据）。
  - **16GB + #4203 加权 `ext_` 副本下**：#4203 按 `kLayerSlotWeights` 给热层分配更多 `ext_` 槽位并改了冷槽替换规则，再叠 #3676 的晋升门槛迟滞有可能互补，也可能互相拖慢晋升。
  - 所以我们专门给你提供了 **`opt/6-heat3676-on-b2`** 分支（已把 #3676 干净移植到 #4203 拆分后的 `expert_tier_fetch.cpp` 里，不会重复定义函数），你只需在实机上和 **`opt/2`** 做一组严格 A/B 对比，就能知道 #3676 在你的机器上到底值不值得留。本报告不替你盲猜结论。

---

## 3. 重点推荐的新 PR 清单（已按价值选入各对比分支）

| PR | 标题/作用 | 上游状态（2026-12-25） | 实测收益与条件 | 在本 fork 的位置 |
| --- | --- | --- | --- | --- |
| **#4487** | 层内未命中专家 DDR5+PCIe 双总线分担：GPU 通过 PCIe 从 RAM 直读一部分专家与 CPU 同时算，自适应份额 | OPEN，和 `main` 干净合并 | **专测 16GB 布局（85/512 在卡）**：conv **+21%**、struct **+37%**、prose **+13%**；低命中布局（40/层）conv +28%、struct +51%。Windows 真卡测试，417 会话质量在误差内。需 RAM 层被 CUDA pin 住，PCIe 带宽越快收益越大。 | `opt/3-main-4203-dualbus` |
| **#3896** | AVX-512 MXFP4 CPU 内核零溢出/STLF 消除（`mxfp4_avx512.cpp`） | OPEN，和 `main` 干净合并 | CPU 池带宽 **44 → 70 GB/s（+60~68%）**（7800X3D 实测），conv +21%、prose +26%、struct +43%。你的 9700X 是 Zen 5 原生 512 位 AVX-512 VNNI，很适合它的 `vpdpbusd` 路径。greedy 64/64 一致。只改 2 个文件！ | `opt/1` 及全部后续分支（B2~B6） |
| **#4329** | dense 权重打进单个 256B 对齐 arena | OPEN，和 `main`/#4203 干净合并 | 回收 **289.8 MiB VRAM**（CUDA 2 MiB 分配粒度碎片浪费），约等于多 ~90 个专家副本；模型加载 9s→6s。只改 3 个文件，输出完全一致。 | `opt/1` 及全部后续分支 |
| **#3780** | `--kv-resident host`：稀疏注意力 K/V 行驻留内存，卡上只留 indexer，按需流式取 top-2,048 个 key | OPEN，和 `main`/#4203/#4487 均干净合并 | 1M 上下文时卡上 KV 从 5.45 GiB → 1.33 GiB（省 4.2 GiB），每层 VRAM 专家 133 → 185。16GB 5060 Ti 实测跑通 **1M 上下文**（needle 5/5）。400k 下约省 1.6 GiB VRAM（~500 个专家槽位）。取舍：长上下文 decode 需从内存流式读 KV（作者在小上下文测试中 decode 慢 ~13%）。 | `opt/4-longctx-kvhost` |
| **#4028** | 短/中提示词（321~16,384 行）routed 读取：只拷最热专家上卡，其余给 CPU 池并行算 | OPEN，`mergeable=True`（与 `main` 无冲突） | **同款 RTX 5070 Ti 16GB、524K 上下文实测**：512 行 prefill **77 → 629 t/s（8 倍）**、1024 行 **151 → 987 t/s**、4K 行 **583 → 1,872**、16K 行 **2,102 → 3,454**。卡上热专家不被驱逐。注意首轮冷读因无计时先走 chunk 路径，第二轮起自动选优。 | `opt/5-routed-prefill` |

### 3.1 升级基底到最新 `main` 自动白捡的红利（0.11.0 没有）

本 fork 所有 `opt/` 分支基底都是最新 `main`（`d7f166a2`），相比 0.11.0 额外自带以下关键改进（**无需单独打 PR**）：

1. **#4180（强烈建议升级的理由）**：`sampled top-k` 少一道 barrier 的 CUDA 同步 bug 修复。0.11.0 带着这个 bug——长 prompt 下候选数恰好等于 `top_k` 时 warp 分支发散，导致**随机 GPU 页错误（Xid 31 `FAULT_PDE`，日志里可能报在 `stream_step` 或 `prompt failed`）**。审查者在 **RTX 5070 Ti 16GB 单卡**上复现：不加修复 10/10 失败，加修复 0/10。你跑 **400k 上下文长 prompt** 属于高风险区，0.11.0 不建议继续裸奔。
2. **#4112（`DecodeCopies`）**：见第 1.2 节，持续 decode 临时借显存补全 drafter 与早期 4 层专家。
3. **#4407**：VRAM-home 稀疏 `W_down` 列主序重排 + 没有文件层专家时跳过无用的 RAM swap 预留槽（省 RAM/槽位）。
4. **Windows 固定内存（pin）预算三连修复**（#3646、#4335/#4400、`b741b9dba`）：
   - 0.11.0 的 pin reserve 是 `max(budget/20, 1 GiB)`（5%）；最新 main 对单卡 host VMM（`SingleVmm`）降到了 **`budget/50 + 512 MiB`（2% + 0.5 GiB）**，并且修正了计数自身槽位、按模型映射卡范围算预算的逻辑。
5. **#4314 + 32 行单卡验证窗口**：多列变化表格也能做查找草稿；单卡单槽 MTP 3 草稿下 verify 窗口最高 32 行。`drafts_ = min(spec - 1, mtp_depth, 3)` 封顶 3，所以 `--spec 4` 和 `--spec 8` 的 MTP 链长都是 3 个草稿，但**默认/推荐 `--spec 4`** 保持与官方调优一致，别乱改大。
6. **`--late-edit-checkpoint`（#4376，默认关闭）**：长文档尾部附近小改动时多存一个 checkpoint 复用。你 400k 上下文如果经常改结尾附近的指令再重问，满足条件（`--prompt-cache >= 4`、无 RAM/disk 会话缓存层、单次仅 1 槽）可开启试试，见脚本注释。

---

## 4. 调研过但不推荐放进主力分支的 PR（避坑清单）

| PR / 特性 | 为什么不放进主力分支 |
| --- | --- |
| **#3852**（采样随机草稿 `drawn_drafts`） | 作者自测 T=0.6 基本持平；审查者 `giveen` 实测 T=0.8 k=20 conv 从 68.16 → 65.28 t/s 反而变慢，总耗时 115.08s vs 115.11s 持平。`giveen` 明确表示按住不合。**排除。** |
| **#3982 / #4290**（用空闲 prompt reserve 填 `ext_` 副本） | **#4203 已经包含了这个核心机制**（把弹性 `ext_` 副本槽放进空闲 prompt 工作区，并在 prompt 期间部分借出而不是清空整个 `ext_`）。#3982 和 #4203 在 `expert_tier_plan.cpp`/`session_state.cpp` 直接冲突，不需要重复叠加。 |
| **#4568**（自适应 RAM 专家淘汰）、**#4049**（canonical sharing） | #4568 管的是 **RAM 层放不下全部专家时的淘汰**——你有 96GB 内存，全部专家（约 46.3 GiB）本来就能全部放进 RAM 层，RAM 层根本不淘汰专家，所以用不上；且与 #3676 冲突。#4049 主要面向多副本 `pool` 模式的 canonical sharing，单卡用不上。 |
| **#4331**（Mistral 5 `--kv nvfp4`） | Mistral 5 的稀疏注意力只有 **1 个 KV head**、每层每位置 FP8 行才 528 字节（加 indexer 132 字节共 660 字节，池化后 ~6.4 KB/pos 是 9 个含 MTP 注意力层 + 池开销），`nvfp4` 省的那点显存远不及 #3780 把 K/V 行直接放内存（每位置省 4,224 字节）。#4331 还和 `main` 有 `flag_table.inc` 冲突。优先 #3780。 |
| **#4333 / #4330**（短 prompt 塞进 decode 窗口 / ≤1,024 行单 bank） | #4333 把 ≤1,024 行直接塞进 16 行小 decode 窗口，每窗都要串行等专家，实测不如 #4028 的“热专家上卡 + 其余 CPU 并行”。#4330 覆盖范围只有 ≤1,024 行，#4028 覆盖到 16,384 行且有同款 5070 Ti 实测和更完整的错误处理。 |
| **#3702**（非混合 CPU 的 SMT worker 自动调优） | 结论有用（7800X3D 上 11 workers 比 7 workers 快 4~6%），但代码本身多处 `rebase-needed` 冲突。**不需要它的代码**：直接用现成参数 `--pool-workers N` 手动 A/B（见第 6 节）。 |
| **#3405**（MTP 链全步 `ring=true` 算 RAM 专家 + 开放 `--suffix-draft`） | 修复了 MTP 第 2、3 步丢掉大部分 RAM 专家导致草稿变水的问题（draft len 确实涨了），但**窗口耗时也明显增加**：作者实测 `conv` 60.0→59.8 t/s（持平），`prose` 提升 5.5% 但 ms/window 从 ~25 涨到 ~30。叠加 #4487 或 #3896 后它的利弊可能翻转，可作为后续进阶实验，但当前 `experts.cpp` 与 #4203/#4487 有冲突，保持主力分支干净先不叠。 |
| **#3496**（pageable RAM 层通过 64MiB pinned 中转环晋升） | 对 **Windows 下部分 RAM 层没能 CUDA-pin 住**的场景很有价值（作者实测 64GB Windows 上 4~5 个 pageable 层 CPU 耗时 -59.8%，命中率 +7.8pp，struct +11.1%）。但它与 #4203 在 `expert_tier_lookup.cpp` / `expert_tier_ram.cpp` 冲突。**优先用第 5 节的方法让所有层都 pin 住（治本）**；若你在 Windows 原生跑且日志里仍有 `not pinned` 警告，再考虑单独解冲突合它（已在本报告记录方法与参数）。 |
| **#3877 / #3983**（`--expert-profile-save` 学习画像持久化） | 对“每次重启服务后前几百 token 偏慢、聊久了才热起来”有针对性（把学到的热专家保存到文件，下次启动直接放好）。两者都未合上游、标签 `rebase-needed`，主要冲突在生成文件 `flag_table.inc`（可重跑 `tools/flags/gen.py` 解决）和少量 `expert_tier` 文件。保持主力分支少改动未加，想玩的话优先级低于 #4487/#3896/#4028。 |
| **`--mmap-experts`（flag，不是 PR；在 main 上已由 #4408 开放给 mistral5）** | **在你 96GB 内存的机器上千万不要加这个参数！** 它在 Mistral 5 上的意思是“退出默认的常驻 RAM 副本模式，退回文件映射（0 固定 RAM 专家）”。速度依赖 OS 文件页缓存命中，还会和物理内存抢页缓存。96GB 内存全放 RAM 里（默认行为）最快最稳。 |

---

## 5. 比 PR 还重要的硬件 / BIOS / OS 层优化（针对你的具体配置）

### 5.1 先把免费的显存省出来（16GB 卡每层 1~5 个专家的差距就在这）

- **专家 blob 体积账**：每个路由专家（`up` 4096×768 + `down` 768×4096 = 6.29M 参数，MXFP4 每 32 值 17 字节）= **3.19 MiB**。28 个 MoE 层 × 512 + MTP 层 = 14,848 个专家，全放 RAM 约 **46.3 GiB**（你的 96GB 内存绰绰有余）。**VRAM 里每多出 1 GiB 空闲给副本 ≈ 多 320 个专家槽位（平均每层多 ~11 个）！**
- **显示器接主板核显（强烈推荐）**：9700X 自带 RDNA2 核显。在 B850 BIOS 里开启核显/多显示器输出，显示器线插主板 HDMI/DP，让 Windows 桌面、浏览器、Discord、Steam、壁纸软件都跑在核显上。独显桌面上浏览器/壁纸软件随便吃掉 600~1,500 MiB 显存，挪到核显相当于**白捡 200~470 个专家副本**（每层多 7~17 个）！跑分/推理时关掉吃 GPU 的悬浮窗软件（如部分硬件监控悬浮层、MSI Afterburner 的 OSD）。
- **确认 5070 Ti 插在第一槽 CPU 直连 x16**：
  - 华硕 TUF B850-PLUS 重炮手第一长槽是 CPU 直连 `PCIEX16(G5)`，下方长槽是芯片组分出的窄槽。一定插最上面那根！
  - 在系统里用 `nvidia-smi -q -d PCI` 看 `Link Width` 当前值必须是 **`16x`**（如果是 `8x` 或 `4x`，#4487 的 PCIe 双总线和 prompt 拷贝都会直接砍半收益）；`Link Gen` 确认跑在 Gen5 或 Gen4（部分 CPU/BIOS 默认或省电降成 Gen1/Gen2，看负载时是否升上去，`nvidia-smi -q -d CLOCK` 看负载频率）。
- **确认 DDR5-6000 开了 EXPO**：48GB×2 双通道很好（千万别再加两条凑 4 条，Zen 5 插 4 条很容易降频到 3600~4400）。进 BIOS 确认内存跑在 **6000 MT/s** 而不是默认 JEDEC 4800——差 25% 内存带宽直接体现在 CPU 专家池速度上。
- **Above 4G Decoding 与 Resizable BAR** 在 BIOS 里保持开启。

### 5.2 Windows 原生 vs Linux 原生 vs WSL2（对你影响很大）

- **Linux 原生在 Mistral 5 16GB 卸载场景下通常比 Windows 原生快 10%~20%**：
  - 对比社区 0.11.0 同为 16GB 卡（5060 Ti）的记录：Linux（`df2d868a`）conv **124.9** / struct **577.1**；Windows 原生（`7248c014`）conv **111.4** / struct **470.1**。同一张 5070 Ti + 9700X 的官方记录（`d1b3cd07`）也是 Linux 下测的。
  - 根本原因之一就是下面的 **Windows pin 固定内存预算天花板**：Linux 原生没有 DXGI non-local 预算上限，46.3 GiB RAM 专家可以全部 CUDA-pinned（参与批量 DMA 拷贝、#4487 PCIe 直读、晋升）。Linux 下记得给足锁定内存额度（`ulimit -l unlimited` 或 systemd `LimitMEMLOCK=infinity`，Docker 加 `--ulimit memlock=-1 --ipc=host`）。
- **如果你用 Windows 11 原生（不改 OS 也能最大化）**：
  - 固定内存受 **DXGI NON_LOCAL 预算**限制（可在启动日志搜索 `DXGI non-local budget`、`mapping allowance`、`RAM expert tier` 看数值）。
  - 启动时**默认 `--checkpoint-pool-mib 4096` 会先固定 4 GiB 内存给检查点池**，加上 3.1 GiB 视觉编码器固定内存（如果开了 `--vision dynamic`）、doorbell/映射缓冲等，会抢走 RAM 专家池（约 46.3 GiB）的 pin 额度，导致尾部几层变成 pageable（不能参与 #4487 双总线，批量拷贝也受限）。
  - **我们的启动脚本已内置对策**：默认不带 `--vision`（纯文本）、`--checkpoint-pool-mib 1024`（省 3 GiB pin 额度）、`--conversation-cache-mib 0`（关闭额外固定内存会话缓存层）、新基底（pin reserve 已从 5% 降到 2%+512MiB）。
  - **启动后必须检查的日志行**：
    - `expert homes of 512 per layer: main card ..., RAM ..., file ...` → **`file` 必须是 `0`**（不能落 SSD！若落 SSD，检查 `--ram-reserve-mib` 是否设得太大，脚本默认 `8192` MiB 对 96GB 很宽松）。
    - `RAM expert tier: ... CUDA-pinned through host VMM` 以及有没有 `RAM expert tier: N of M layers not pinned` 警告 → 若 `N > 0`：先把 `--checkpoint-pool-mib` 再降到 `512`，关闭一切浏览器/虚拟机后再重启；若仍降不下来且你想榨干 Windows 性能，可再合 #3496 或换 Linux。
    - 不要开 `--mmap-experts`（见避坑表）。
- **如果用 WSL2**：
  - 在用户目录 `.wslconfig` 里给足内存，例如 `[wsl2]` 下 `memory=80GB`、`swap=16GB`（默认只给物理内存一半 = 48GB，会导致 46.3 GiB RAM 专家 + 系统开销塞不下而溢出到 SSD！）。
  - Docker 运行时加 `--ipc=host --ulimit memlock=-1`。

### 5.3 自编译专属优化（Linux GCC 专属大招，零显存成本）

文档依据 `docs/building.md` 与 `cmake/host_tuning.cmake`（以下三个 `BASALT_HOST_TUNE` / `BASALT_PGO` / `BASALT_BOLT` **仅支持 Linux + GCC 13+**，Windows MSVC 会报错拒绝）：

1. **只编译 mistral5 与 sm_120**（大幅缩短编译时间）：
   - `-DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120 -DBUILD_TESTING=OFF`（要跑仓库测试时去掉 `BUILD_TESTING=OFF` 改 `ON`）。
   - 官方 `release.yml` 的 x64 Linux 构建也传 `-DCMAKE_CUDA_ARCHITECTURES=120`。
2. **CUDA 工具包版本建议 13.2+（如 13.5）**：`docs/building.md` 明确说明 CUDA 13.2 及更新版本解码窗口产品直接用 FP4/FP8 → BF16 转换，而 13.0/13.1 走较慢的经 FP16 转换路径。官方 release 矩阵里也有 `cuda_version: "13.5.0"` 的构建。如果你之前是用 CUDA 13.0.x 编译的，换成 13.5 可能有额外惊喜。
3. **`-DBASALT_HOST_TUNE=znver5`**：给 C、C++ 和 nvcc host pass 传 `-mtune=znver5`（针对你的 9700X Zen 5 调指令调度与代价模型，不改 baseline ISA、不破坏 AVX-512 运行时 dispatch）。
4. **PGO（`BASALT_PGO=GENERATE` → 跑真实负载 → `BASALT_PGO=USE`）**：
   - 对 Basalt 这种 host 侧调度/专家池/tier 管理代码很吃分支预测的程序，PGO 往往能带来几个百分点的无成本提升。
   - 官方示例（`docs/building.md` 第 104 行起，正好用 mistral5）：
     ```bash
     cmake -S . -B build-pgo -G Ninja -DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120 -DBASALT_PGO=GENERATE
     cmake --build build-pgo --target basalt-bench basalt
     ./bin/basalt-bench --model ./models/Mistral-5-Nano-Preview-MXFP4.basalt -t conv,struct,prose -r 2 -- --max-context 409600 --kv int8
     # 最好在 GENERATE 版本上再用你自己的客户端跑几轮真实长对话/agent 负载（覆盖真实路由和 host 代码路径），然后：
     cmake -S . -B build-pgo -DBASALT_PGO=USE   # 注意保持源码、路径、其它 cmake 选项不变
     cmake --build build-pgo --target basalt basalt-bench
     ```
5. Windows 编译提示：用官方 preset `cmake --preset release -DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120` 然后 `cmake --build --preset release`（preset 用 Visual Studio 生成器，不需要先开 Developer Prompt；构建会自动跑 `python_env` 目标调 uv 创建 `.venv`）。Windows 运行需能找到 CUDA 13 的 `cublas64_13.dll` 和 `cublasLt64_13.dll`（装 CUDA 13 toolkit 或把对应 `bin/x64` 放 PATH / 放 `bin/basalt.exe` 旁），跑 `./bin/basalt.exe doctor` 可一键自检。

---

## 6. CPU 线程数（`--pool-workers`）与门铃自旋的关系（你的 9700X 是 8 大核 16 线程）

- Basalt 在 Mistral 5 上除了 CPU 专家池的 worker 线程，还有 **1 个专门的 doorbell 自旋线程**（`experts.cpp` 的 `serve()`，忙碌时 `cpu_relax` 自旋等门铃）和 **主 CUDA 提交/宿主线**（也会自旋等待结果）。
- 在 8 物理核的 9700X 上：
  - 默认 `--pool-workers` 自动值 = `8 - 1 = 7` 个 worker。`7 workers + 1 doorbell + 1 host ≈ 9` 个活跃线程挤 8 个物理核——轻负载时 doorbell 有退避（`DoorbellNap` 在空闲时 nap），但密集 decode 时核数已经比较紧。
  - #3702 测过 **11 个 worker**（SMT 额外提供内存级并行）在 7800X3D 上比 7 个快 4~6%；而 Issue #4354 提醒**过度占满逻辑核会导致操作系统/显卡驱动中断把自旋 worker 抢占掉 4~10ms**（28 层累积起来很伤）。
- **结论：不要盲信单一数字，用我们脚本里的 `POOL_WORKERS` 变量各测 1 分钟**（配合 #3896 更快的 AVX-512 内核，甜点线程数可能比 #3702 时更低或更高）：
  - 推荐依次测试：`7`（默认基线，不设即 7）、`9`、`10`、`11`。
  - 每次看两个指标：tok/s 是否提高，以及长对话里有没有偶发窗口卡顿（OS 抢占）。选稳定且最快的那档写进你自己的启动配置。

---

## 7. 本 fork 的 6 个实验分支与 `main` 怎么配合用

| 分支 | 基于 | 包含的 PR（全部基于最新 main `d7f166a2` + 各自增量） | 回答你的哪个问题 |
| --- | --- | --- | --- |
| `main` | 上游 `main` (`d7f166a2`) | 无任何改动，纯净上游最新版 | 纯净基线对照（含 #4180、#4112、#4407） |
| `opt/1-main-avx512-arena` | `origin/main` | #3896、#4329 | 只加零冲突的 CPU AVX-512 内核加速 + 290 MiB arena 显存回收，看能快多少（风险最小）。 |
| `opt/2-main-4203-avx512` | `opt/1` | 上面全部 + **#4203（最新版）** | **推荐主力稳定版**：你现有路线的“最新 main + 最新 #4203”升级版，自带 #4112/#4180/#4407。 |
| `opt/3-main-4203-dualbus` | `opt/2` | `opt/2` 全部 + **#4487（DDR5+PCIe 双总线）** | **激进冲刺版**：冲击对话 decode 更高峰值（16GB 布局作者实测 +21% conv / +37% struct）。重点对比 `opt/2` 看它在你的 PCIe 代数/带宽和 pin 状态下的收益。 |
| `opt/4-longctx-kvhost` | `opt/2` | `opt/2` 全部 + **#3780（`--kv-resident host`）** | **400k 超长上下文实验版**：把稀疏 KV 行放内存换约 1.6 GiB 显存给专家缓存，缓解长上下文 prompt 暂存不足，测 decode 流式读 KV 的代价是否被专家命中提升抵消。 |
| `opt/5-routed-prefill` | `opt/2` | `opt/2` 全部 + **#4028（短/中提示词 routed 读取）** | **多轮 Agent/长文档短追问 TTFT 版**：解决 321~16,384 token 短/中提示词全量拷专家慢的问题（16K 行 prefill 2.1K → 3.45K t/s，512 行 77 → 629 t/s）。 |
| `opt/6-heat3676-on-b2` | `opt/2` | `opt/2` 全部 + **#3676（平滑热度衰减，已移植新文件布局）** | **检验你正在用的 #3676 还要不要留**：直接和 `opt/2` 做 A/B（其它代码完全相同，唯一差别就是 #3676）。 |

**推荐实机测试顺序（每一步都能单独编译出 `bin/basalt` 和 `bin/basalt-bench` 对比）：**
1. 先编译 `main`（或直接用官方 `v0.11.0` 记录你自己原来的数据）拿到你机器上的基线。
2. 编译 `opt/2-main-4203-avx512` 对比 `main` → 得出最新 #4203 + #3896 + #4329 的总收益。
3. 在 `opt/2` 基础上对比 `opt/3`（双总线）和 `opt/6`（#3676 去留）→ 这两个都是你日常 decode tok/s 最关心的变量。
4. 如果你的主要使用场景是多轮短追问 / agent 工具调用，重点测 `opt/5`（看每轮 TTFT 和总耗时）；如果你经常塞 200k~400k 长文档且显存吃紧/触发 decode window fallback，重点测 `opt/4`（启动参数里已默认带 `--kv-resident host`）。

> 诚实说明验证范围：本 fork 的所有合并分支已完成 git 三方合并与人工逐块冲突审查，并通过了上游仓库的全部非编译类静态与配置检查（`tools/flags/gen.py --check`、`tools/check_file_lines.py`、`tools/check_model_layering.py`、`tools/test_flag_table.py`、`serve/tests/test_config.py`、`tools/check_stderr_logging.sh`、`tools/check_platform_boundary.sh`、`tools/check_cu_includes.sh`），以及冲突文件括号配对、跨文件声明/定义唯一性检查。**由于整理代码的机器没有 CUDA 13 编译环境和 sm_120 GPU，尚未在 RTX 5070 Ti 实机上编译运行。** 请在目标机上编译各分支并先用自带的 `run-bench` 脚本做基准测试；若编译出现任何报错，请把完整报错日志贴出来以便快速修正。
