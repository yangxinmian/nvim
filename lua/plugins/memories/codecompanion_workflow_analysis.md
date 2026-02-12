# CodeCompanion ACP 迁移方案

## 日期: 2026-02-10

## 背景
用户之前用 monkey patch 修复 Copilot HTTP 适配器的两个 bug：
1. Gemini 并行工具调用时 JSON arguments 串联损坏
2. Claude 模型要求对话以 user 消息结尾

## 最终方案：迁移到 ACP 适配器
ACP (Agent Client Protocol) 适配器通过 CLI 进程通信 (JSON-RPC)，
Agent 自主管理工具调用、状态、JSON 格式，完全绕过 HTTP 适配器的所有 bug。

### 安装的工具
- `claude-code-acp` (npm: @zed-industries/claude-code-acp) — Claude Code 的 ACP 桥接
- `claude` (npm: @anthropic-ai/claude-code) — Claude Code CLI
- `gemini` (npm: @google/gemini-cli) — Gemini CLI
- 符号链接已创建到 /usr/local/bin/

### 适配器架构
| 适配器 | 类型 | 用途 | 认证 |
|--------|------|------|------|
| claude_code | ACP | Chat 主力 | ANTHROPIC_API_KEY 或 OAuth |
| gemini_cli | ACP | Chat 备用 | GEMINI_API_KEY |
| copilot | HTTP | Inline 备用 | Copilot OAuth |
| zhipu | HTTP | Inline 主力 | 硬编码 API Key |
| deepseek | HTTP | 备用 | DEEPSEEK_API_KEY |

### ACP vs HTTP 关键区别
- HTTP: 无状态，每次发送全部历史消息，插件管理工具调用 → 需要 patch
- ACP: 有状态，Agent 管理上下文，Agent 自带工具 → 零 patch

### 配置文件
- 路径: /root/.config/nvim/lua/plugins/codecompanion.lua
- 零 monkey patch / handler 覆盖
- Chat 使用 ACP 适配器 (claude_code)
- Inline 使用 HTTP 适配器 (zhipu)
- 通过 `ga` 按键或 `<leader>ag` 切换适配器

### 注意事项
- ACP 适配器不支持 CodeCompanion 内置 tools (@cmd_runner 等)，因为 Agent 有自己的工具集
- ACP 适配器的 slash commands 用 `\` 前缀（Agent 自己的命令），`/` 是 CodeCompanion 内置的
- 首次使用 claude_code 需要运行 `claude setup-token` 配置认证
