# CodeCompanion 优化分析

## 现有 Monkey-Patch 问题

### 1. 不够优雅
- 直接修改 `copilot_adapter.handlers.form_messages`，但这个 handler 在 Copilot 适配器中被
  `handlers(adapter)` 动态代理到 OpenAI 或 OpenAI_Responses 适配器
- 当模型使用 `responses` endpoint (如 gpt-5, codex-mini) 时，Copilot 的 `form_messages` 
  实际调用的是 `openai_responses.handlers.request.build_messages`，monkey-patch 对原始
  copilot module 的 `handlers.form_messages` 修改只影响 `completions` endpoint 模型
- 但 Copilot 的 `form_messages` 是实例级别的闭包，不是 module 级别的函数引用

### 2. 不同模型工具调用出错的根因
- **Gemini 模型** (通过 Copilot): tool_call 缺少 `index` 字段，导致并行工具调用时
  arguments 被串联到同一个 tool_call 中
- **Claude 模型** (通过 Copilot): /chat/completions 要求最后一条消息是 user 角色，
  但工具 auto_submit 后最后一条是 tool 角色
- **responses endpoint 模型**: 使用完全不同的消息格式 (input 而非 messages)，
  monkey-patch 无法触及

### 3. 代理层问题
Copilot 适配器的 `handlers()` 函数根据模型选择不同的处理器：
- completions endpoint → openai.handlers
- responses endpoint → openai_responses.handlers
每次调用都动态解析，monkey-patch 只在 module table 层面生效

## 优化方案
1. 使用 `vim.api.nvim_create_autocmd` 通过事件钩子来修复，而非直接 patch
2. 或者利用 codecompanion 的 `adapters.extend()` 机制，在适配器层面正确地覆盖 handlers
3. 将 monkey-patch 改为注册适配器时的 handlers 覆盖
