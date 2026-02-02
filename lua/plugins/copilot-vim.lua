return {
  {
    "github/copilot.vim",
    lazy = false, -- 官方插件建议直接启动，避免不加载的问题
    config = function()
      -- 1. 禁用 Copilot 默认的 Tab 映射
      -- 这是最关键的一步！因为我们要自己控制 Tab 键，防止它和 Blink 打架
      vim.g.copilot_no_tab_map = true

      -- 2. 自定义 Tab 键逻辑
      -- 解释：将 Insert 模式下的 <Tab> 映射为 Copilot 的接受函数
      -- 原理：
      --   当 Blink 菜单弹出时，Blink 会拦截 Tab 键做“确认”。
      --   当 Blink 菜单没出时，Blink 会执行 "fallback"（放行），
      --   此时按键就会落到下面这个映射上，触发 Copilot 接受。
      vim.keymap.set("i", "<Tab>", 'copilot#Accept("\\t")', {
        expr = true,
        replace_keycodes = false,
      })

      -- 3. 防止 Copilot 抢占 Enter 回车键 (可选，保持默认即可)
      -- vim.g.copilot_no_enter_map = true 

      -- 4. 备用快捷键 (为了保险起见)
      -- 如果 Tab 键偶尔失灵，你可以用 Ctrl + l (小写L) 来强制接受建议
      vim.keymap.set("i", "<C-l>", 'copilot#Accept("")', {
        expr = true,
        replace_keycodes = false,
      })
    end,
  },
}
