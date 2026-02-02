return {
  -- 1. 针对 Snacks：取消它对 <leader>e 的占用
  {
    "folke/snacks.nvim",
    keys = {
      -- 将对应的快捷键设置为 false，表示“我不要这个默认快捷键”
      { "<leader>e", false },
      { "<leader>fe", false }, -- 如果你也不想要这个，也可以关掉
    },
  },
}
