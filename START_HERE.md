# 新手中文导读：Mistral 5 Nano on RTX 5070 Ti 16GB（Basalt 优化实验）

> 欢迎！很久没用 GitHub 的话，从这一页开始看就够了。
> 本页所在的 **`guide`** 分支**专门用来放中文说明书和调研资料，不是拿来编译测试的版本**。
> 源码本身和 `main` 完全一样，这样你可以放心把这一页当说明书看，所有链接都能直接点开。

---

## 1. 30 秒看懂这个仓库怎么安排的

这个仓库是从 Basalt 官方仓库（`jesdga95/basalt`）复制（Fork）到你账号下的一份副本。我们按“用途”把不同内容放在不同分支里：

```text
guide（当前分支：中文说明书 + PR 调研资料，源码没动）
  └─ main（和官方最新版 main 完全一模一样的纯净基线，用来当对照组）

官方最新 main
  └─ opt/1-main-avx512-arena  =  main + 〔#3896 CPU内核加速〕 + 〔#4329 省290MiB显存〕
       └─ opt/2-main-4203-avx512  =  opt/1 + 〔最新 #4203 加权专家缓存〕  ← 推荐先测的主力版
            ├─ opt/3-main-4203-dualbus =  opt/2 + 〔#4487 双总线：GPU和CPU同时读内存专家〕
            ├─ opt/4-longctx-kvhost    =  opt/2 + 〔#3780 KV行放内存省显存〕
            ├─ opt/5-routed-prefill    =  opt/2 + 〔#4028 短提示词只搬热专家上显卡〕
            ├─ opt/6-heat3676-on-b2    =  opt/2 + 〔#3676 你原来在用的平滑热度策略〕
            └─ （以上 7 个 PR 全加在一起 = 分支 `opt/7-all-in-one`，全叠加实验版）
```

**最重要的理解：**
- `opt/3` 到 `opt/6` **不是按顺序一个叠一个**，它们是从 `opt/2` 分出去的 **4 条平行岔路**，每个只多一样东西，方便你单独测出“到底是谁带来了提速”。
- 每个分支里的 PR 都是公开推理引擎社区的改进提案（Pull Request）：有的已被官方收进 `main`，有的还没被官方点头合并（比如 #4203、#4487），我帮你提前合并好了。

## 2. 第一次上手怎么选分支

想看**所有调研过的 PR**：直接看 **[PR 分级总目录 `OPT_16G/PR-CATALOG.md`](./OPT_16G/PR-CATALOG.md)**——里面有精编六大类，以及**全部 324 个已研究 PR 逐条台账**（第七部分，Ctrl+F 查编号即得结论），并附带离线档案 **[`pr_research_index.json`](./OPT_16G/pr_research_index.json)**（存了全部 PR 正文、状态快照和 Issue 评论）。以后不用再从头上网搜旧 PR，只需查 2026-12-25 之后的新增量。

下面给不想看长清单时的省事选法（只先测 3 个 + 可选全叠加版）：

