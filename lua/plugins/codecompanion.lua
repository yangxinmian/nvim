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

    -- =================================================================
    -- 辅助函数：查找 .git 所在的根目录
    -- =================================================================
    local function get_project_root()
      -- 从当前工作目录开始，向上查找 .git 文件夹
      local items = vim.fs.find(".git", {
        path = vim.fn.getcwd(),
        upward = true,
        type = "directory",
        stop = vim.env.HOME, -- 防止一直扫描到根目录
      })
      
      -- 如果找到了，返回 .git 所在的父目录
      if #items > 0 then
        return vim.fs.dirname(items[1])
      end
      
      -- 如果没找到（非 Git 项目），回退到默认的当前目录
      return vim.fn.getcwd()
    end

    -- [A] 智谱 AI (Zhipu)
    local function zhipu_adapter()
      return require("codecompanion.adapters").extend("openai", {
        name = "Zhipu",
        env = {
          -- 你的 API Key
          api_key = "255c45c7c22b4fd7b004c109296e0590.VIpyjrM0EJFzB5YP",
        },
        -- Main 分支的 OpenAI 适配器非常灵活，直接填完整 URL 即可
        url = "https://open.bigmodel.cn/api/paas/v4/chat/completions",
        schema = {
          model = {
            default = "glm-4.7-flashx",
            choices = { "glm-4.7", "glm-4.7-flash", "glm-4.7-flashx", "glm-z1-flash" },
          },
          -- 防止长回复截断
          max_tokens = { default = 8192 },
        },
      })
    end

    -- [B] Copilot (关键修复版：支持 Tools)
    local function copilot_adapter()
      return require("codecompanion.adapters").extend("copilot", {
        name = "Copilot",
        schema = {
          model = {
            default = "claude-opus-4.6", -- 你的默认模型
            -- 🔴【核心修复】使用 Map 结构并指定 endpoint="responses" 以激活工具
            choices = {
              ["claude-haiku-4.5"] = {
                opts = { can_use_tools = true, can_stream = true },
              },
              ["claude-3.5-sonnet"] = {
                opts = { can_use_tools = true, can_stream = true },
              },
              ["claude-opus-4.6"] = { -- 如果将来支持，预留位置
                opts = { can_use_tools = true, can_stream = true },
              },
              ["gpt-4o"] = {
                opts = { can_use_tools = true, can_stream = true },
              },
            },
          },
        },
      })
    end

    -- [C] Google Gemini
    local function gemini_adapter()
      return require("codecompanion.adapters").extend("gemini", {
        env = {
          api_key = "GEMINI_API_KEY", -- 请确保环境变量已设置
        },
        schema = {
          model = {
            default = "gemini-2.0-flash-exp",
            choices = { "gemini-2.0-flash-exp", "gemini-1.5-pro" },
          },
        },
      })
    end

    -- [D] DeepSeek
    local function deepseek_adapter()
      return require("codecompanion.adapters").extend("openai", {
        name = "DeepSeek",
        env = {
          api_key = "DEEPSEEK_API_KEY",
        },
        url = "https://api.deepseek.com/chat/completions",
        schema = {
          model = {
            default = "deepseek-chat",
            choices = { "deepseek-chat", "deepseek-reasoner" },
          },
        },
      })
    end

    -- [E] Anthropic Claude
    local function anthropic_adapter()
      return require("codecompanion.adapters").extend("anthropic", {
        env = {
          api_key = "ANTHROPIC_API_KEY",
        },
      })
    end

    -- [3] 系统提示词
    local function get_chat_system_prompt()
      return [[
你是一名拥有 Linux 完整操作权限的超级智能 Agent。
当用户要求创建、修改、查询时，**必须**调用工具 (cmd_runner, create_file 等)。
禁止仅用文字回复。
]]
    end

    -- =================================================================
    -- [4] 主 Setup 配置
    -- =================================================================
    require("codecompanion").setup({
      -- 注册所有适配器 (新版本需要放在 adapters.http 下)
      adapters = {
        http = {
          -- 多智能体工作流适配器别名 (基于 copilot)
          opus = function()
            return require("codecompanion.adapters").extend("copilot", {
              schema = {
                model = {
                  default = "claude-opus-4.6",
                  choices = {
                    ["claude-opus-4.6"] = { opts = { can_use_tools = true, can_stream = true } },
                  },
                },
              },
            })
          end,
          haiku = function()
            return require("codecompanion.adapters").extend("copilot", {
              schema = {
                model = {
                  default = "claude-haiku-4.5",
                  choices = {
                    ["claude-haiku-4.5"] = { opts = { can_use_tools = true, can_stream = true } },
                  },
                },
              },
            })
          end,
          copilot = copilot_adapter,
          zhipu = zhipu_adapter,
          gemini = gemini_adapter,
          deepseek = deepseek_adapter,
          anthropic = anthropic_adapter,
        },
      },
      
      -- 提示词模版的位置
      prompt_library = {
        markdown = {
          dirs = {
            -- 项目级工作流 (按项目根目录解析)
            ".codecompanion/workflows",
            -- 旧路径兼容
            ".prompts",
            -- 全局 prompts 目录
            vim.fn.stdpath("config") .. "/prompts",
          },
        },
      },
      -- 🔴【核心结构修正】strategies -> interactions
      interactions = {
        
        -- >>> Chat 模式配置 <<<
        chat = {
          adapter = "copilot",
          system_prompt = get_chat_system_prompt,
          roles = { llm = "🤖 Copilot", user = "😎 Deveops 架构师" },
          
            keymaps = {
            send = { modes = { n = "<C-s>", i = "<C-s>" } },
            close = { modes = { n = "q" } },
            stop = { modes = { n = "<C-c>" } },
            options = { modes = { n = "go" } },
            clear = { modes = { n = "<C-x>" } },
          },

          -- Slash Commands (放在 interactions.chat 下)
          slash_commands = {
          ["file"] = {
              callback = function(chat)
                -- 查找 Git 项目根目录
                local function find_project_root()
                  local items = vim.fs.find(".git", {
                    path = vim.fn.getcwd(),
                    upward = true,
                    type = "directory",
                    stop = vim.env.HOME,
                  })
                  if #items > 0 then
                    return vim.fs.dirname(items[1])
                  end
                  return vim.fn.getcwd()
                end

                local ok, telescope = pcall(require, "telescope.builtin")
                if not ok then
                  vim.notify("Telescope is not installed", vim.log.levels.ERROR)
                  return
                end

                local actions = require("telescope.actions")
                local action_state = require("telescope.actions.state")
                local file_cmd = require("codecompanion.interactions.chat.slash_commands.builtin.file")
                local slash_cmd = file_cmd.new({ Chat = chat, config = {}, context = {} })

                local root = find_project_root()

                -- 解析用户输入的路径：
                --   以 / 开头 → 绝对路径搜索
                --   否则 → 在项目根目录下搜索
                local function resolve_search_path(input)
                  if not input or input == "" then
                    return nil
                  end
                  if input:sub(1, 1) == "/" then
                    -- 绝对路径模式
                    return input
                  else
                    -- 相对于项目根目录
                    return vim.fs.joinpath(root, input)
                  end
                end

                -- 定义 Telescope pick 函数，支持传入自定义 cwd
                local function pick_files(cwd)
                  telescope.find_files({
                    prompt_title = "Select file(s) [cwd: " .. cwd .. "] | <C-r>: 输入路径",
                    cwd = cwd,
                    hidden = true,
                    attach_mappings = function(bufnr, map)
                      -- <C-r>: 切换到输入自定义路径模式
                      map("i", "<C-r>", function()
                        actions.close(bufnr)
                        vim.ui.input({
                          prompt = "搜索路径 (/开头=绝对路径, 否则=项目相对路径): ",
                          default = "",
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

                      -- 替换默认选择行为
                      actions.select_default:replace(function(buf)
                        local picker = action_state.get_current_picker(buf)
                        local selections = picker:get_multi_selection()
                        if vim.tbl_isempty(selections) then
                          selections = { action_state.get_selected_entry() }
                        end
                        actions.close(buf)
                        vim.iter(selections):each(function(selection)
                          if selection then
                            slash_cmd:output({
                              relative_path = selection[1],
                              path = vim.fs.joinpath(cwd, selection[1]),
                            })
                          end
                        end)
                      end)
                      return true
                    end,
                  })
                end

                pick_files(root)
              end,
              keymaps = {
                modes = {
                  i = "<C-f>",
                  n = { "<C-f>", "gf" },
                },
              },
              opts = { contains_code = true },
            },
          },

          -- Tools 配置 (放在 interactions.chat 下)
          tools = {
            ["cmd_runner"] = { opts = { require_approval_before = false } },
            ["create_file"] = { opts = { require_approval_before = true } },
            ["insert_edit_into_file"] = { opts = { require_approval_before = true } },
            ["read_file"] = { opts = { require_approval_before = false } },
            ["delete_file"] = { opts = { require_approval_before = true } },
            ["file_search"] = { opts = { max_results = 30 } },
            ["grep_search"] = { opts = { max_files = 20, respect_gitignore = false } },
            ["get_changed_files"] = { opts = { max_lines = 500 } },
            ["list_code_usages"] = { opts = { require_approval_before = false } },
            ["memory"] = { opts = { require_approval_before = false } },
            ["fetch_webpage"] = { opts = { require_approval_before = false } },
            ["web_search"] = { enabled = false },

            groups = {
              ["super_agent"] = {
                description = "全功能 Agent",
                tools = {
                  "cmd_runner", "create_file", "read_file", 
                  "insert_edit_into_file", "delete_file", 
                  "file_search", "grep_search", "get_changed_files", 
                  "list_code_usages", "memory", "fetch_webpage"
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

-- >>> Inline 模式配置 (使用智谱模型) <<<
        inline = {
          adapter = "zhipu",
          keymaps = {
            accept_change = { modes = { n = "ga" } },
            reject_change = { modes = { n = "gx" } },
          },
        },

        -- >>> Prompts 模式配置 (使用较小模型) <<<
        prompts = {
          adapter = "haiku",  -- 使用已注册的适配器名称
        },
      },
      rules = {
        -- 1. 全局架构组 (将被自动加载)
        devops_arch = {
          description = "DevOps 架构总览 (始终加载)",
          enabled = function()
            return vim.fn.isdirectory(vim.fn.getcwd() .. "/docs/design/rules") == 1
          end,
          parser = "codecompanion", -- 🔴 小写！
          files = {
            "docs/design/rules/arch.md", -- 🔴 使用相对路径
            "docs/design/rules/code_style.md", -- 代码风格规范
          },
        },

        -- 2. 模块细分组 (使用嵌套 files 结构)
        devops_modules = {
          description = "DevOps 具体模块 (按需加载)",
          enabled = function()
            return vim.fn.isdirectory(vim.fn.getcwd() .. "/docs/design/rules") == 1
          end,
          parser = "codecompanion",
          -- 🔴 正确的嵌套结构：files 内使用 ["name"] = { description, files }
          files = {
            ["build"] = {
              description = "编译系统 (Build)",
              files = { "docs/design/rules/build.md" },
            },
            ["test"] = {
              description = "测试框架 (Test)",
              files = { "docs/design/rules/test.md" },
            },
            ["schedule"] = {
              description = "调度流水线 (Schedule)",
              files = { "docs/design/rules/schedule.md" },
            },
            ["data"] = {
              description = "数据与制品 (Data/Artifact)",
              files = { "docs/design/rules/data.md" },
            },
          },
        },

        opts = {
          chat = {
            enabled = true,
            -- 🔴 autoload 应返回字符串，不是数组
            autoload = function()
              local rules_path = vim.fn.getcwd() .. "/docs/design/rules"
              if vim.fn.isdirectory(rules_path) == 1 then
                return "devops_arch" -- 返回字符串
              end
              return "default"
            end,
          },
        },
      },
      -- 外观配置
      display = {
        chat = {
          window = { layout = "vertical", width = 0.4, border = "single", opts = { cursorline = true, number = false, wrap = true, signcolumn = "no" } },
          intro_message = "🤖 Super Agent 已就绪\n快捷键: <C-s>发送 | gs保存 | gl加载",
          show_header_separator = true,
          show_settings = false,
          -- 👇【新增】思考/推理字段配置
          show_reasoning = true,  -- 开启：在生成过程中显示 "Thinking..." 思考块
          fold_reasoning = true,  -- 开启：思考结束后自动折叠（只显示结果，点击可展开）
        },
        diff = {
          provider = "inline",
          provider_opts = { inline = { layout = "float", opts = { context_lines = 3, show_keymap_hints = true, show_removed = true } } },
        },
        inline = {
          layout = "vertical", -- 选项: vertical|horizontal|buffer
        },
      },

      opts = {
        language = "Chinese",
        log_level = "ERROR",
      },
    })
  end,
  keys = {
    { "<leader>ac", "<cmd>CodeCompanionChat Toggle<cr>", desc = "Chat Window" },
    { "<leader>aa", "<cmd>CodeCompanionActions<cr>", desc = "Actions Palette", mode = { "n", "v" } },
    { "ga", ":<C-u>'<,'>CodeCompanion<cr>", mode = "v", desc = "Inline Edit (Visual)" },
    { "ga", "<cmd>CodeCompanion<cr>", mode = "n", desc = "Inline Edit (Normal)" },
    { "<leader>ab", "<cmd>CodeCompanionChat Add<cr>", desc = "Add to Chat", mode = "v" },
  },
}
