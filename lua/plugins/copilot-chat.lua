-- /root/.config/nvim/lua/plugins/copilot-chat.lua

-- 1. 定义读取架构文档的辅助函数
-- 这个函数是“安全”的：文件不存在时它只返回 nil，不会报错
local function read_instructions()
  local cwd = vim.fn.getcwd()
  local path = cwd .. "/.github/copilot-instructions.md"
  local f = io.open(path, "r")
  if f then
    local content = f:read("*a")
    f:close()
    return content
  end
  return nil
end

return {
  {
    "CopilotC-Nvim/CopilotChat.nvim",
    branch = "canary",
    dependencies = {
      {
        "zbirenbaum/copilot.lua",
        cmd = "Copilot",
        opts = {
          suggestion = { enabled = false }, -- 关闭自动补全干扰
          panel = { enabled = false },      -- 关闭面板干扰
        },
      },
      { "nvim-lua/plenary.nvim" },
      { "nvim-telescope/telescope.nvim" },
    },
    build = "make tiktoken",

    -- 将 opts 定义为函数，实现动态逻辑
    opts = function(_, opts)
      local chat = require("CopilotChat")
      local select = require("CopilotChat.select")

      -- ============================================================
      -- 核心逻辑：智能加载 System Prompt
      -- ============================================================
      local instructions = read_instructions()
      local default_prompt = opts.system_prompt or "You are a helpful AI assistant."

      if instructions then
        -- A. 如果找到了项目指令文件 (CI 工程)
        opts.system_prompt = default_prompt .. "\n\n" .. 
          "=== 🏰 PROJECT ARCHITECTURE CONTEXT ===\n" ..
          instructions .. 
          "\n=======================================\n"
        
        -- 可选：打印一条提示，让你知道当前项目生效了专属规则
        vim.notify("CopilotChat: 已激活项目专属架构指令 (.github found)", vim.log.levels.INFO)
      else
        -- B. 如果没找到 (普通工程)
        -- 保持原样，什么都不做，只使用默认 Prompt
        opts.system_prompt = default_prompt
      end

      -- ============================================================
      -- 通用配置 (所有工程生效)
      -- ============================================================
      opts.debug = false
      opts.show_help = "yes"
      
      -- 保留你习惯的 Prompt 分组
      opts.prompts = {
        -- Group A: 中文指令
        Explain = {
          prompt = "/COPILOT_EXPLAIN 请用中文详细解释选中代码的功能、逻辑和实现原理。",
        },
        Fix = {
          prompt = "/COPILOT_GENERATE 请用中文分析代码中的 Bug，并提供修复后的代码和中文说明。",
        },
        Optimize = {
          prompt = "/COPILOT_GENERATE 请用中文分析代码的性能或可读性问题，并给出优化建议。",
        },
        -- Group B: 英文指令 (文档/Commit/Tests)
        Docs = {
          prompt = "/COPILOT_GENERATE Please generate documentation comments for the selected code. The documentation must be in English.",
        },
        Tests = {
          prompt = "/COPILOT_GENERATE Please generate unit tests for the selected code. The tests and comments must be in English.",
        },
        Commit = {
          prompt = "> #git:staged\n\nWrite a commit message for the change with commitizen convention. Make sure the title has maximum 50 characters and message is wrapped at 72 characters. Wrap the whole message in code block with language gitcommit. Please write in English.",
        },
      }

      return opts
    end,

    -- ============================================================
    -- 快捷键配置
    -- ============================================================
    keys = {
      { "<leader>p", "", desc = "+Copilot Chat", mode = { "n", "v" } },
      
      -- 常用开关
      { "<leader>po", ":CopilotChatOpen<cr>", desc = "Open Chat" },
      { "<leader>pc", ":CopilotChatClose<cr>", desc = "Close Chat" },
      { "<leader>pt", ":CopilotChatToggle<cr>", desc = "Toggle Chat" },
      { "<leader>pr", ":CopilotChatReset<cr>", desc = "Reset Chat" },
      { "<leader>ps", ":CopilotChatStop<cr>", desc = "Stop Chat" },

      -- 【核心功能】智能提问 (<leader>pq)
      -- 无论在哪个工程，都能发送当前文件路径和内容
      {
        "<leader>pq",
        function()
          local chat = require("CopilotChat")
          local select = require("CopilotChat.select")
          
          chat.open({
            -- 直接使用标准的选择逻辑
            selection = function(source)
              return select.visual(source) or select.buffer(source)
            end,
            
            -- 【关键修改】开启 buffer 上下文，AI 自动知道当前文件和路径
            context = "buffer", 
          })
        end,
        desc = "Quick Chat (带文件路径)",
        mode = { "n", "v" },
      },
      -- ============================================================
      -- 【核心功能 A】随时保存 (<leader>pS)
      -- ============================================================
      {
        "<leader>pS",
        function()
          -- 使用 vim.input 获取文件名，然后调用源码中的 save 方法
          vim.ui.input({ prompt = "💾 Save Chat History As: " }, function(input)
            if input and input ~= "" then
              require("CopilotChat").save(input)
              vim.notify("Chat saved to " .. input, vim.log.levels.INFO)
            end
          end)
        end,
        desc = "Save Chat History",
        mode = "n",
      },
      -- ============================================================
      -- 【核心功能 B】随时加载 (<leader>pL)
      -- ============================================================
      {
        "<leader>pL",
        function()
          local chat = require("CopilotChat")
          
          -- 1. 确保 Telescope 可用
          local ok, builtin = pcall(require, "telescope.builtin")
          if not ok then
             local input = vim.fn.input("Load Chat Name: ")
             if input ~= "" then chat.load(input) end
             return
          end

          local actions = require("telescope.actions")
          local action_state = require("telescope.actions.state")
          local history_path = vim.fn.stdpath("data") .. "/copilotchat_history"

          if vim.fn.isdirectory(history_path) == 0 then
            vim.fn.mkdir(history_path, "p")
          end

          builtin.find_files({
            prompt_title = "📜 Load Chat History",
            cwd = history_path,
            attach_mappings = function(prompt_bufnr, map)
              actions.select_default:replace(function()
                actions.close(prompt_bufnr)
                local selection = action_state.get_selected_entry()
                
                if selection then
                    -- 【关键点 A】去掉文件后缀 (例如 "test.json" -> "test")
                    -- 防止 load 函数重复添加后缀导致找不到文件
                    local filename = selection[1]
                    local chat_name = vim.fn.fnamemodify(filename, ":r")
                    
                    print("正在加载: " .. chat_name .. " ...")
                    
                    -- 【关键点 B】执行加载
                    chat.load(chat_name)
                    
                    -- 【关键点 C】加载完必须手动 Open/Refresh 窗口！
                    -- 否则界面不会有任何变化
                    chat.open()
                end
              end)
              return true
            end,
          })
        end,
        desc = "Load Chat History (Telescope)",
        mode = "n",
      },

      -- 预设指令快捷键
      { "<leader>pe", ":CopilotChatExplain<cr>", desc = "Explain Code", mode = "v" },
      { "<leader>pf", ":CopilotChatFix<cr>", desc = "Fix Bug", mode = "v" },
      { "<leader>pm", ":CopilotChatOptimize<cr>", desc = "Optimize", mode = "v" },
      { "<leader>pd", ":CopilotChatDocs<cr>", desc = "Generate Docs", mode = "v" },
      { "<leader>pt", ":CopilotChatTests<cr>", desc = "Generate Tests", mode = "v" },
    },
  },
}
