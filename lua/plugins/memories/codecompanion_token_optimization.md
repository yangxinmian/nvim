# CodeCompanion Token 过长问题修复

## 日期: 2026-02-10

## 问题描述
用户在 CodeCompanion 对话过程中频繁遇到 token 超长报错。
根本原因是 HTTP 适配器（copilot）是无状态的，每次发送都携带完整对话历史，
工具调用输出（read_file, cmd_runner, grep_search 等）累积后导致上下文溢出。

## 修改内容

### 1. form_messages 包装器中添加自动截断逻辑（核心修复）
- **修复 3: 单条消息截断** — `MAX_MSG_CHARS = 12000`（~3000 tokens），对 tool 和超长 user 消息自动截断，保留头尾
- **修复 4: 总上下文裁剪** — `MAX_TOTAL_CHARS = 300000`（~80K tokens），超限时保留 system 消息 + 最近 20 条消息，删除中间历史

### 2. 适配器 max_tokens 统一设为 16384
- copilot, opus, haiku, gemini 适配器均设置 `max_tokens = 16384`
- 控制单次响应输出长度

### 3. 工具配置优化（减少源头 token 消耗）
- `file_search`: max_results 15 → 10
- `get_changed_files`: max_lines 300 → 200
- `grep_search`: max_files 10 → 8, 新增 max_results = 30

### 4. system_prompt 添加 Token 管理规则
引导 LLM 主动控制 token 消耗：
- read_file 必须指定精确行范围
- cmd_runner 用 `| head -50` 限制输出
- grep_search 使用精确搜索词
- 每次只读取必要代码片段

### 5. intro_message 更新
新增 `<C-x> 清空` 提示，方便用户记住快捷操作

## 关键参数说明
| 参数 | 值 | 说明 |
|------|------|------|
| MAX_MSG_CHARS | 12000 | 单条消息最大字符数，约 3000 tokens |
| MAX_TOTAL_CHARS | 300000 | 全部消息最大字符总数，约 80K tokens |
| keep_recent | 20 | 上下文裁剪时保留的最近消息数 |
| max_tokens | 16384 | 适配器单次响应最大输出 token 数 |

## 用户使用建议
1. 对话变长时使用 `/compact` 压缩对话历史
2. 用 `<C-x>` 清空对话重新开始
3. 自动截断和裁剪机制会在后台自动生效，无需手动干预

## 修改文件
- `/root/.config/nvim/lua/plugins/codecompanion.lua`
