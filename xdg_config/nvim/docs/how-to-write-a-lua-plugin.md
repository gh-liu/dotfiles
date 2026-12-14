# Neovim Lua 插件的命名、组织与接口设计

写一个 Lua 插件前，先定清三件事：**什么时候加载代码？哪些状态归模块管？用户如何零摩擦地启用和定制？**

- `plugin/**/*.lua` 每次启动都会执行，`lua/**/*.lua` 只有在 `require()` 时才加载。入口做注册，核心逻辑延后到首次触发再 `require()`。
- Lua 没有 Vimscript 的 `s:`，文件内 `local` 就是私有边界；真正需要长期兼容的是 `require()` 路径、命令、`<Plug>`、配置结构、事件和高亮组。
- 配置和初始化可以解耦。能靠 `plugin/` 自动注册并即装即用的插件，不必强制用户调 `setup()`。

本文面向纯 Neovim Lua 插件。**Neovim 规则**来自本地 Neovim 运行时 help 与源码实测，违反会报错、加载不到或产生隐性状态 bug；**建议**提炼自 Neovim 内置插件（`nvim.undotree`、`nvim.difftool`）、核心维护者与主流插件（`guh.nvim`、`mini.nvim`、`nvim-dap`、`nvim-lint`、`nvim-treesitter`、`conform.nvim`、`folke` 系列）以及本仓库实践。传统 Vimscript 插件见姊妹篇 [how-to-write-a-vim-plugin.md](how-to-write-a-vim-plugin.md)。

## 1. 一个插件名，几种拼法

沿用 `quotelines` 作为示例前缀（仓库名 `quotelines.nvim`），让用户从模块名就能推导出目录、命令、健康检查和帮助标签。

| 对象                 | 推荐写法                                                                           | 约束和理由                                                                                                                       |
|----------------------|------------------------------------------------------------------------------------|----------------------------------------------------------------------------------------------------------------------------------|
| 仓库、入口、帮助文件 | `quotelines.nvim`、`plugin/quotelines.lua`、`doc/quotelines.txt`                   | `.nvim` 是 Neovim 专属插件惯例。入口名与帮助文件名尽量与模块名一致                                                               |
| 模块路径             | `lua/quotelines/init.lua`、`lua/quotelines/format.lua`                             | `require('quotelines.format')` 中 `.` 映射为 `/`；只用 ASCII 字母、数字、`_` 或 `-`（推荐小写蛇形，避开 `-` 可少一层引号与转义） |
| 加载标记             | `vim.g.loaded_quotelines`                                                          | 在 `plugin/` 顶部用 `if vim.g.loaded_quotelines ~= nil then return end` 判断，确保用户设 `0` 或 `false` 都能跳过加载             |
| 用户命令             | `:QuoteLines`、`:QuoteLinesClear`                                                  | 同 Ex 规则：须 ASCII 大写字母开头，后接 ASCII 字母或数字。用 `nvim_create_user_command()` 并补 `desc`                            |
| 公开 API / 私有实现  | `M.apply()`、`local function parse()`                                              | 私有函数和状态全放 `local`，只有挂载到返回表 `M` 的成员才对外暴露；非必要不写 `_G.*`                                             |
| 用户配置             | `vim.g.quotelines`、`vim.b.quotelines` 或 `setup(opts)`                            | 全局/局部表同名同结构；局部覆写全局、全局覆写默认值，合并后做类型校验                                                            |
| 可映射动作           | `<Plug>(quotelines-toggle)`                                                        | 闭合括号防 `hasmapto()` 子串误判与前缀歧义。Neovim 中 `vim.keymap.set()` 绑定 `<Plug>` 即使默认 `remap = false` 也会展开         |
| 自动命令组           | `nvim_create_augroup('quotelines', { clear = true })`                              | 命名加插件前缀，`clear = true` 保证重载幂等                                                                                      |
| 命名空间             | `nvim_create_namespace('quotelines')`                                              | 具名命名空间幂等（同名返回同一 ID），用于隔离 extmark、sign、virt_text 和 diagnostic                                             |
| 对外事件             | `User QuoteLinesChanged`                                                           | `nvim_exec_autocmds('User', { pattern = 'QuoteLinesChanged', data = … })` 可带任意 Lua `data`，且无监听者时不报错                |
| 高亮组               | `QuoteLinesMarker`                                                                 | `nvim_set_hl(0, 'QuoteLinesMarker', { link = 'Comment', default = true })` 保留用户配色；自定义属性需在 `ColorScheme` 下重设    |
| 健康检查             | `lua/quotelines/health.lua`（导出 `M.check`）                                      | `:checkhealth quotelines` 自动发现；集中检查外部命令、Neovim 版本与配置项                                                        |
| 帮助标签             | `*quotelines.txt*`、`*quotelines.apply()*`、`*:QuoteLines*`、`*quotelines-config*` | 模块函数与命令沿用原名，主题标签加插件前缀                                                                                       |

