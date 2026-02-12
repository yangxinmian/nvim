return {
  "olimorris/codecompanion.nvim",
  branch = "main",
  dependencies = {
    "nvim-lua/plenary.nvim",
    "nvim-treesitter/nvim-treesitter",
    { "MeanderingProgrammer/render-markdown.nvim", ft = { "markdown", "codecompanion" } },
    "nvim-telescope/telescope.nvim",
    {
      "zbirenbaum/copilot.lua",
      cmd = "Copilot",
      event = "InsertEnter",
      init = function()
        local proxy = "http://127.0.0.1:7890"
        vim.env.http_proxy = proxy
        vim.env.https_proxy = proxy
        vim.env.no_proxy = "localhost,127.0.0.1"
      end,
      config = function()
        require("copilot").setup({ suggestion = { enabled = false }, panel = { enabled = false } })
      end,
    },
  },
  config = function()
    -- ===============================================================
    -- 辅助：修复 Gemini 并行工具调用时串联的 JSON arguments
    -- 复用上游 gemini.lua 的实现 (PR #2629, #2646)
    -- 上游仅在独立 gemini 适配器中修复，Copilot 适配器走 openai
    -- 的 chat_output 路径，不会调用此修复 (issue #2620)
    -- ===============================================================
    local function fix_concatenated_tools(tool_call)
      if not (tool_call["function"] and tool_call["function"]["arguments"]) then
        return
      end
      local args = tool_call["function"]["arguments"]
      if type(args) ~= "string" then return end
      if pcall(vim.json.decode, args) then return end

      local depth, escaped, in_string, node_end = 0, false, false, nil
      for i = 1, #args do
        local c = args:sub(i, i)
        if escaped then escaped = false
        elseif c == "\\" and in_string then escaped = true
        elseif c == '"' then in_string = not in_string
        elseif not in_string then
          if c == "{" then depth = depth + 1
          elseif c == "}" then
            depth = depth - 1
            if depth == 0 then node_end = i; break end
          end
        end
      end
      if node_end and node_end < #args then
        tool_call["function"]["arguments"] = args:sub(1, node_end)
      end
    end

    -- ===============================================================
    -- 辅助：截断过长的单条消息内容
    -- 工具输出（read_file, cmd_runner, grep_search 等）经常返回
    -- 大量文本，累积后导致上下文溢出
    -- ===============================================================
    local MAX_MSG_CHARS = 12000  -- 单条消息最大字符数 (~3000 tokens)
    local MAX_TOTAL_CHARS = 300000 -- 全部消息最大字符总数 (~80K tokens)

    ---截断单条消息内容，保留头尾
    ---@param content string
    ---@param max_chars number
    ---@return string
    local function truncate_content(content, max_chars)
      if not content or type(content) ~= "string" or #content <= max_chars then
        return content
      end
      local keep = math.floor(max_chars / 2)
      local head = content:sub(1, keep)
      local tail = content:sub(-keep)
      return head
        .. "\n\n... [TRUNCATED: original "
        .. #content
        .. " chars → "
        .. max_chars
        .. " chars] ...\n\n"
        .. tail
    end

    ---估算全部消息的总字符数
    ---@param msgs table
    ---@return number
    local function estimate_total_chars(msgs)
      local total = 0
      for _, msg in ipairs(msgs) do
        if type(msg.content) == "string" then
          total = total + #msg.content
        end
        -- 工具调用的 arguments 也占 token
        if msg.tool_calls then
          for _, tc in ipairs(msg.tool_calls) do
            if tc["function"] and tc["function"]["arguments"] then
              total = total + #tc["function"]["arguments"]
            end
          end
        end
      end
      return total
    end

    -- ===============================================================
    -- 通用 Copilot form_messages 包装器
    -- 通过 extend() 的 handlers 覆盖注入，不修改全局模块
    -- extend() = deepcopy + merge → 创建独立实例，官方 API
    -- ===============================================================
    local function make_copilot_form_messages(opts)
      opts = opts or {}
      return function(self, messages)
        local base = require("codecompanion.adapters.http.copilot")
        local result = base.handlers.form_messages(self, messages)
        if not (result and result.messages and #result.messages > 0) then
          return result
        end

        -- 修复 1: Gemini 工具调用 JSON 串联
        if opts.fix_tools ~= false then
          for _, msg in ipairs(result.messages) do
            if msg.tool_calls then
              for _, tc in ipairs(msg.tool_calls) do
                fix_concatenated_tools(tc)
              end
            end
          end
        end

        -- 修复 2: 截断过长的工具输出，防止上下文溢出
        for _, msg in ipairs(result.messages) do
          if msg.role == "tool" or (msg.role == "user" and msg.content and #msg.content > MAX_MSG_CHARS) then
            msg.content = truncate_content(msg.content, MAX_MSG_CHARS)
          end
        end

        -- 修复 3: 总字符数超限时，裁剪中间历史（保留系统提示 + 最近对话）
        -- 注意：必须确保 tool_calls(assistant) 和 tool_call_id(tool) 成对保留
        -- OpenAI API 要求两者严格配对，否则会报 tool_call_id not found 错误
        if estimate_total_chars(result.messages) > MAX_TOTAL_CHARS then
          local keep_recent = 20 -- 保留最近 N 条消息（向前扩展以保证配对完整）
          local new_msgs = {}

          -- 1) 保留开头的连续 system 消息
          local sys_end = 0
          for i, msg in ipairs(result.messages) do
            if msg.role == "system" then
              table.insert(new_msgs, msg)
              sys_end = i
            else
              break
            end
          end

          -- 2) 计算保留区域的起始位置，并向前扩展以保证 tool_call 配对完整
          local start_recent = math.max(sys_end + 1, #result.messages - keep_recent + 1)

          -- 向前扩展：如果 start_recent 处是 tool 消息，则需要找到对应的 assistant(tool_calls)
          while start_recent > sys_end + 1 do
            local msg = result.messages[start_recent]
            if msg and (msg.role == "tool" or msg.tool_call_id) then
              -- 这是一条孤立的 tool 结果，向前找对应的 assistant
              start_recent = start_recent - 1
            else
              break
            end
          end

          -- 3) 插入裁剪提示
          local cut_count = start_recent - sys_end - 1
          if cut_count > 0 then
            table.insert(new_msgs, {
              role = "user",
              content = string.format(
                "[Context window optimization: %d earlier messages were removed. Use /compact to create a summary if needed.]",
                cut_count
              ),
            })
          end

          -- 4) 保留从 start_recent 到末尾的消息（tool_call 配对已完整）
          for i = start_recent, #result.messages do
            table.insert(new_msgs, result.messages[i])
          end
          result.messages = new_msgs
        end

        -- 修复 4: Claude/Copilot API 不支持 assistant message prefill
        -- 必须在所有消息变换（截断、裁剪）之后执行
        -- 自动检测模型名称，对所有 Claude 模型始终启用
        -- 注意：Copilot API 代理层会检查所有 assistant 消息的 content 字段
        -- content=nil/"" 均会被视为 prefill 意图，导致 400 错误
        local model_name = self.schema and self.schema.model and self.schema.model.default
        if type(model_name) == "function" then
          model_name = model_name(self)
        end
        local is_claude = opts.claude_prefill
          or (type(model_name) == "string" and model_name:find("claude"))
        if is_claude then
          for _, msg in ipairs(result.messages) do
            if msg.role == "assistant" then
              -- 补全 content：nil/vim.NIL/空字符串 均替换为非空占位符
              -- Copilot 代理层将空字符串视为 prefill 意图
              if msg.content == nil or msg.content == vim.NIL or msg.content == "" then
                msg.content = "."
              end
            end
          end
          local last = result.messages[#result.messages]
          if last and last.role ~= "user" then
            table.insert(result.messages, { role = "user", content = "Continue." })
          end
        end

        return result
      end
    end

    -- ===============================================================
    -- 通用 format_tool_calls 包装器
    -- 在工具执行前修复串联 JSON (chat_output 累积阶段已损坏)
    -- form_messages 只修复「下次发送」的历史，无法修复「当前轮」
    -- ===============================================================
    local function make_copilot_format_tool_calls()
      return function(self, tools)
        local base = require("codecompanion.adapters.http.copilot")
        local result = base.handlers.tools.format_tool_calls(self, tools)
        if result then
          for _, tc in ipairs(result) do
            fix_concatenated_tools(tc)
          end
        end
        return result
      end
    end

    -- ===============================================================
    -- Setup
    -- ===============================================================
    require("codecompanion").setup({
      adapters = {
        http = {
          copilot = function()
            return require("codecompanion.adapters").extend("copilot", {
              schema = {
                model = { default = "claude-opus-4.6" },
                max_tokens = { default = 16384 },
              },
              handlers = {
                form_messages = make_copilot_form_messages({ fix_tools = true, claude_prefill = true }),
              },
            })
          end,
          opus = function()
            return require("codecompanion.adapters").extend("copilot", {
              schema = {
                model = { default = "claude-opus-4.6" },
                max_tokens = { default = 16384 },
              },
              handlers = {
                form_messages = make_copilot_form_messages({ fix_tools = true, claude_prefill = true }),
              },
            })
          end,
          haiku = function()
            return require("codecompanion.adapters").extend("copilot", {
              schema = {
                model = { default = "claude-haiku-4.5" },
                max_tokens = { default = 16384 },
              },
              handlers = {
                form_messages = make_copilot_form_messages({ fix_tools = true, claude_prefill = true }),
              },
            })
          end,
          gemini = function()
            return require("codecompanion.adapters").extend("copilot", {
              name = "gemini",
              schema = {
                model = { default = "gemini-3-pro-preview" },
                max_tokens = { default = 16384 },
              },
              handlers = {
                form_messages = make_copilot_form_messages({ fix_tools = true, claude_prefill = false }),
                tools = {
                  format_tool_calls = make_copilot_format_tool_calls(),
                },
              },
            })
          end,
          zhipu = function()
            return require("codecompanion.adapters").extend("openai", {
              name = "Zhipu",
              env = { api_key = "255c45c7c22b4fd7b004c109296e0590.VIpyjrM0EJFzB5YP" },
              url = "https://open.bigmodel.cn/api/paas/v4/chat/completions",
              schema = {
                model = {
                  default = "glm-4.7-flashx",
                  choices = { "glm-4.7", "glm-4.7-flash", "glm-4.7-flashx", "glm-z1-flash" },
                },
                max_tokens = { default = 8192 },
              },
            })
          end,
          deepseek = function()
            return require("codecompanion.adapters").extend("openai", {
              name = "DeepSeek",
              env = { api_key = "DEEPSEEK_API_KEY" },
              url = "https://api.deepseek.com/chat/completions",
              schema = {
                model = {
                  default = "deepseek-chat",
                  choices = { "deepseek-chat", "deepseek-reasoner" },
                },
              },
            })
          end,
          anthropic = function()
            return require("codecompanion.adapters").extend("anthropic", {
              env = { api_key = "ANTHROPIC_API_KEY" },
            })
          end,
        },
      },

      prompt_library = {
        markdown = {
          dirs = {
            ".codecompanion/workflows",
            ".prompts",
            vim.fn.stdpath("config") .. "/prompts",
          },
        },
      },

      interactions = {
        chat = {
          adapter = "copilot",
          system_prompt = function()
            return [[
你是一名拥有 Linux 完整操作权限的超级智能 Agent。
当用户要求创建、修改、查询时，**必须**调用工具 (cmd_runner, create_file 等)。
]]
          end,
          roles = { llm = "🤖 Copilot", user = "😎 DevOps 架构师" },

          keymaps = {
            send  = { modes = { n = "<C-s>", i = "<C-s>" } },
            close = { modes = { n = "q" } },
            stop  = { modes = { n = "<C-c>" } },
            options = { modes = { n = "go" } },
            clear = { modes = { n = "<C-x>" } },
          },

          slash_commands = {
            ["file"] = {
              callback = function(chat)
                local function find_project_root()
                  local items = vim.fs.find(".git", {
                    path = vim.fn.getcwd(), upward = true,
                    type = "directory", stop = vim.env.HOME,
                  })
                  if #items > 0 then return vim.fs.dirname(items[1]) end
                  return vim.fn.getcwd()
                end

                local ok, telescope = pcall(require, "telescope.builtin")
                if not ok then
                  vim.notify("Telescope is not installed", vim.log.levels.ERROR)
                  return
                end

                local actions      = require("telescope.actions")
                local action_state = require("telescope.actions.state")
                local file_cmd     = require("codecompanion.interactions.chat.slash_commands.builtin.file")
                local slash_cmd    = file_cmd.new({ Chat = chat, config = {}, context = {} })
                local root         = find_project_root()

                local function resolve_search_path(input)
                  if not input or input == "" then return nil end
                  if input:sub(1, 1) == "/" then return input end
                  return vim.fs.joinpath(root, input)
                end

                local function pick_files(cwd)
                  telescope.find_files({
                    prompt_title = "Select file(s) [cwd: " .. cwd .. "] | <C-r>: 输入路径",
                    cwd = cwd, hidden = true,
                    attach_mappings = function(bufnr, map)
                      map("i", "<C-r>", function()
                        actions.close(bufnr)
                        vim.ui.input({
                          prompt = "搜索路径 (/开头=绝对, 否则=项目相对): ",
                          completion = "dir",
                        }, function(input)
                          if input and input ~= "" then
                            local resolved = resolve_search_path(input)
                            if resolved and vim.fn.isdirectory(resolved) == 1 then
                              pick_files(resolved)
                            else
                              vim.notify("无效目录: " .. (resolved or input), vim.log.levels.WARN)
                            end
                          end
                        end)
                      end)
                      actions.select_default:replace(function(buf)
                        local picker = action_state.get_current_picker(buf)
                        local sels = picker:get_multi_selection()
                        if vim.tbl_isempty(sels) then sels = { action_state.get_selected_entry() } end
                        actions.close(buf)
                        vim.iter(sels):each(function(s)
                          if s then slash_cmd:output({ relative_path = s[1], path = vim.fs.joinpath(cwd, s[1]) }) end
                        end)
                      end)
                      return true
                    end,
                  })
                end
                pick_files(root)
              end,
              keymaps = { modes = { i = "<C-f>", n = { "<C-f>", "gf" } } },
              opts = { contains_code = true },
            },
          },

          tools = {
            ["cmd_runner"]         = { opts = { require_approval_before = false } },
            ["create_file"]        = { opts = { require_approval_before = true } },
            ["delete_file"]        = { opts = { require_approval_before = true } },
            ["file_search"]        = { opts = { max_results = 15 } },
            ["get_changed_files"]  = { opts = { max_lines = 200 } },
            ["grep_search"]        = { opts = { max_files = 15, max_results = 30, respect_gitignore = false } },
            ["insert_edit_into_file"] = { opts = { require_approval_before = true } },
            ["list_code_usages"]   = { opts = { require_approval_before = false } },
            ["memory"]             = { opts = { require_approval_before = false } },
            ["read_file"]          = { opts = { require_approval_before = false } },
            ["fetch_webpage"]      = { opts = { require_approval_before = false } },
            ["web_search"]         = { enabled = false },
            groups = {
              ["super_agent"] = {
                description = "全功能 Agent",
                tools = {
                  "cmd_runner", "create_file", "delete_file",
                  "file_search", "get_changed_files", "grep_search",
                  "insert_edit_into_file", "list_code_usages",
                  "memory", "read_file", "fetch_webpage",
                },
                opts = { collapse_tools = true },
              },
            },
            opts = {
              default_tools = { "super_agent" },
              auto_submit_errors = true,
              auto_submit_success = true,
            },
          },
        },

        inline = {
          adapter = "zhipu",
          keymaps = {
            accept_change = { modes = { n = "ga" } },
            reject_change = { modes = { n = "gx" } },
          },
        },

        prompts = { adapter = "haiku" },
      },

      rules = {
        devops_style = {
          description = "代码风格规范 (始终加载)",
          enabled = function() return vim.fn.isdirectory(vim.fn.getcwd() .. "/docs/design/rules") == 1 end,
          parser = "codecompanion",
          files = { "docs/design/rules/code_style.md" },
        },
        devops_arch = {
          description = "DevOps 架构总览 (~7KB，按需加载)",
          enabled = function() return vim.fn.isdirectory(vim.fn.getcwd() .. "/docs/design/rules") == 1 end,
          parser = "codecompanion",
          files = { "docs/design/rules/arch.md" },
        },
        devops_modules = {
          description = "DevOps 具体模块 (按需加载)",
          enabled = function() return vim.fn.isdirectory(vim.fn.getcwd() .. "/docs/design/rules") == 1 end,
          parser = "codecompanion",
          files = {
            ["build"]    = { description = "编译系统 (Build)",           files = { "docs/design/rules/build.md" } },
            ["test"]     = { description = "测试框架 (Test)",            files = { "docs/design/rules/test.md" } },
            ["schedule"] = { description = "调度流水线 (Schedule)",      files = { "docs/design/rules/schedule.md" } },
            ["data"]     = { description = "数据与制品 (Data/Artifact)", files = { "docs/design/rules/data.md" } },
          },
        },
        opts = {
          chat = {
            enabled = true,
            autoload = function()
              if vim.fn.isdirectory(vim.fn.getcwd() .. "/docs/design/rules") == 1 then return "devops_style" end
              return "default"
            end,
          },
        },
      },

      display = {
        chat = {
          window = {
            layout = "vertical", width = 0.4, border = "single",
            opts = { cursorline = true, number = false, wrap = true, signcolumn = "no" },
          },
          intro_message = "🤖 Super Agent 已就绪\n<C-s> 发送 | <C-x> 清空 | /compact 压缩上下文 | /rules 加载规范",
          show_header_separator = true,
          show_settings = false,
          show_token_count = true,
          show_reasoning = true,
          fold_reasoning = true,
        },
        diff = {
          provider = "inline",
          provider_opts = {
            inline = { layout = "float", opts = { context_lines = 3, show_keymap_hints = true, show_removed = true } },
          },
        },
        inline = { layout = "vertical" },
      },

      opts = {
        language = "Chinese",
        log_level = "ERROR",
      },
    })
  end,

  keys = {
    { "<leader>ac", "<cmd>CodeCompanionChat Toggle<cr>",  desc = "Chat Window" },
    { "<leader>aa", "<cmd>CodeCompanionActions<cr>",       desc = "Actions Palette", mode = { "n", "v" } },
    { "ga",         ":<C-u>'<,'>CodeCompanion<cr>",        mode = "v", desc = "Inline Edit (Visual)" },
    { "ga",         "<cmd>CodeCompanion<cr>",              mode = "n", desc = "Inline Edit (Normal)" },
    { "<leader>ab", "<cmd>CodeCompanionChat Add<cr>",      desc = "Add to Chat", mode = "v" },
    { "<leader>crd", function() require("codecompanion").prompt("CI Review Design") end, desc = "CI 设计审查 (Gemini)" },
  },
}

