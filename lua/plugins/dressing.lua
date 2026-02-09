return {
  "stevearc/dressing.nvim",
  lazy = false, -- 立即加载，确保 vim.ui.select 被覆盖
  opts = {
    select = {
      -- 优先使用 builtin，它的按键映射更可控
      backend = { "builtin", "telescope", "fzf", "nui" },
      builtin = {
        -- 窗口显示设置
        relative = "editor",
        border = "rounded",
        -- 确保回车键可以确认选择
        mappings = {
          ["<CR>"] = "confirm",
          ["<C-y>"] = "confirm",
          ["<Esc>"] = "close",
          ["q"] = "close",
          ["j"] = "move_next",
          ["k"] = "move_prev",
        },
      },
    },
    input = {
      enabled = true,
      border = "rounded",
      mappings = {
        n = {
          ["<Esc>"] = "Close",
          ["<CR>"] = "Confirm",
        },
        i = {
          ["<C-c>"] = "Close",
          ["<CR>"] = "Confirm",
          ["<C-y>"] = "Confirm",
        },
      },
    },
  },
}
