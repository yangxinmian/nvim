return {
  "olimorris/codecompanion.nvim",
  branch = "main",
  dependencies = {
    "nvim-lua/plenary.nvim",
    "nvim-treesitter/nvim-treesitter",
    { "MeanderingProgrammer/render-markdown.nvim", ft = { "markdown", "codecompanion" } },
    "stevearc/dressing.nvim",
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
            default = "claude-opus-4.5", -- 你的默认模型
            -- 🔴【核心修复】使用 Map 结构并指定 endpoint="responses" 以激活工具
            choices = {
              ["claude-haiku-4.5"] = {
                opts = { can_use_tools = true, can_stream = true },
              },
              ["claude-3.5-sonnet"] = {
                opts = { can_use_tools = true, can_stream = true },
              },
              ["claude-opus-4.5"] = { -- 如果将来支持，预留位置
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
      -- 注册所有适配器
      adapters = {
        copilot = copilot_adapter,
        zhipu = zhipu_adapter,
        gemini = gemini_adapter,
        deepseek = deepseek_adapter,
        anthropic = anthropic_adapter,
      },
      
      -- 提示词模版的位置，默认当前的工作目录
      prompt_library = {
        markdown = {
          dirs = {
            -- 1. [动态] 智能识别的项目根目录 (即 .git 所在目录)
            get_project_root() .. "/.prompts",
          },
        },
      },
      -- 🔴【核心结构修正】strategies -> interactions
      interactions = {
        
        -- >>> Chat 模式配置 <<<
        chat = {
          adapter = copilot_adapter,
          system_prompt = get_chat_system_prompt,
          roles = { llm = "🤖 Copilot", user = "😎 Deveops 架构师" },
          
          keymaps = {
            send = { modes = { n = "<C-r>", i = "<C-s>" } },
            close = { modes = { n = "q" } },
            stop = { modes = { n = "<C-c>" } },
            options = { modes = { n = "ga" } },
            clear = { modes = { n = "<C-x>" } },
          },

          -- Slash Commands (放在 interactions.chat 下)
          slash_commands = {
            ["file"] = {
              keymaps = {
                modes = {
                  i = "<C-f>",
                  n = { "<C-f>", "gf" },
                },
              },
              opts ={ provider = "telescope" } 
            },
          },

          -- Tools 配置 (放在 interactions.chat 下)
          tools = {
            ["cmd_runner"] = { opts = { require_approval_before = true } },
            ["create_file"] = { opts = { require_approval_before = true } },
            ["insert_edit_into_file"] = { opts = { require_approval_before = true } },
            ["read_file"] = { opts = { require_approval_before = false } },
            ["delete_file"] = { opts = { require_approval_before = true } },
            ["file_search"] = { opts = { max_results = 20 } },
            ["grep_search"] = { opts = { max_files = 10, respect_gitignore = true } },
            ["get_changed_files"] = { opts = { max_lines = 500 } },
            ["list_code_usages"] = { opts = { require_approval_before = false } },
            ["memory"] = { opts = { require_approval_before = false } },
            ["fetch_webpage"] = { opts = { require_approval_before = true } },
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

        -- >>> Inline 模式配置 <<<
        inline = {
          adapter = copilot_adapter,
          keymaps = {
            accept_change = { modes = { n = "ga" } },
            reject_change = { modes = { n = "gr" } },
          },
        },
      },
      rules = {
        -- 1. 全局架构组 (将被自动加载)
        devops_arch = {
          description = "DevOps 架构总览 (始终加载)",
          enabled = function()
            return vim.fn.isdirectory(vim.fn.getcwd() .. "/docs/rules") == 1
          end,
          parser = "codecompanion", -- 🔴 小写！
          files = {
            "docs/rules/arch.md", -- 🔴 使用相对路径
          },
        },

        -- 2. 模块细分组 (使用嵌套 files 结构)
        devops_modules = {
          description = "DevOps 具体模块 (按需加载)",
          enabled = function()
            return vim.fn.isdirectory(vim.fn.getcwd() .. "/docs/rules") == 1
          end,
          parser = "codecompanion",
          -- 🔴 正确的嵌套结构：files 内使用 ["name"] = { description, files }
          files = {
            ["build"] = {
              description = "编译系统 (Build)",
              files = { "docs/rules/build.md" },
            },
            ["test"] = {
              description = "测试框架 (Test)",
              files = { "docs/rules/test.md" },
            },
            ["schedule"] = {
              description = "调度流水线 (Schedule)",
              files = { "docs/rules/schedule.md" },
            },
            ["data"] = {
              description = "数据与制品 (Data/Artifact)",
              files = { "docs/rules/data.md" },
            },
          },
        },

        opts = {
          chat = {
            enabled = true,
            -- 🔴 autoload 应返回字符串，不是数组
            autoload = function()
              local rules_path = vim.fn.getcwd() .. "/docs/rules"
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
          show_settings = true,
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