查阅 `:help lua-plugin`、`:help lua-module-load`、`:help lua-vim-variables`、`:help vim.keymap.set()`、`:help nvim_create_user_command()`、`:help nvim_create_augroup()`、`:help nvim_exec_autocmds()`、`:help nvim_create_namespace()`、`:help nvim_set_hl()` 和 `:help health-dev`。

### Lua 插件最容易踩的四个运行时坑

1. **`require()` 的优先级与缓存。** 模块按 `'runtimepath'` 顺序查找，先找到的优先。不要在同一目录下同时提供 `lua/foo.lua` 和 `lua/foo/init.lua`。本机 Neovim 0.14-dev 实测，`require('foo')` 使用默认加载器时优先加载前者，启用 `vim.loader.enable()` 后优先加载后者。首次加载结果缓存在 `package.loaded['foo']`（若脚本无返回值则缓存为 `true`）。开发调试改完代码可用 `:restart` 重载。
2. **`vim.g` / `vim.b` 的读时拷贝与假值陷阱。** 访问 `vim.g.quotelines` 返回的是 Vimscript 字典的 Lua 拷贝，原地写 `vim.g.quotelines.prefix = '> '` 不会生效，必须整体重新赋值 `vim.g.quotelines = tbl`。另外 Lua 中只有 `false` 和 `nil` 为假，`0` 为真；检查加载标记时用 `~= nil`（参考 Neovim 内置 `nvim.undotree` 的 `vim.g.loaded_undotree_plugin ~= nil`），兼容用户写 `vim.g.loaded_foo = false` 或 Vimscript `let g:loaded_foo = 0`。
3. **`nvim_set_hl` 中 `default = true` 在 `:highlight clear` 下的行为差异。** 实测 `{ link = 'Comment', default = true }` 经过 `:highlight clear` 后仍保留链接，而直接属性 `{ fg = '#ff0000', default = true }` 会被 `:highlight clear` 清空。只要插件定义了非 `link` 的高亮属性（或希望配色切换后兜底），就应在 `ColorScheme` 自动命令里重新执行设置函数。
4. **`plugin/` 顶层不要提前 `require()`。** Neovim 启动时会扫描并执行所有 `plugin/**/*.{vim,lua}`（同一目录下先 `*.vim` 后 `*.lua`）。把 `local core = require('quotelines')` 写在 `plugin/quotelines.lua` 顶层会让整个插件在启动阶段加载，应移进命令、映射或 autocmd 回调内部（`:help lua-plugin-defer-require`）。

## 2. 文件放在哪里，由加载时机决定

