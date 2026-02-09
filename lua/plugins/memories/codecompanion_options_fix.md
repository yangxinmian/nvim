# CodeCompanion Options 菜单无法选择问题修复

## 日期
2026-02-04

## 问题描述
用户在 CodeCompanion 中按 `go` 打开 options 菜单后：
- 可以用 `j/k` 移动
- 可以用 `q` 取消
- 但无法用 `<CR>` 确认选择

## 原因
`dressing.nvim` 只作为 codecompanion 的依赖声明，没有独立配置，导致按键映射不完整。

## 解决方案

### 1. 创建独立的 dressing.lua 配置文件
路径: `/root/.config/nvim/lua/plugins/dressing.lua`

```lua
return {
  "stevearc/dressing.nvim",
  opts = {
    select = {
      backend = { "telescope", "builtin" },
      builtin = {
        mappings = {
          ["<CR>"] = "confirm",
          ["<C-y>"] = "confirm",
          ["<Esc>"] = "close",
          ["q"] = "close",
          ["j"] = "move_next",
          ["k"] = "move_prev",
        },
      },
      telescope = nil,
    },
  },
}
```

### 2. 从 codecompanion.lua 的 dependencies 中移除 dressing.nvim
让 dressing.nvim 独立加载，避免重复配置冲突。

---

## 第二次修复尝试 (2026-02-04)

### 问题
用户反馈上述方案后仍然无法选择模型。

### 修改内容
更新 `dressing.lua` 配置：

```lua
return {
  "stevearc/dressing.nvim",
  event = "VeryLazy", -- 确保插件被加载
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
```

### 关键改动
1. **添加 `event = "VeryLazy"`** - 确保 lazy.nvim 正确加载插件
2. **将 `builtin` 设为第一优先级** - 之前 telescope 优先，builtin 按键映射更可控
3. **添加 `input` 配置** - 确保输入框也能正常工作
4. **添加 `relative` 和 `border`** - 改善窗口显示

### 调试命令
检查 dressing 是否加载：
```vim
:lua print(vim.inspect(package.loaded["dressing"]))
```

### 待确认
- 用户需重启 Neovim 并运行 `:Lazy sync`
- 如果仍不工作，可能需要检查其他插件冲突

## 用户环境
- Neovim: 0.12.0
- OS: Linux
- 插件管理: lazy.nvim
- 配置路径: /root/.config/nvim/lua/plugins/

## 相关文件
- codecompanion.lua - 主配置
- dressing.lua - 新创建的独立配置

---

## 第三次修复 (2026-02-04)

### 问题
用户按 `<C-r>` 发送消息时报错：`"cannot make changes, modifiable is off"`

### 原因
`<C-r>` 是 Neovim 内置的 **redo** 快捷键。当 CodeCompanion 的 keymap 在某些只读缓冲区没有正确覆盖时，Neovim 会回退到默认的 redo 操作，导致在 `modifiable=false` 的缓冲区报错。

### 解决方案
将发送消息的快捷键从 `<C-r>` 改为 `<C-s>`：

```lua
keymaps = {
  send = { modes = { n = "<C-s>", i = "<C-s>" } },
  ...
}
```

### 修改位置
`/root/.config/nvim/lua/plugins/codecompanion.lua` 第 177 行附近

---

## 第四次修复 (2026-02-04)

### 问题
用户按 `go` 打开 options 菜单后，按 `<CR>` 切换模型时报错 "modifiable is off"

### 原因
`dressing.nvim` 使用 `event = "VeryLazy"` 延迟加载，导致在 CodeCompanion 调用 `vim.ui.select` 时 dressing 可能还未加载，Neovim 使用了默认的 select 实现。

### 解决方案
将 `dressing.lua` 的加载方式从 `event = "VeryLazy"` 改为 `lazy = false`：

```lua
return {
  "stevearc/dressing.nvim",
  lazy = false, -- 立即加载，确保 vim.ui.select 被覆盖
  opts = {
    ...
  },
}
```

### 修改位置
`/root/.config/nvim/lua/plugins/dressing.lua` 第 3 行
