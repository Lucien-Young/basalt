# OpenCode 搭配 Basalt（Mistral 5 Nano 16GB）最佳实践

> 适用场景：**Basalt（`opt/10-main-dualbus-16g`）+ Mistral 5 Nano（95B-A7B MXFP4）** 本地高速编码与自主 Agent 开发。

---

## 1. OpenCode 版本推荐

- **推荐版本**：官方最新 **OpenCode v2.6.x**（如 `v2.6.7+`，[anomalyco/opencode](https://github.com/anomalyco/opencode/releases)）。
- **为什么建议升级到 v2.6+**：
  1. **原生对接 Basalt 会话缓存**：OpenCode 发送的 `x-opencode-session-id` 请求头已被 Basalt 服务端原生优先识别，可避免父会话与子任务互相冲刷 KV Cache；搭配 `opt/10` 集成的 `#5158`（保留末轮检查点），改写或重试最后一条指令时可最大程度复用长上下文缓存。
  2. **原生处理思考块与工具调用**：v2 对 `reasoning_content` 流式输出、OpenAI 兼容端点工具调用以及大上下文窗口（400K）的支持明显优于旧版 v1.x。

---

## 2. 推荐 `opencode.json` 配置（对接本地 Basalt）

在项目根目录或用户配置目录配置 `opencode.json`（假设 Basalt 运行在 `http://127.0.0.1:8080`）：

```json
{
  "$schema": "https://opencode.ai/config.json",
  "provider": {
    "basalt-local": {
      "npm": "@ai-sdk/openai-compatible",
      "name": "Basalt Local (16GB Blackwell)",
      "options": {
        "baseURL": "http://127.0.0.1:8080/v1",
        "apiKey": "local"
      },
      "models": {
        "Mistral-5-Nano-Preview-MXFP4": {
          "name": "Mistral 5 Nano 95B-A7B (Basalt)",
          "limit": {
            "context": 409600,
            "output": 32768
          },
          "options": {
            "reasoningEffort": "high"
          }
        }
      }
    }
  },
  "model": "basalt-local/Mistral-5-Nano-Preview-MXFP4"
}
```

### 配置要点

1. **务必显式写大 `limit.context`（与 Basalt `--max-context` 匹配）**：不写或写小会导致 OpenCode 过早触发对话压缩，直接破坏 Basalt 的 Prompt Cache 连续命中。
2. **保持 `reasoningEffort` 为 `high` 或 `max`**：Mistral 5 Nano 在 `low` 档下复杂代码推理能力明显下降；本地 150–170+ tok/s 的速度完全足以支撑 `high` 档日常开发。
3. **模型名对齐 `/v1/models`**：若你在 `basalt_config_16g.json` 中设置了自定义 `"alias"`（例如 `"mistral5"`），把 `models` 下的键名同步改为该 alias 即可。
4. **大小模型混编（强烈推荐）**：可在同一份 `opencode.json` 中同时保留云端旗舰 Provider——日常改码、单测、批量重构和私有文件处理走本地 Basalt，遇到超复杂跨模块架构或卡死排错时一键切换云端模型。

---

## 3. 推荐加装的工具与 MCP（宁缺毋滥）

本地 95B-A7B 模型最怕 **System Prompt 膨胀与工具过多分散注意力**。只推荐补充能直接弥补本地模型短板的 **3 类轻量工具**：

| 工具 / 插件 | 推荐度 | 作用与理由 |
| :--- | :---: | :--- |
| **原生 LSP（语言服务器）**<br>*(TypeScript / Pyright / clangd / rust-analyzer)* | **★★★★★ 必装** | **收益最大且零额外 Prompt 负担**。OpenCode 原生接入本机 LSP 后，Mistral 5 Nano 改完代码立刻收到类型/语法诊断并自动修复，相当于给本地模型装了“编译期纠错眼”。 |
| **Context7 MCP**<br>*(最新开源库文档按需查询)* | **★★★★☆ 推荐** | 通过 `opencode mcp add context7 --url https://mcp.context7.com/mcp` 接入。专门弥补本地模型对冷门/新版 SDK API 的记忆缺口，避免瞎编过期用法（纯离线环境时可设 `"disabled": true`）。 |
| **单个轻量联网搜索 MCP**<br>*(如 Brave / Exa / 自建 SearXNG)* | **★★★☆☆ 按需** | 仅需联网查报错或最新资料时开启 **1 个**即可，不要同时挂多个同类搜索 MCP。 |

### 在项目根目录放一份精简 `AGENTS.md`

对本地 95B 模型而言，一份 **30–50 行以内** 的项目 `AGENTS.md` 远比任何复杂插件管用，写清 3 件事即可：
- 项目目录结构（3–5 行）；
- 一键编译命令与单测命令（要求模型修改代码后**必须执行验证**）；
- 关键代码规范与禁区（例如禁止修改的目录）。

---

## 4. 明确不推荐的插件与避坑清单（本地模型常见负优化）

1. **避免重型多 Agent 编排套壳插件**：
   - 会向 System Prompt 注入上万 token 的复杂角色路由、子代理协议与强约束规则，极易淹没 95B-A7B 模型的注意力，且社区实测 Mistral 5 Nano 在多子代理套壳下容易陷入配置死循环或过度解释不干活。
2. **控制同时启用的 MCP 数量（建议 ≤ 2–3 个，总工具数 ≤ 20）**：
   - 每个 MCP 工具的 JSON Schema 都会常驻在请求前缀中，工具过多既拖慢 Prefill、又会明显拉低本地模型的工具调用准确率；不常用的 MCP 请在配置中标注 `"disabled": true`。
3. **禁止每轮改写 System Prompt 的动态插件**：
   - 任何在系统提示词中每轮插入精确到秒的动态时间、动态状态的插件，都会直接导致 **Basalt Prompt Cache 失效**、每轮重新 Prefill 全部历史上下文。
4. **单槽模式（`--max-running 1`）下避免盲目并发开一堆子 Agent**：
   - 16GB 单卡单槽本身是为单流最高速度优化的；多路并行子 Agent 会导致上下文频繁切换与专家缓存抖动，串行分步执行反而更快更稳。