| 代码需要何时生效           | 路径                                                                   | 放什么，容易错在哪里                                                                                                                                                         |
|----------------------------|------------------------------------------------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| 正常启动时                 | `plugin/quotelines.lua`                                                | 注册命令、`<Plug>`、轻量 autocmd，必要时调 `vim.filetype.add()`。保持极薄，不在顶层 `require()` 核心模块                                                                    |
| 第一次 `require()` 时      | `lua/quotelines.lua` 或 `lua/quotelines/init.lua`                      | 公开 API 门面。选其一即可，切勿两者并存                                                                                                                                      |
| 触发子功能或后端时         | `lua/quotelines/format.lua`                                            | 按需拆分的子模块，由门面函数或回调在调用时再 `require()`                                                                                                                     |
| 用户执行健康检查时         | `lua/quotelines/health.lua`                                            | 导出 `M.check()`，用 `vim.health.start/ok/warn/error/info`。不随启动加载                                                                                                     |
| 识别文件类型时             | `plugin/quotelines.lua`（`vim.filetype.add()`）或 `ftdetect/notes.lua` | 新插件优先用 `vim.filetype.add()`；若用 `ftdetect/`，仍须遵循 `:setfiletype` 不覆盖已有类型且不套 `augroup`                                                                 |
| 加载某类文件的行为时       | `ftplugin/notes.lua`                                                   | 主 ftplugin 设 `vim.b.did_ftplugin = true`；选项用 `vim.bo[buf]` 和 `vim.wo[win][0]`，映射用 `{ buf = 0 }`，清理写 `vim.b.undo_ftplugin`                                     |
| 给已有文件类型追加行为时   | `after/ftplugin/markdown.lua`                                          | 不要因 `vim.b.did_ftplugin` 已存在就退出；拼接 `vim.b.undo_ftplugin` 保留上游内容（若在 `undo_ftplugin` 中链式 `unmap`，须用 `execute 'silent! ...unmap'` 防后续命令被吞） |
| 提供 LSP Server 默认配置时 | `lsp/<server>.lua`                                                     | Neovim 0.11+ 原生声明式 LSP 配置，返回配置表，跨 `rtp` 自动合并；用户侧覆写放 `after/lsp/<server>.lua`                                                                       |
| 常规启动插件加载后         | `after/plugin/quotelines.lua`                                          | 多用于个人工作流或跨插件集成（独立分发插件通常不放这里）                                                                                                                     |
| 用户查询帮助时             | `doc/quotelines.txt`                                                   | 首行写 `*quotelines.txt*` 与简述，新增或改名后跑 `:helptags`                                                                                                                 |

查阅 `:help load-plugins`、`:help lua-plugin-lazy`、`:help lua-plugin-filetype`、`:help vim.filetype.add()`、`:help ftplugin-name`、`:help undo_ftplugin`、`:help lsp-config` 和 `:help after-directory`。

## 3. 初始化与配置：要不要强制 `setup()`？

这是 Lua 插件和传统 Vim 插件最大的分歧点。`:help lua-plugin-init` 的核心原则是：**把“配置”和“初始化”分开，优先让插件安装即用，只在确有必要时才强制 `setup()`。** 社区主流插件大致落在四种模式里：

