# 硬件、BIOS、显卡超频与 Windows 调优指南（16GB Blackwell + 96GB DDR5）

> 目标参考平台：**Windows 11 原生 + RTX 5070 Ti 16GB（Blackwell `sm_120`）+ Ryzen 7 9700X（Zen 5）+ 2×48GB DDR5（96GB）**，运行 **Mistral 5 Nano（95B-A7B MXFP4）**。
> 除升级 Basalt 分支代码外，硬件链路、BIOS 内存带宽、显存超频与 Windows 系统配置往往能额外带来 **15%–30%+** 的综合提速。

> ⚠️ **风险提示**：BIOS 内存调参、CPU 负压与 GPU 超频均受个体体质、主板供电与散热条件影响，请遵循**分步微调 → 烤机验稳 → `basalt-bench` 实测验证**原则，确认无 WHEA 报错、无 GDDR7 ECC 暗降速后再长期使用。

---

## 1. 核显接显示器（按日常负载决定是否采用）

Mistral 5 Nano 单个 MXFP4 专家约 `3.16 MiB`，28 个 MoE 层合计每增加 **1 个/层** 需约 `88.5 MiB` 显存（因此 8 GiB 专家显存对应日志中的约 **90/512 个/层**，即全模型合计约 2,520 个）。

- **真实收益评估（Windows 11 实测口径）**：
  - **空载/轻度桌面场景（收益有限）**：独显接显示器约占 `0.8 GiB`，改插核显后因 WDDM/后台服务仍占约 `0.3 GiB`，净释放仅约 **`0.5 GiB`**（折合每层仅多 **~5–6 个**专家，对空载跑分提升有限，通常 1%–3%）。
  - **多开重度桌面场景（核心价值）**：若一边跑本地模型一边开大量浏览器标签页、Electron 类 IDE/聊天软件或多屏 4K 高刷桌面，前端进程会把显示卡显存动态吃高到 `1.5–2.5 GiB`，不仅挤占专家槽，还容易触发 Windows WDDM 共享显存分页导致解码突然掉速，或长 Prefill 时触发驱动 TDR 卡顿。改插核显的主要收益是**稳住显存水位与免受桌面抢占**，同时可将 `--vram-reserve-mib` 从 `700–1024` 安全下调至 `384–512`。
- **可选配置方式**：
  - BIOS 设置 `Primary Video Device` = `Integrated Graphics (IGD / IGFX)`、`iGPU Multi-Monitor` = `Enabled`，显示器改插主板视频口；并在 Windows「设置 → 系统 → 屏幕 → 显示卡」中将浏览器/IDE 指定为核显，避免它们仍默认挂载到 5070 Ti。

---

## 2. 主板 BIOS 调优（AM5 + Ryzen 7 9700X + 2×48GB DDR5）

### 瓶颈原理

Ryzen 7 9700X 为单 CCD 架构，其 Infinity Fabric 读带宽物理上限为 `32 B/cycle × FCLK`。在默认 `FCLK = 2000 MHz` 下，理论读上限仅 `~64 GB/s`，`basalt-bench --hardware` 实测 `ram_gbps` 通常只有 **`53–55 GB/s`**，直接限制 CPU 专家池的吞吐上限。

### 推荐 BIOS 参数表

