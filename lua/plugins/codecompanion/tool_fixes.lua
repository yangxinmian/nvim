-- =================================================================
-- CodeCompanion 工具调用修复模块
--
-- 通过 autocmd 事件钩子注入修复逻辑，解决以下问题：
--
-- 1. Gemini tool_call arguments 串联损坏
--    Gemini 并行调用多工具时不设置 tool.index，导致多个 tool_call
--    的 arguments 被串联 (如 '{"q":"a"}{"q":"b"}')，不是合法 JSON。
--
-- 2. Claude /chat/completions 端点的 prefill 错误
--    要求对话以 user 消息结尾，但工具 auto_submit 后最后是 tool 角色。
--
-- 3. responses endpoint 模型的兼容性
--    gpt-5、codex-mini 等使用 responses endpoint，消息格式为
--    { input = {...} } 而非 { messages = {...} }，需要分别处理。
-- =================================================================

local M = {}

local log -- 延迟加载

--- 获取 log 模块（延迟加载，避免启动时依赖）
local function get_log()
  if not log then
    local ok, mod = pcall(require, 'codecompanion.utils.log')
    if ok then
      log = mod
    end
  end
  return log
end

--- 修复被串联的 tool_call arguments
--- Gemini 并行工具调用时不设 index，导致多个 JSON 对象被拼接到同一字段
--- 例如: '{"q":"a"}{"q":"b"}' → 只保留第一个合法 JSON 对象
---@param args string 原始 arguments 字符串
---@return string 修复后的合法 JSON 字符串
function M.fix_concatenated_arguments(args)
  if type(args) ~= 'string' or args == '' then
    return args
  end

  -- 先尝试直接解析，合法则不需要修复
  local ok = pcall(vim.json.decode, args)
  if ok then
    return args
  end

  -- 策略 1: 拆分串联的 JSON 对象 '{...}{...}' → 取第一个
  local first_obj = args:match('^(%b{})')
  if first_obj then
    local ok2 = pcall(vim.json.decode, first_obj)
    if ok2 then
      local l = get_log()
      if l then l:warn('[ToolFixes] 修复串联的 tool_call arguments，保留首个 JSON 对象') end
      return first_obj
    end
  end

  -- 策略 2: 修复截断的 JSON '{"key": "value"' → '{"key": "value"}'
  if args:sub(1, 1) == '{' and args:sub(-1) ~= '}' then
    local fixed = args .. '}'
    local ok3 = pcall(vim.json.decode, fixed)
    if ok3 then
      local l = get_log()
      if l then l:warn('[ToolFixes] 修复截断的 tool_call arguments，补全右花括号') end
      return fixed
    end
  end

  -- 策略 3: 尝试拆分 JSON 数组被串联的情况 '[...][...]'
  local first_arr = args:match('^(%b[])')
  if first_arr then
    local ok4 = pcall(vim.json.decode, first_arr)
    if ok4 then
      local l = get_log()
      if l then l:warn('[ToolFixes] 修复串联的 tool_call arguments，保留首个 JSON 数组') end
      return first_arr
    end
  end

  -- 无法修复，返回空 JSON 对象避免污染后续请求
  local l = get_log()
  if l then l:error('[ToolFixes] 无法修复的 tool_call arguments，替换为空对象: %s', args) end
  return '{}'
end

--- 获取适配器当前使用的模型名称
---@param adapter table
---@return string|nil
function M.get_model_name(adapter)
  local model = adapter.schema and adapter.schema.model and adapter.schema.model.default
  if type(model) == 'function' then
    local ok, result = pcall(model, adapter)
    if ok then
      model = result
    else
      model = nil
    end
  end
  return model
end

