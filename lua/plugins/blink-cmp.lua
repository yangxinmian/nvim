return {
  {
    "saghen/blink.cmp",
    -- 1. 添加兼容层依赖，这样 blink 才能读懂 copilot-chat 的源
    dependencies = { 
      "rafamadriz/friendly-snippets", 
      "saghen/blink.compat",
    },
    version = "*",
    opts = {
      -- 2. 配置 keymap (保留你截图里的原样配置)
      keymap = {
        preset = "default",
        ["<C-j>"] = { "select_next", "fallback" },
        ["<C-k>"] = { "select_prev", "fallback" },
        ["<CR>"] = { "accept", "fallback" },
        ["<Tab>"] = { "select_and_accept", "fallback" },
        completion = {
          -- 1. 【核心解决】关闭文档自动显示，防止大窗口遮挡输入框
          documentation = {
            auto_show = false, 
            auto_show_delay_ms = 500, -- 或者设置一个长延迟，比如 500ms
          },

          -- 2. 调整补全菜单的方向
          -- 如果你在底部聊天，让菜单向上弹出('n')，避免遮挡下方
          menu = {
            direction_priority = { 'n', 's' }, 
          },
          
          -- 3. 关闭 Ghost Text（幽灵文本）
          -- 在聊天窗口里，幽灵文本经常会和 file:// 路径重叠，显得很乱
          ghost_text = {
            enabled = false,
          },
        },
      },

      appearance = {
        use_nvim_cmp_as_default = true,
        nerd_font_variant = "mono",
      },

      -- 3. 【核心修复】配置 sources
      sources = {
        -- 将 'copilot_chat' 加入默认列表
        default = { "lsp", "path", "snippets", "buffer", "copilot_chat" },
        
        providers = {
          -- 定义 copilot_chat 如何工作
          copilot_chat = {
            name = "copilot_chat",
            module = "blink.compat.source", -- 使用兼容层加载
            score_offset = 100, -- 让它排在前面
            async = true,
          },
        },
      },
      
      -- 保持你原有的 cmdline 配置
      cmdline = {
        keymap = {
            ["<C-j>"] = { "select_next", "fallback" },
            ["<C-k>"] = { "select_prev", "fallback" },
            ["<Tab>"] = { "select_and_accept", "fallback" },
            ["<CR>"] = { "accept", "fallback" },
        }
      }
    },
  }
}