| BIOS 选项 | 默认 / 常见值 | 保守推荐值 | 进阶推荐值 | 作用与注意事项 |
| :--- | :--- | :--- | :--- | :--- |
| **EXPO / XMP** | 关闭（4800） | **开启（6000 MT/s）** | **6200 / 6400 MT/s** | 必须先保证双通道（A2 + B2 插槽）与 EXPO 生效 |
| **UCLK DIV1 MODE** | Auto | **`UCLK = MEMCLK`（1:1）** | **`UCLK = MEMCLK`（1:1）** | 切勿掉入 1:2 分频，否则内存延迟与同步开销显著恶化 |
| **FCLK Frequency** | `2000 MHz` | **`2100 – 2133 MHz`** | **`2167 – 2200 MHz`** | **最直接的 CPU 专家池提速项**（2000 → 2200 理论读带宽 **+10%**）；若超到 2200 以上触发纠错重传反而降速，须以 `ram_gbps` 实测为准 |
| **CPU SoC Voltage (`VSOC`)** | Auto | **`1.20 V`** | **`1.22 – 1.25 V`** | 稳定高 FCLK 与 2×48GB 高频内存的关键电压，**严禁超过 `1.30 V`** |
| **`tREFI`（刷新间隔）** | Auto (~11,000) | **`50000`** | **`65535`** | 减少 DDR5 刷新打断，提升持续流式读带宽；需机箱风道良好、内存温度 `< 55°C` |
| **`tRFC`（2×48GB 3Gb M-die）** | Auto (~880–950) | **`520 – 560`** | **`450 – 500`** | 降低行刷新停顿（具体下限视颗粒体质而定，务必跑 TM5 / Karhu 验稳） |
| **`Power Down Enable`** | Auto / Enabled | `Auto` | `Disabled` | 关闭可略降访问延迟；若休眠/冷启不稳定请改回 `Auto` |
| **PBO + Curve Optimizer** | Auto | **All-Core Negative `-15`** | **All-Core Negative `-20 ~ -25`** | 降低 AVX-512 满载电压与温度，稳住 9700X 全核高频 |
| **PCIe x16 速率与 BAR** | Auto | **`Gen 5`（PCIe 5.0 x16）** | **`Gen 5` + `Above 4G` + `Re-Size BAR`** | 保证 H2D 带宽跑满 `~45–55 GB/s`（PCIe 4.0 仅 `~28 GB/s`），对 `#4487` DualBus 收益尤其明显 |

### BIOS 生效验证

调优后执行 `.\bin\basalt-bench.exe --hardware`，重点核对两项指标：
- `ram_gbps`：9700X 单 CCD 经调优后应从 ~53–55 GB/s 提升至 **`58–63+ GB/s`**；
- `pcie` / `h2d_gbps`：应显示 **`5.0 x16`**，H2D 速度达到 **`45–55 GB/s`**（若仅为 `4.0 x16` 或 `x8`，检查主板 M.2 通道共享与 BIOS PCIe 设置）。

---

## 3. RTX 5070 Ti 16GB 显卡超频与降压（MSI Afterburner）

### 瓶颈原理

单流解码高度受限于 **GDDR7 显存带宽**（Memory-Bound），因此 **拉高 GDDR7 显存频率的收益远大于核心超频**；而核心频率与功耗墙主要改善长上下文 Prefill 速度。

### 推荐参考数值

| 调优项 | 默认规格 | 保守稳用档 | 进阶冲刺档 | 说明与避坑要点 |
| :--- | :--- | :--- | :--- | :--- |
| **GDDR7 显存偏移（核心收益）** | `0 MHz`（28 Gbps / 896 GB/s） | **`+1500 MHz`**<br>*(等效 ~31 Gbps / ~992 GB/s)* | **`+1800 ~ +2000 MHz`**<br>*(等效 ~31.6–32 Gbps / ~1,011–1,024 GB/s)* | **GDDR7 具备片上 ECC**：超频过高不会立刻花屏，而是静默触发纠错重传导致**带宽反降**！务必逐档（+1500 → +1800 → +2000）实测 `basalt-bench` 确认速度单调上升 |
| **GPU 核心频率偏移** | `0 MHz` | **`+200 ~ +250 MHz`** | **`+300 ~ +350 MHz`** | 主要加快 Prefill 与稠密矩阵算力；体弱卡建议控制在 +250 MHz 以内 |
| **降压超频曲线（可选静音方案）** | 默认自动电压 | **`0.950 V @ ~2900 MHz`** | **`0.975 V @ ~3000–3050 MHz`** | 在 Afterburner 曲线编辑器中定频降压，可降 30–50 W 功耗与噪音同时维持高频 |
| **Power Limit（功耗墙）** | `100%`（300 W） | **`100% – 105%`** | **`110%`（~330 W）** | 防止 16K–64K 长上下文 Prefill 时撞功耗墙降频 |