--- 修复 completions endpoint 的消息 (result.messages)
--- 处理 tool_call arguments 串联和 Claude prefill 问题
---@param result table form_messages 的返回值
---@param model string|nil 当前模型名称
---@return table 修复后的结果
function M.fix_completions_messages(result, model)
  if not result or not result.messages or #result.messages == 0 then
    return result
  end

  -- 修复 1: 校验并修复所有消息中的 tool_call arguments
  for _, msg in ipairs(result.messages) do
    if msg.tool_calls then
      for _, tc in ipairs(msg.tool_calls) do
        if tc['function'] and tc['function'].arguments then
          tc['function'].arguments = M.fix_concatenated_arguments(tc['function'].arguments)
        end
      end
    end
  end

  -- 修复 2: Claude 模型通过 completions endpoint 的 prefill 限制
  -- Copilot API 代理层要求所有 assistant 消息都有 content 字段
  -- 即使有 tool_calls，content=nil 也会被视为 prefill 导致 400 错误
  if model and type(model) == 'string' and model:find('claude') then
    for _, msg in ipairs(result.messages) do
      if msg.role == 'assistant' and not msg.content then
        msg.content = ''
      end
    end
    local last = result.messages[#result.messages]
    if last and last.role ~= 'user' then
      table.insert(result.messages, { role = 'user', content = 'Continue.' })
    end
  end

  return result
end

--- 修复 responses endpoint 的消息 (result.input)
--- 处理 function_call arguments 串联问题
---@param result table build_messages 的返回值
---@return table 修复后的结果
function M.fix_responses_input(result)
  if not result or not result.input then
    return result
  end

  for _, item in ipairs(result.input) do
    -- responses endpoint 中工具调用的格式是 { type = "function_call", arguments = "..." }
    if item.type == 'function_call' and item.arguments then
      item.arguments = M.fix_concatenated_arguments(item.arguments)
    end
    -- 也检查嵌套的 function_call_output 中可能的格式异常
  end

  return result
end

--- 为 Copilot 适配器注入修复逻辑
--- 通过包装 form_messages handler，在消息发送前进行校验和修复
---@param adapter_module table Copilot 适配器的 module table
function M.patch_copilot_adapter(adapter_module)
  if not adapter_module or not adapter_module.handlers then
    return
  end

  -- 避免重复 patch
  if adapter_module._tool_fixes_patched then
    return
  end

  local original_form_messages = adapter_module.handlers.form_messages

  adapter_module.handlers.form_messages = function(self, messages)
    local result = original_form_messages(self, messages)
    local model = M.get_model_name(self)

    -- 根据返回结构判断使用的 endpoint
    if result and result.messages then
      -- completions endpoint (Claude, Gemini, GPT-4.1 等)
      result = M.fix_completions_messages(result, model)
    elseif result and result.input then
      -- responses endpoint (GPT-5, Codex-mini 等)
      result = M.fix_responses_input(result)
    end

    return result
  end

  adapter_module._tool_fixes_patched = true
end

--- 为 OpenAI 适配器注入修复逻辑（Zhipu、DeepSeek 等 OpenAI-compatible）
---@param adapter_module table OpenAI 适配器的 module table
function M.patch_openai_adapter(adapter_module)
  if not adapter_module or not adapter_module.handlers then
    return
  end

  if adapter_module._tool_fixes_patched then
    return
  end

  local original_form_messages = adapter_module.handlers.form_messages

  adapter_module.handlers.form_messages = function(self, messages)
    local result = original_form_messages(self, messages)
    local model = M.get_model_name(self)
    if result and result.messages then
      result = M.fix_completions_messages(result, model)
    end
    return result
  end

  adapter_module._tool_fixes_patched = true
end

--- 初始化所有修复
--- 在 codecompanion.setup() 之后调用
function M.setup()
  -- Patch Copilot 适配器 (覆盖 Claude, Gemini, GPT 系列通过 Copilot API 的调用)
  local ok_copilot, copilot_mod = pcall(require, 'codecompanion.adapters.http.copilot')
  if ok_copilot and copilot_mod then
    M.patch_copilot_adapter(copilot_mod)
  end

  -- Patch OpenAI 适配器 (覆盖 Zhipu, DeepSeek 等 OpenAI-compatible 的调用)
  local ok_openai, openai_mod = pcall(require, 'codecompanion.adapters.http.openai')
  if ok_openai and openai_mod then
    M.patch_openai_adapter(openai_mod)
  end

  local l = get_log()
  if l then l:debug('[ToolFixes] 工具调用修复已初始化') end
end

return M