| 模式                        | 代表插件                                                                                                                                                                                                                                                                               | 做法                                                                                                                      | 适用场景                                                               |
|-----------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|---------------------------------------------------------------------------------------------------------------------------|------------------------------------------------------------------------|
| 零 `setup()`，入口注册命令  | Neovim 内置 `nvim.undotree`、`nvim.difftool`、`mrcjkb` 系列、[guh.nvim](https://github.com/justinmk/guh.nvim/blob/bb67084d8a22ecfe12406c7e9e29b99db382cd6d/plugin/guh.lua#L105-L178)、[nvim-dap](https://github.com/mfussenegger/nvim-dap/blob/844fb68fb8716fb85e68e133668f4f195ac7aa5f/plugin/dap.lua#L1-L30)                                                                                                  | `plugin/*.lua` 注册命令或 `<Plug>`，回调内再 `require()` 核心模块                                                         | 希望安装后即可调用命令的插件；具体功能可另行配置                       |
| 纯库式按需调用              | [nvim-lint](https://github.com/mfussenegger/nvim-lint/blob/232133d6aac0863e839abd81260c37da4c03f051/lua/lint.lua#L12-L40)                                                                                                                                                              | 不设自动启动入口，用户直接写模块字段（如 `lint.linters_by_ft`）并按需调函数                                               | 框架、运行器、库；调用时机完全由用户事件或按键决定                     |
| 薄入口 + 可选 `setup(opts)` | [conform.nvim](https://github.com/stevearc/conform.nvim/blob/d016443b1275c990cb7b278777e1129ee403191f/plugin/conform.lua#L1-L3)、[nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter/blob/194492ac65136f5ad94e1815624cc8c2c59851c1/plugin/nvim-treesitter.lua#L1-L37) | `plugin/` 提前注册无副作用命令，`setup(opts)` 仅覆写默认配置或开启可选自动钩子                                            | 默认命令可用，高级自动化（如保存时格式化）由用户显式配置               |
| 显式 `setup(opts)` 激活     | [mini.nvim](https://github.com/nvim-mini/mini.nvim/blob/074335cd1d1877d67b4458c3b6a149bb606bfe75/lua/mini/diff.lua#L240-L260)、[flash.nvim](https://github.com/folke/flash.nvim)、[snacks.nvim](https://github.com/folke/snacks.nvim)                                                  | 由用户显式调用 `setup(opts)` 才注册事件、高亮与映射；`mini.nvim` 额外支持 `vim.b.<mod>_config` 与 `vim.g/b.<mod>_disable` | 多模块套件（必须 opt-in 选装）或高度依赖配置才决定挂哪些事件的交互框架 |

**配置合并与校验的实用规则**：

- 用 `vim.tbl_deep_extend('force', defaults, user_opts)` 合并配置。结果可能与 `defaults` 或 `user_opts` 共享嵌套表，建议只读使用。若需原地修改嵌套字段，先用 `vim.deepcopy()` 复制合并结果。
- 入口关键参数用 `vim.validate('name', val, 'type', optional)` 做运行时校验（Neovim 0.11+ 推荐位置参数形式，见 `:help vim.validate()`）；复杂的未知字段/拼写检查放进 `lua/<plugin>/health.lua`，不拖慢每次启动（`:help lua-plugin-config`）。
- 若支持 buffer 局部覆写，先合并默认值与 `vim.g.quotelines`，再用 `vim.b[buf].quotelines` 覆写对应字段。用户可以在 `after/ftplugin/` 中按文件类型定制配置。

## 4. 什么时候拆模块，以及怎么保持懒加载

**小功能先留在单文件，靠 `local` 隔离；出现多后端、独立重依赖（如 UI/Treesitter/异步 I/O）或跨模块复用时再拆分。** 配合 Neovim 的字节码缓存（`:help vim.loader`），真正决定启动耗时的是“启动期 `require()` 了多少文件”，而不是磁盘上有多少文件。

| 组织方式                           | 实际例子                                                                                                                                                                                                                                                                                                         | 适用场景                                                 |
|------------------------------------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|----------------------------------------------------------|
| 单文件双表（公开 `M` + 私有 `H`）  | [mini.nvim / mini.diff](https://github.com/nvim-mini/mini.nvim/blob/074335cd1d1877d67b4458c3b6a149bb606bfe75/lua/mini/diff.lua#L240-L260)                                                                                                                                                                        | 职责清晰、无外部依赖的完整模块；搜索与阅读零跨文件跳转   |
| 极薄 `plugin/` + 延迟 `require()`  | Neovim 内置 `nvim.undotree`（`plugin/undotree.lua` 仅 8 行）、[conform.nvim](https://github.com/stevearc/conform.nvim/blob/d016443b1275c990cb7b278777e1129ee403191f/plugin/conform.lua#L1-L3)                                                                                                                    | 启动只需暴露命令，重逻辑全延后到首次调用                 |
| 薄门面 `init.lua` + 按职责拆子模块 | [nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter/blob/194492ac65136f5ad94e1815624cc8c2c59851c1/lua/nvim-treesitter/init.lua#L1-L31)（`init.lua` 仅 31 行转发到 `config`/`install`/`indent`）、[flash.nvim](https://github.com/folke/flash.nvim)（`init`/`config`/`state`/`jump`/`plugins/`） | 公开入口稳定，内部拆分为配置、状态、渲染、子功能         |
| `__index` 元表按需加载子模块       | [nvim-dap](https://github.com/mfussenegger/nvim-dap/blob/844fb68fb8716fb85e68e133668f4f195ac7aa5f/lua/dap.lua#L19-L29)（内部 `lazy` 表与 `M.repl`）、[snacks.nvim](https://github.com/folke/snacks.nvim)（`_G.Snacks` 首次访问 `Snacks.picker` 时才 `require('snacks.picker')`）                                | 子模块众多的套件，既要统一命名空间，又不能启动时全量加载 |

### 单文件内怎么排

1. 顶部注释写用途、对外入口与依赖；若是 `plugin/*.lua`，紧跟 `vim.g.loaded_* ~= nil` 守卫。
2. 缓存高频局部别名（如 `local api = vim.api`）、声明模块表 `local M = {}`、常量、`augroup`/`namespace` 与模块状态。
3. 先写底层 `local function`，再写上层调用方与公开 `M.*`（Lua 是词法作用域，相互调用或后定义的私有函数需先做 `local fn` 前向声明）。给公开函数与配置表补齐 LuaCATS 注解（`---@class`、`---@param`、`---@return`），配合 LuaLS 在 CI 捕获类型错误（`:help lua-plugin-type-safety`）。
4. 入口文件把命令、`<Plug>` 和事件集中声明在底部或顶部，回调内再 `require()` 重模块。

### 本仓库的两个 Lua 组织例子

```text
lua/liu/dap/init.lua               首次触发调试映射或未定义的 Dap* 命令时 require()
  ├─ api.nvim_get_runtime_file("dap/*.lua", true) → dofile() 加载 after/dap/*.lua
  ├─ api.nvim_create_user_command("DapHover", …)  → 回调内 require("dap.ui.widgets")
  └─ api.nvim_create_augroup("liu/dap/ui", { clear = true })
```

- **运行时发现 + 延迟加载（[lua/liu/dap/init.lua](../lua/liu/dap/init.lua#L1-L11)、[L52-L99](../lua/liu/dap/init.lua#L52-L99)）**：[lua/liu/pack.lua](../lua/liu/pack.lua#L428-L449) 通过调试映射和 `CmdUndefined Dap*` 触发加载。`liu.dap` 把各语言 adapter 拆到 `after/dap/*.lua`，通过 `nvim_get_runtime_file("dap/*.lua", true)` 动态汇总；UI widget 拖到用户调用 `:DapHover` / `:DapScopes` 时再 `require("dap.ui.widgets")`。
- **单文件自包含工作流（[after/plugin/marksigns.lua](../after/plugin/marksigns.lua#L1-L21)）**：模块私有状态全留在 `local` 表，显式建具名 `augroup` 与 `namespace`，高亮用 `default = true` 并挂 `ColorScheme` 自动重设；轻量文件类型定制则放 [after/ftplugin/python.lua](../after/ftplugin/python.lua#L1-L12) 并把撤销动作拼进 `vim.b.undo_ftplugin`。

## 5. 作用域、状态与对外接口边界

### 状态跟着谁走

| 状态属于谁                | 推荐存放位置                          | 例子与注意事项                                                                                                          |
|---------------------------|---------------------------------------|-------------------------------------------------------------------------------------------------------------------------|
| 本次调用                  | 函数内 `local`                        | 临时表、中间结果，出函数即回收                                                                                          |
| 插件内部、跨调用保留      | 模块顶层 `local`（按 `bufnr` 索引表） | `local state_by_buf = {}`；在 `BufWipeout` 清理条目。未列出的 buffer 销毁时可能跳过 `BufDelete`                         |
| 当前 buffer（需对外可读） | `vim.b[bufnr].*`                      | `vim.b[buf].minidiff_summary`、`vim.b[buf].quotelines`；纯内部状态优先放模块 `local`                                   |
| 当前窗口或标签页          | `vim.w[win].*`、`vim.t[tab].*`        | 窗口级视图状态；改局部窗口选项用 `vim.wo[win][0].signcolumn = 'no'`（双索引 `[0]` 严格只改当前窗口，不改全局默认）      |
| 整个编辑器                | `vim.g.*`                             | 加载标记 `vim.g.loaded_*`、零 `setup()` 配置；注意读时拷贝，须整体赋回                                                  |
| 编辑器装饰                | 具名 `namespace`                      | 用自己的 `ns` 创建 extmark，用 `vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)` 清除                                  |
| 诊断                      | 具名 `namespace`                      | 用 `vim.diagnostic.set(ns, buf, diagnostics)` 发布，用 `vim.diagnostic.reset(ns, buf)` 清除诊断缓存与显示               |

### 哪些接口要承诺兼容

1. **按键边界**：遵循 `:help lua-plugin-keymaps`——避免自动抢占用户全局按键。优先提供命令、Lua 函数和 `<Plug>(quotelines-toggle)`；用户用一行 `vim.keymap.set('n', '<leader>q', '<Plug>(quotelines-toggle)')` 即可绑定，且插件未装时不会报错。`vim.keymap.set()` 默认非递归（`remap = false`），但 Neovim 对 `<Plug>` 会自动展开；局部映射用 `{ buf = bufnr }`（旧键 `buffer` 在 Neovim 0.13 起软弃用）。若在**自有 UI buffer** 内提供默认局部键位，绑定前先检查 `vim.fn.hasmapto('<Plug>(...)', mode) == 0`，用户重绑任意键时自动跳过默认键，无需再造 `setup({ keymaps = ... })`（[guh.nvim](https://github.com/justinmk/guh.nvim/blob/bb67084d8a22ecfe12406c7e9e29b99db382cd6d/lua/guh/util.lua#L303-L319)）。
2. **自有 UI buffer 的 `FileType` 时机**：插件自建浮窗或面板 buffer 时，先设好内容、选项和默认局部映射，**最后再设 `vim.bo[buf].filetype = 'quotelines'`**（`:help lua-plugin-config`），这样用户的 `after/ftplugin/quotelines.lua` 才能干净覆盖插件默认值。复杂交互面板也可考虑进程内 LSP 提供 code actions（`:help lua-plugin-ui`）。
3. **API 边界与弃用**：`lua/<plugin>/init.lua` 导出的函数与配置字段视为公开契约，内部子模块或私有表（如 `H`、`_internal`）在文档中明确标为不稳定。需要变更公开接口时，用 `vim.deprecate()` 与 `---@deprecated` 给出替代方案和移除版本（`:help lua-plugin-versioning`）。
4. **安全异步与回调**：在 `vim.uv` 回调、定时器或状态栏求值上下文中操作 Neovim API 时，用 `vim.schedule()` / `vim.schedule_wrap()` 切回主循环，并重新检查 `api.nvim_buf_is_valid(buf)` / `api.nvim_win_is_valid(win)`。

## 6. 自定义视图、ANSI 输出与异步反馈的原生模式

做交互视图或外部工具封装时，优先复用 Neovim 原生原语，而不是另造浮窗框架或 ANSI 解析器：

1. **虚拟 buffer 与 URI 寻址（Buffer 即缓存）**：给自有视图命名 `quotelines://<kind>/<id>`，配合 `BufReadCmd` 支持 `:edit` 重载、`bufhidden = 'hide'` 把缓存生命周期交给 Vim（[guh.nvim / plugin/guh.lua](https://github.com/justinmk/guh.nvim/blob/bb67084d8a22ecfe12406c7e9e29b99db382cd6d/plugin/guh.lua#L9-L62)）。视图状态放 `vim.b[buf]` 时，`winbar` / `statusline` 可直接写 Vimscript 表达式（如 `%{b:quotelines.title}`），避免每次重绘做 Lua/Vim 跨界调用。
2. **用 `nvim_open_term()` 做纯 ANSI 渲染器**：展示带 ANSI 颜色的外部输出（如 CI 日志、CLI 报告）时，用 `vim.system()` 异步采集文本，再对 scratch buffer 调 `nvim_open_term(buf, {})` → `nvim_chan_send(chan, text)` → `chanclose(chan)`（[guh.nvim / pr.lua](https://github.com/justinmk/guh.nvim/blob/bb67084d8a22ecfe12406c7e9e29b99db382cd6d/lua/guh/pr.lua#L303-L310)）。它把采集、清洗、缓存/预加载与渲染解耦，也不必为每份输出维护后台 PTY。若需并发运行多条会发终端查询（DA1/OSC）的 CLI 再按序拼进同一页，可为每个子命令建临时隐藏 `term = true` buffer 应答查询并由 `on_stdout` 截获输出，待前序退出后按序 `nvim_chan_send` 到主 buffer 再销毁临时 buffer（[guh.nvim / util.lua](https://github.com/justinmk/guh.nvim/blob/bb67084d8a22ecfe12406c7e9e29b99db382cd6d/lua/guh/util.lua#L567-L622)）。
   - **取舍与边界**：`nvim_open_term()` 会把 `buftype` 设为 `'terminal'` 并触发 `TermOpen`，可能撞上用户针对交互式 shell 写的 autocmd（如自动 `startinsert` 或隐藏 statusline）；默认 `'scrollback'`（10000）会截断超长日志，写入前应按需调大；内容按创建时窗宽排版，复制可能带尾随空白。不需要 ANSI 颜色时优先用普通 `buftype = 'nofile'` buffer；需要流式跟踪输出时保持 channel 打开，并在取消或重载时显式 `chanclose()`。
3. **原生进度、忙碌态与编辑确认流**：异步任务用 `vim.api.nvim_echo(..., { kind = 'progress', id = ... })`（复用 `id` 原地刷新多阶段进度）配合 `vim.bo[buf].busy` 计数增减（`+ 1` / `math.max(0, busy - 1)`，避免覆盖其他插件的忙碌态；见 [guh.nvim / util.lua](https://github.com/justinmk/guh.nvim/blob/bb67084d8a22ecfe12406c7e9e29b99db382cd6d/lua/guh/util.lua#L226-L264) 与本仓库 [lua/liu/lsp/init.lua](../lua/liu/lsp/init.lua#L240-L256)），无需自建悬浮进度条。多行文本输入（评论、提交说明等）可用可编辑 scratch buffer 配合原生 `ZZ` 提交 / `ZQ` 放弃，并在 `winbar` 给出一行提示。

查阅 `:help BufReadCmd`、`:help nvim_open_term()`、`:help nvim_chan_send()`、`:help 'scrollback'`、`:help nvim_echo()`、`:help Progress` 和 `:help 'busy'`。

## 7. 提交前检查

- [ ] 启动路径：`plugin/*.lua` 顶层有没有提前 `require()` 核心模块？用 `nvim --startuptime` 核对启动耗时。
- [ ] 加载与幂等：`plugin/*.lua` 是否用 `vim.g.loaded_<name> ~= nil` 守卫？`augroup` 用 `{ clear = true }`、`namespace` 具名创建，按 `bufnr` 缓存的状态是否在 `BufWipeout` 清理？
- [ ] 配置与局部作用域：有没有原地修改 `vim.g.*` / `vim.b.*` 子字段？`ftplugin/` 是否只用 `vim.bo[buf]`、`vim.wo[win][0]`、`{ buf = 0 }`，并安全拼接 `vim.b.undo_ftplugin`？
- [ ] 按键与样式：是否优先暴露 `<Plug>` / 命令 / Lua 函数而非硬占全局按键？非 `link` 的自定义高亮是否在 `ColorScheme` 事件下重设？
- [ ] 视图与终端渲染：用 `nvim_open_term()` 展示只读 ANSI 输出时是否评估了 `'scrollback'`、channel 清理与 `buftype=terminal` 副作用？无颜色需求时是否改用普通 `nofile` buffer？
- [ ] 类型、诊断与文档：公开 API 是否有 LuaCATS 注解与 `doc/<plugin>.txt`？外部依赖与配置校验是否接入 `lua/<plugin>/health.lua` 并通过 `:checkhealth <plugin>`？

本仓库的 Lua 扩展按职责分置在 `after/plugin/*.lua`、`after/ftplugin/*.lua`、`after/lsp/*.lua` 与 `lua/liu/`，详见 [README](../README.md#directory-structure)。上文外部插件源码链接均固定到具体提交（已安装插件对应 [nvim-pack-lock.json](../nvim-pack-lock.json)）。