> **超频验收标准**：开启超频后，用 `--seed 1` 跑一轮 `run-bench.ps1 -Mode std`，确认：① `conv` / `prose` 速度确有正向提升（排除 GDDR7 ECC 暗降速）；② 无 CUDA 错误或输出乱码。

---

## 4. Windows 11 原生系统必做调优

1. **开启「锁定内存页」（启用大页内存）**：
   - 按 `Win + R` 运行 `gpedit.msc` → `计算机配置` → `Windows 设置` → `安全设置` → `本地策略` → `用户权限分配` → **`锁定内存页`**，添加当前 Windows 用户并重启生效（否则引擎只能退回 4 KiB 小页，TLB 开销更高）。
2. **保持充足虚拟内存（页面文件），切勿关闭**：
   - Windows 会将 GPU 分配与全部锁页内存统一计入系统 Commit Charge。96GB 物理内存跑大 MoE 时若关闭或把页面文件设得过小，容易触发 `commit charge` 报错或导致部分专家层无法 pin（退化为 pageable 掉速）。建议保持**系统托管**或手动分配 **32–64 GB** 页面文件。
3. **坚持 Windows 11 原生运行，不要套 WSL2**：
   - WSL2 会大幅收紧锁页内存额度，导致专家被迫退回普通分页内存，实测速度显著落后于 Windows 原生编译版。
4. **使用 CUDA 13.2+ Toolkit 本地编译**：
   - 本地安装 **CUDA 13.2 或更新版本** 编译时，Basalt 解码窗口可直接将 FP4/FP8 转 BF16（CUDA 13.0/13.1 需经 FP16 中转）。
5. **电源计划与 TDR 防超时**：
   - 电源计划切换至**高性能 / 卓越性能**；若 5070 Ti 仍接显示器并在超长 Prompt 预填充时偶发驱动超时重置（TDR），可在注册表 `HKLM\SYSTEM\CurrentControlSet\Control\GraphicsDrivers` 下新建/修改 DWORD 值 `TdrDelay` 为十进制 `10`–`20` 并重启。

---

## 5. 运行参数、量化档位与替代方案参考

1. **实测扫描 `--pool-workers`（不要盲目拉满逻辑线程）**：
   - 9700X 为 8 核 16 线程，受单 CCD 带宽与同步开销影响，通常在 **6–10 线程**间存在甜点。建议用 `run-bench.ps1` 对比 `-PoolWorkers 6 / 7 / 8 / 10` 取最高值。
2. **深上下文对比 `--kv-resident host`**：
   - `opt/10-main-dualbus-16g` 已集成 `#5084`（16K 4 路 VRAM 热点 KV 缓存）与 `#5086`（host-KV prefill staging）。当实际对话经常超过 `150K–400K` 时，可对比默认 VRAM KV 与 `-KvResident host`，后者能腾出更多显存给热专家槽位。
3. **按任务切换采样温度**：
   - 代码补全、重构、JSON/表格生成任务将客户端 `temperature` 设为 `0`（greedy），可触发 Basalt 最长 31 token 的后缀/重复序列查找草稿，速度跃升至 **400–600 tok/s**；日常开放式对话与写作保持 `temperature = 0.6`。
4. **更紧凑的量化档位权衡**：
   - 原生 MXFP4 为 `55.15 GiB`；若能接受轻微量化损耗以换取更高显存命中与更少内存读取，可评估 `~3.0–3.2 bpw` 级高保真包（如 `IQ3_XXS` 约 `41 GB`，相对原生 MXFP4 Top-1 保持 ~95%），单流速度可再提升 **20%–40%**。
5. **Windows 单模型专用引擎横向参考**：
   - Basalt 胜在多模型支持、严格质量门控与完整 OpenAI/Anthropic API；若仅追求 Mistral 5 Nano 在 Windows 16GB 单卡上的极限解码吞吐，也可横向对比社区面向 Windows 16GB 编写的单模型专用引擎（如 [ChonkStream](https://github.com/Straull/ChonkStream)）。