| 顺序 | 分支名 | 它是干什么的 | 点这里直接打开它的调优说明 |
| --- | --- | --- | --- |
| 第 1 个 | `opt/2-main-4203-avx512` | **最像你现在用的魔改版**，但升级到了最新代码线，带了最新 #4203 + AVX-512 CPU 加速 + 省显存，并且自带长 prompt 防崩溃修复 #4180 | [打开它的 README](https://github.com/Lucien-Young/basalt/blob/opt/2-main-4203-avx512/OPT_16G/README.md) |
| 第 2 个 | `opt/3-main-4203-dualbus` | 在上面基础上多了“GPU 通过 PCIe 一起从内存读专家算”，专门冲更高对话速度 | [打开它的 README](https://github.com/Lucien-Young/basalt/blob/opt/3-main-4203-dualbus/OPT_16G/README.md) |
| 全加实验 | `opt/7-all-in-one` | 把上面全部 7 个核心 PR 一次全合进一个分支（看“全加”到底赢不赢） | [打开它的 README](https://github.com/Lucien-Young/basalt/blob/opt/7-all-in-one/OPT_16G/README.md) |
| 对照用 | `main` | 官方最新纯净版（里面已经有 #4112、#4180、#4407 等官方合并改进） | [打开 `main`](https://github.com/Lucien-Young/basalt/tree/main) |

剩下 3 个按需再看：
- `opt/1`：想看“只加 CPU 内核加速和显存回收（不加 #4203 大改动）”有多快时用它。
- `opt/4`：经常跑 200K~400K 超长上下文，想试试“把 KV 放内存、显存多放专家”时用它（它的脚本自带开关，同一个编译产物就能开关对比）。
- `opt/5`：多轮聊天 / Agent 工具调用时，每次只追加几百~几千 token 但等第一个字很慢，用它（实测 512 行 prefill 能快好几倍）。
- `opt/6`：专门和 `opt/2` 对比，检验你现在用的 #3676 还要不要留。

## 3. GitHub 网页上 3 个最常用操作（不用敲命令）

1. **切分支看文件**：在仓库页面左上角点绿色的 **`guide ▾`** 下拉按钮 → 在搜索框输入 `opt/` → 点想看的分支名。网页上的文件列表立刻变成那个分支的文件。
   - 切到任意 `opt/` 分支后，根目录会有一个 **`OPT_16G.md`**，点开它就是那个分支的中文说明入口。
2. **看两个分支到底差哪几行代码（Compare）**：
   - 看 `opt/3` 比 `opt/2` 多了什么：https://github.com/Lucien-Young/basalt/compare/opt/2-main-4203-avx512...opt/3-main-4203-dualbus
   - 看 `opt/6` 比 `opt/2` 多了什么（也就是 #3676 的净改动）：https://github.com/Lucien-Young/basalt/compare/opt/2-main-4203-avx512...opt/6-heat3676-on-b2
3. **看历史改动记录（Commits）和合并来源（Merge commit）**：点文件列表上方中间的 `xxx commits` 链接，能看到 `Merge PR #...`（合并哪个 PR）、`docs(16g): ...`（加说明书和脚本）等每一条记录，点进去能看改了哪些文件。

## 4. 在你的 5070 Ti 电脑上下载与切换（复制粘贴即可）

下载公开仓库**不需要登录 GitHub**（只有往上传 push 才需要登录）。装好 Git 后在你想放代码的目录执行：

```bash
git clone https://github.com/Lucien-Young/basalt.git
cd basalt

# 切到推荐主力 opt/2（git switch 与老式 git checkout 效果一样）：
git switch opt/2-main-4203-avx512
```

编译（只编 Mistral 5 架构 + 你的 5070 Ti `sm_120`，最省时间）：

- **Linux（建议 CUDA 13.2~13.5、GCC 13+、Ninja）：**
  ```bash
  cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120 -DBUILD_TESTING=OFF
  cmake --build build -j 16
  ```
- **Windows（PowerShell，Visual Studio 2022+ / CUDA 13 toolkit）：**
  ```powershell
  cmake --preset release -DBASALT_MODELS=mistral5 -DCMAKE_CUDA_ARCHITECTURES=120
  cmake --build --preset release
  ```

编译完启动（模型文件默认放在 `./models/Mistral-5-Nano-Preview-MXFP4.basalt`，脚本第一行参数或 `-Model` 参数可以改成你的实际路径）：

- Linux：
  ```bash
  chmod +x OPT_16G/*.sh
  ./OPT_16G/start-5070ti.sh          # 启动服务，浏览器打开 http://127.0.0.1:8080
  ./OPT_16G/run-bench.sh std         # 或者跑标准测速（日志存到 ./bench-results/）
  ```
- Windows：
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\OPT_16G\start-5070ti.ps1
  .\OPT_16G\run-bench.ps1 -Mode std
  ```

### ⚠️ 新手最容易踩的坑：切了分支一定要重新编译！
`git switch` 只更换源代码，**不会自动更换 `bin/` 里已经编译好的可执行文件**。每次切到另一个分支，都要重新跑上面的编译命令，再启动测试（也可以用 `./bin/basalt --version` 核对版本哈希与网页上的 commit 编号一致）。
如果已经测过一轮想拉取我们后来推的修复，先执行 `git pull` 再重新编译。

## 5. 基本概念小词典（一分钟扫盲）

- **Fork**：把别人开源仓库复制一份到自己名下，你随便改不影响原作者。
- **Branch（分支）**：同一份代码的不同平行版本线。官方默认主干叫 `main`，我们的 `guide` 是说明书分支，`opt/*` 是各优化实验分支。
- **Commit（提交）**：一次修改存档，带作者、时间和说明。
- **PR（Pull Request）**：社区成员向官方提交的代码改进提案，编号如 `#4487`、`#4203`。有的已被官方合并进 `main`，有的还在讨论。你可以点我们分支 README 里的 PR 编号链接去看原作者说明和网友评论。
- **Merge（合并）/ Conflict（冲突）**：把两个分支的代码合到一起；两边改了同一行时 Git 需要你（或我）手动决定保留谁。每个 `opt/` 分支的 README 都写了冲突是怎么解的。
- **push / pull / clone**：`clone` 第一次从 GitHub 下载到电脑；`pull` 把 GitHub 上的更新拉下来同步本地；`push` 把本地修改传回 GitHub。

## 6. 验证范围与遇到问题怎么办

各 `opt/` 分支已通过上游非编译静态/配置检查（flags 一致性、行数限制、模型分层、配置测试、平台边界检查等）与脚本参数校验，但整理机器没有 CUDA 编译环境，**还没在 5070 Ti 实机上编译运行过**。

编译报错、启动报错或第一轮测速数字出来后，欢迎直接发到本仓库的 **Issue #1**（https://github.com/Lucien-Young/basalt/issues/1 ）里留言，或直接贴给 AI 助手让它继续帮你改并推送更新到对应分支。
