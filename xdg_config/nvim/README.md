# neovim config

Requires Nvim `v0.13.0`

## 7 habits of effective text editing

1. 快速移动(Moving around quickly): hlsearch可视化搜索、hjkl、mark、%...
2. 不要重复(Don't type it twice): 补全、abbr缩写、宏、dot重复命令...
3. 错误时就修复它(Fix it when it's wrong): spell拼写检查、abbr纠正拼写错误...
4. 文件很少单独出现(A file seldom comes alone): grep跨文件搜索 + qf调整修改
5. 协同工作(Let's work together): 善用`!cmd`或`%!filter`、管道等与外部工具配置
6. 文本是有结构的(Text is structured): 正则pattern、`matchit`、`treesitter`...
7. 快速更新(Sharpen the saw): 定期审视工作流，优化重复操作

核心思想：发现低效 → 找到更好的方式 → 养成习惯，循环迭代

1. 发现效率低的地方: 找到浪费时间的点
2. 寻找更高效率的方法：在线帮助文档、搜索引擎
3. 将第 2 步寻找到的方法变成习惯：不断提高

### links

1. https://www.moolenaar.net/habits.html
2. https://www.moolenaar.net/habits_2007.pdf
3. https://www.youtube.com/watch?v=p6K4iIMlouI

## Build Neovim by using zig

```bash
cd ~/tools/neovim
zig build install -Doptimize=ReleaseFast --prefix "$HOME/.local" # 需要 zig >= 0.17.0
```

## How I Use NVim

- **Command > Map**: 优先用命令而非映射（可发现、可脚本化、可组合）
- **Trust > Prompt**: 信任用户而非防御性提问（Vim只在不可逆时提示）
- **Minimal Intervention > Maximum Power**: 工具克制，用户掌控

本质：显式优于隐式，可发现优于隐藏。

## vimscript or lua

总方针：
- **按宿主插件对齐**：Lua 插件用 Lua 扩展，Vim 插件用 Vimscript 扩展
- **独立配置/内置扩展默认用 Lua**
- 遇到"更像`命令`语言的`纯声明`片段"，允许保留 Vimscript（或 `vim.cmd[[...]]`）

具体：
- 扩展 Vim 插件（如 `vim-fugitive`、`vim-dispatch`）：用 `Vimscript`
- 扩展 Lua 插件（如 `mini.files`）或编写独立模块/回调/闭包（LSP attach 等）：用 Lua
- 纯声明、短且稳定、无需复用（`:set`/`:hi`/简单 `:autocmd`）：用 `Vimscript`/`vim.cmd`

## Directory Structure

- **`init.lua`、`lua/liu/config/`**：基础选项、快捷键、autocmd、状态栏等核心配置。
- **`lua/liu/pack.lua`、`nvim-pack-lock.json`、`patches/`**：第三方插件声明、标准配置、版本锁与本地补丁（深度工作流扩展放到 `after/plugin/`，避免把复杂自定义逻辑堆进 `pack.lua`）。
- 延迟加载优先由插件自身借助 Neovim 原生机制实现（`autoload/`、`ftplugin/`、薄 `plugin/` + 延迟 `require()`），`pack.lua` 只对未自做懒加载的重型插件做按需 `packadd`。
- **`lua/liu/lsp/`、`after/lsp/*.lua`**：LSP 通用事件/工具，以及按 server 拆分的声明式配置（由 Neovim 原生 `runtimepath` 合并）。
- **`lua/liu/dap/`、`after/dap/*.lua`**：DAP 核心 UI/命令（懒加载），以及按 adapter 拆分的配置（由 `lua/liu/dap/init.lua` 经 `nvim_get_runtime_file("dap/*.lua", true)` 加载）。
- **`after/ftplugin/<ft>.{lua,vim}`、`after/ftplugin/<ft>/`**：放该 filetype 专用的选项、映射、命令及其实现。用 `undo_ftplugin` 清理局部设置和状态。
- **`after/plugin/*.{lua,vim}`**：放自包含的功能/工作流插件（自定义命令、autocmd、状态管理、可复用逻辑），文件头注释声明提供的能力，并按需配套 `tests/` 回归测试。
- **`queries/<lang>/*.scm`**：统一的 Treesitter 查询目录（带 `;; extends` 追加，不带则覆盖，见 [queries/README.md](queries/README.md)）。
- **`tests/*.{lua,vim}`**：核心配置与 `after/plugin/` 的 headless 回归测试。
- **`colors/`、`snippets/`、`compiler/`、`autoload/`、`after/syntax/`、`filetype.lua`**：配色、代码片段与轻量原生扩展。

## Picker & quickfix split

模糊筛选与交互选择由 `after/plugin/picker.lua` 提供的原生浮窗 picker 实现（公开入口为 `_G._my_picker.{open,select,close,is_active}`）。静态列表 picker（`<leader>sf` / `sb` / `sh` / `sm` / `so` / `sr`、`vim.ui.select`）支持类 fzf 查询子集并复用 Neovim 内置 `matchfuzzy()` / `matchfuzzypos()` 原生排序：`foo`（模糊）、`'foo`（精确子串）、`'foo'`（固定 ASCII 词边界精确，`_` 和 `-` 视为边界）、`^foo`（前缀）、`foo$`（后缀）、`^foo$`（全等）、`!` 否定（`!foo` / `!^foo` / `!foo$` / `!^foo$` / `!'foo'`；`!'foo` 按反向精确处理）、空格 AND 与独立 `|`（含 `||`）OR，`\ ` 转义字面空格、`\\` 转义字面反斜杠；静态匹配独立于 `ignorecase` / `smartcase` / `iskeyword`：模糊词沿用原生逐字符大小写规则，精确与否定词在包含 ASCII 大写时区分大小写，否则忽略大小写；OR 分支取最高原生分（无分项排在有分项之后，同分保序，`preserve_order` 忽略分数）。实时 grep（`<leader>sg`）保持两种后端查询模式：默认 `Grep (live, rg regex)` 使用 ripgrep regex，`<M-e>` 切换为 `Grep (live, rg plain)` 使用 fixed string，并按 `ignorecase` / `smartcase` 选择 rg 大小写参数；输入原样交给 `rg`。用 `↑` / `↓` 或 `<C-p>` / `<C-n>` 移动选中项，`<CR>` 确认（`<C-s>` / `<C-v>` / `<C-t>` 分别在 split / vsplit / tab 打开），`<Tab>` 标记当前项、`<M-a>` 全选匹配项，`<M-CR>` 将标记项送入 quickfix list；`<C-g><C-p>` 开关预览，`<PageUp>` / `<PageDown>` 滚动预览。

需要持久浏览、预览和逐条处理的主任务清单走 quickfix（`[q` / `]q`、`yuq`，在列表窗口内用 `[f` / `]f` 切换历史栈、`cp` 送入 picker 二次筛选与导出）：`\c` / `\C` 分别预填当前文件 `:grep … % | cw` 与全目录 `:grep … | cw`（命令行内可用 `<C-r><C-w>` 插入光标词）；`\d` / `\D` 分别将当前 buffer / 全工作区诊断送入 quickfix。LSP 旁查导航（`gd` / `gD` / `grr` / `gri` / `grt` / `grs`）单结果直接跳转且不写列表，多结果默认进当前窗口的 loclist（`[e` / `]e` 导航，`yoe` 开关列表窗口），带 count（如 `1grr` / `1grs`）时送入 quickfix；内置 `gO` 保持原生行为（始终写 loclist）。

Picker 查询历史按来源保存到 `stdpath("state")/picker-history/`（JSONL 追加写入）。`<C-k>` 回翻，`<C-j>` 前翻并可恢复当前草稿；真实输入 buffer 支持 `<C-a>` / `Home` 到开头，`<C-e>` / `End` 到末尾，`<C-b>/<C-f>` 左右移动，`<C-u>` 清空光标前文本，`<C-r>{reg}` 粘贴寄存器。文件 picker（`<leader>sf`）支持 `path:line` 跳行与 `path:line1-line2` 行选（确认后进入 Visual Line 并停在 `line1`）；实时 grep（`<leader>sg`）基于 `vim.system` 流式读取输出（满上限自动终止 `rg`，边搜边展示并可提前确认），用 `<M-e>` 切换正则与纯文本模式。多个进程追加到同一份历史，下次打开 Neovim 时可读到合并结果；写盘失败会告警，当次查询仍可在当前进程召回。旧 Snacks 历史不导入、不删除。

## How I Use Fold

> 使用哲学：折叠是工具而非默认。自动设置Treesitter/LSP的精确折叠方法，但默认禁用保持清爽，需要时手动启用。

**默认配置**
- 默认禁用（`foldenable = false`），全部展开（`foldlevelstart = 99`）

**折叠方法自动设置**
1. Treesitter（优先）— 若语言支持 `folds` 查询则自动启用（Lua、Python、Rust等）
2. LSP（备选）— 服务器支持 `textDocument_foldingRange` 时启用（额外设置foldtext为vim.lsp.foldtext）
3. Syntax（特殊场景）— Fugitive等特殊buffer用syntax方法
   - Fugitive的commit信息默认全折（`foldlevel = 0`）

**快捷键**： ~ 表示有一定客制化调整
- `zn` - 关闭折叠(foldenable=false)
- `zN` ~ 恢复折叠(foldenable=true)，支持指定折叠深度：`zN` 开启所有，`3zN` 展开到第2层（大于2的foldlevel全关闭），不带数字则恢复之前的样子
- `zi` — 切换是否启用折叠
- `z?` ~ 查看当前折叠配置
- `zr` — 添加 count1 到 foldlevel
- `zm` ~ 减去 count1 到 foldlevel；若 foldenable 关闭，先执行 `zR` 打开所有折叠（会设置foldlevel到当前最大层级）再执行 `zm`
- `zC` ~ 递归关闭光标处所有折叠；支持指定目标层级：`zC`/`1zC` 关到顶层，`2zC` 关到第2层，`3zC` 关到第3层

## How I Use Diff

> mini.diff 对比 working vs index，`[c` `]c` 移动（`&diff` 时走原生 diff，非 diff 时跳 hunk；`[C` `]C` 跳首/尾 hunk），`gh` 推到 index，`gH` 以 index 为准（即丢弃），`ah` 选中 hunk；不用 overlay
> `:h diff-mode` 内建的 diff 能力: diffthis,diffoff; diffget,diffput; diffsplit, diffupdate, diffpatch
> vim-fugitive 使用 vim diff 的能力，比较git任意Blob对象（即文件）

TODO: diffopt, diffanchors(Mark,Pattern,Visual,line)

### 高亮

- `DiffAdd` `DiffChange` `DiffDelete` `DiffText` 用 `bg`，表示整块 diff 区域或行内变更块（treesitter `@diff.plus` / `@diff.minus` / `@diff.delta` 亦 link 到 `DiffAdd` / `DiffDeleteLine` / `DiffChange`）
- `Added` `Removed` `Changed` 用 `fg`，表示增删改语义色，适合 signs、文本标签等不该整块铺底色的场景（mini.diff Gutter：`MiniDiffSignAdd` / `MiniDiffSignChange` / `MiniDiffSignDelete`）

## session

> `:h views-sessions`：
> View = 窗口快照（`'viewoptions'`）
> Session = 工作区快照（`'sessionoptions'`），Session 内含每窗口的 View

- **Session（vim-obsession）**：`sessionoptions -=buffers,folds +=globals`；`:Obsess` 续写，`VimEnter` 空启动时自动 source

## How I Use Jump

> 定位轴（去哪儿 / 选什么范围），与下方 Edit（怎么改）构成 Vim 的正交操作体系。

### 重复机制

- `;` / `,`：Normal 模式下统一重复最近一次 `[x` / `]x` 映射（`;` 向 `]`，`,` 向 `[`）；执行 `f`/`F`/`t`/`T` 或 `vim-sneak`（`s`/`S`）后自动切回字符 / sneak 重复（Visual / Operator 保持原生或 sneak 行为）

### 代码结构

- `[m` / `]m`、`[M` / `]M`：Treesitter 跨语言函数头/尾跳转；Normal 模式 `[m`/`]m` 优先落到函数名（方便直接接 `grr`/`grn`/`*`/`Um`），带 `m'` 与 `zv`；Visual / Operator 模式保留完整函数边界
- `[[` / `]]`、`[]` / `][`：语言自带 section 跳转（Go `func`/`type`、Python 顶层 `class`/`def`、Markdown 标题、Vim `function` 等）
- `%` / `g%` / `[%` / `]%`：括号与语言关键字块匹配（`matchit`）
- `[{` / `]}`、`[(` / `])`、`{` / `}`：外层未闭合块 / 段落跳转
- Visual `[n` / `]n`、`[N` / `]N`：Neovim 0.13 Treesitter 节点 / 兄弟节点选择

### LSP / 符号 / 诊断

- `gd` / `gD`、`grr` / `gri` / `grt`：定义 / 声明 / 引用 / 实现 / 类型定义；单结果直跳（含 `zv` 与 tagstack），多结果进 loclist，带 count（如 `1grr`）进 quickfix
- `grp`：浮窗 peek definition
- `gO` / `grs`：当前文档符号（`grs` 带 count 查工作区符号进 quickfix）
- `[w` / `]w`：当前 buffer 同符号 `documentHighlight` 跳转（含 `` m` `` 与 `zv`）
- `[d` / `]d`、`[D` / `]D`：上/下/首/尾诊断；`\d` / `\D`：当前 buffer / 工作区诊断列表（quickfix）

### Git / Diff / Conflict

- `[c` / `]c`：`&diff` 模式下走原生 diff 变更跳转，非 diff 模式下跳 `mini.diff` 上/下 hunk；`[C` / `]C`：非 diff 首/尾 hunk
- `[x` / `]x`：Git conflict 标记（`<<<<<<<` / `=======` / `>>>>>>>`）与 unified diff `@@` hunk 跳转（带 `m'`）；Operator 模式（如 `d]x`）直接作用于对应冲突/hunk 块

### 列表 / Buffer / Tab / 文件

- `[q` / `]q` / `[Q` / `]Q` / `[<C-q>` / `]<C-q>`：quickfix 导航（`yuq` 开关）
- `[e` / `]e` / `[E` / `]E` / `[<C-e>` / `]<C-e>`：loclist 导航（`[l`/`]l` 的左手别名，`yoe` 开关）
- `[f` / `]f`（列表窗口内）：`:colder`/`:cnewer` 或 `:lolder`/`:lnewer` 切换历史栈
- `[b` / `]b` / `[B` / `]B`、`[a` / `]a` / `[A` / `]A`（`yA` 增删当前文件）、`[t` / `]t` / `[T` / `]T`：buffer / arglist / tag 导航
- `<leader><leader>`：切回 alternate buffer（`<C-^>`）；`<leader>1`..`7`：`Ngt` 切 tab
- `<leader>aa` / `as` / `ac`：`vim-projectionist` 切换源码与测试文件（`:A`/`:AS`/`:AV`）
- `<leader>sf` / `sb` / `so` / `sg` / `sh` / `sm` / `sj` / `sr`：Picker 找文件 / buffer / 近期文件 / live grep / help / marks / jumplist / registers；`\e` / `\s` / `\v`：`:edit/split/vsplit **/`；`gf` / `gx`

### Picker 路径过滤

支持路径字段的 picker source 可以使用统一的 path glob 过滤语法。过滤条件写在查询左侧，用 ` -- ` 与 source 原有查询分隔：

```text
{path}=*.lua -- TODO
{path}=src/**/*.go {path}!=vendor/** -- func
{path}=my\ project/**/*.lua -- require
```

- `{path}=GLOB`：正向路径条件；多个正向条件取并集。
- `{path}!=GLOB`：排除路径；命中的条目会被移除。
- glob 使用 Neovim `vim.glob.to_lpeg()` 的路径语义（支持 `*`、`**`、`?`、`[...]`、`{a,b}`）：不含 `/` 时匹配 basename，含 `/` 时匹配相对当前 `cwd` 的路径。
- 当前不支持 regex、shell quoting 或任意 `rg` 参数。
- ` -- ` 右侧保持 source 原有查询语义：Live Grep 继续使用 `rg regex` / `rg plain`，其他静态 source 继续使用 fzf-like 查询。
- 支持该语法的 source：Files、Live Grep、Buffers、Oldfiles、Marks、Quickfix/Loclist、Jumplist；Help 和 Registers 不解析 `{path}`。
- 在这些 source 的输入框里，插入模式按 `<C-g><C-f>` 补全或切换 `{path}=` / `{path}!=`；普通查询和 ` -- ` 后的正文不会被改写。

例如，`<leader>sg` 输入 `{path}=*.go {path}!=*_test.go -- func`，表示只在 Go 文件中查找 `func`，并排除测试文件。

### 屏内 / 搜索 / 历史 / Mark

- `s` / `S`（Operator 模式 `z` / `Z`）：`vim-sneak` 两字符跳转；`f` / `F` / `t` / `T`：行内单字符跳转
- `/` / `*` / `g*` + `n` / `N`：搜索前自动打 `ms` mark；`*`/`g*` 原地不跳；`n`/`N` 始终保持前/后方向并 `zzzv`
- `H` / `L` / `<C-d>` / `<C-u>`：跳转后自动 `zz` 居中
- `<C-o>` / `<C-i>`（`jumpoptions+=view`）、`<C-t>` / `<C-]>`、`g;` / `g,`：jumplist / tagstack / changelist 往返
- `'a` / `` `a `` / `dm{x}`：mark 跳转与删除（gutter 实时显示 `marksigns`）

## How I Use Edit

> 修改轴（`operator + motion/textobject`），包含内建原语与客制化编辑增强。

### 基础 operator 与命令

- `y` 复制(yank) / `p` 粘贴(paste) / `d` 删除(delete) / `c` 修改(change) / `r` 替换(replace)
- `gu` / `gU` 大小写转换、`gq` / `gw` 格式化、`=` 重缩进、`<<` / `>>` 缩进、`!` 外部命令过滤、`gc` / `gcc` 注释
- 可以使用 `"` 寄存器读取/写入；行级批处理用 `:substitute`、`:sort`、`:uniq`

### 客制化 Textobjects（`mini.ai` / `mini.diff`）

- `af` / `if`：函数（`@function`）；`ac` / `ic`：类（`@class`）；`ao` / `io`：块/条件/循环（`@block`/`@conditional`/`@loop`）
- `a=` / `i=`、`al` / `il`、`ar` / `ir`：赋值语句整句 / 左侧 / 右侧
- `au` / `iu`：函数调用；`ah`：`mini.diff` hunk；`[x` / `]x`（Operator）：conflict / diff hunk 块

### 常用编辑增强

- **包围（`mini.surround`）**：`ys` / `yss` / `yS` 添加、`ds` 删除、`cs` 替换（`l`/`n` 后缀找上/下一个，`f` 为函数调用）
- **操作符（`mini.operators`）**：`dr` / `drr` / `dR` 用寄存器替换、`cx` / `cxx` / `cX` 交换、`g=` / `g==` 求值
- **结构与排版**：`gJ` / `gS`（`treesj` 合并/拆分多行结构）、`gl` / `gL`（`mini.align` 对齐）、`<M-h/j/k/l>`（`mini.move` 移动行/选区）
- **值与词形**：`<C-a>` / `<C-x>` / `g<C-a>` / `g<C-x>`（`dial.nvim` 增减数字/hex/bool/日期/`yes`/`no`）、`cr` / `cR`（`vim-abolish` 命名风格转换）
- **快速修改与粘贴**：`gs`（Normal/Visual 锁定光标词/选区进入 `cgn`，按 `.` 连续替换）、`[p` / `]p`（向上/下按行粘贴）、`yY` / `dD`（整文件复制到 `+` / 清空）、Visual `p`（保留寄存器）、Visual `I`/`A`（行选块插入）
- **格式化**：`<leader>=`（`conform.nvim`）、`gq=`（保光标全文件格式化）、`yo=` / `1yo=`（开关当前 buffer / 全局保存自动格式化）

### gq, gw, =

`gq` 用于格式化文本，会优先使用 `formatexpr`、`formatprg` 或内建格式化。  
`gw` 也格式化文本，但只使用内建格式化，并尽量保留光标位置。  
`=` 只负责重新缩进，不会像 `gq`/`gw` 那样重排段落或注释内容。

内建格式化：按自身规则对段落/注释重新换行、续注释、保持缩进。

## pattern, search

- `\c` 忽略大小写
- `\C` 区分大小写
- `\zs` 设置匹配开始位置
- `\ze` 设置匹配结束位置
- `\<` 单词开头
- `\>` 单词结尾

## abbr, snippet

> https://vonheikemen.github.io/devlog/tools/using-vim-abbreviations

abbreviation: insert/command mode 里的轻量自动化机制；适合少量、高频、局部、能用`Vim 动作表达`的展开。

- 纠正输入习惯
- 可以放 Vim 特殊按键，比如 `<CR>`、`<Tab>`、`<Left>`、`<Esc>`、`<C-o>` 等；最好设计成带触发符号的短语，比如后缀带 `@`
- 可以调用 Vim 的编辑能力，比如在 insert mode 临时执行一个 normal mode 命令
  - 不只是“文本替换”，变成输入上下文 + Vim motion + register + search + paste 的组合自动化

abbreviation 和 snippet 在能力上有重叠：

- snippet：以模板为中心，更容易维护，尤其是多行模板、防止在 comment/string 中展开、吃掉多余空格、复杂 placeholder 等场景
- abbreviation：以编辑动作和触发词为中心，不用插件，更轻量

合理的边界是：

- 少量、高频、个人化、小自动化：abbreviation
- 复杂、多 placeholder、团队共享模板：snippet

## undo, redo

`:h undo-redo`、`:h undo-branches`、`:h persistent-undo`

Vim 的 undo 不是一条线，而是一棵树：每次「先 undo、再做新改动」都会长出新分支，旧分支的内容不会丢，只是 `u` / `<C-r>` 这条主路径走不到。

### plugin: nvim.undotree

> packadd nvim.undotree：:Undotree 可视化整棵树

用法是：:Undotree → 用 j/k 上下移动 → 源 buffer 实时变成对应状态 → 觉得对了就 :q 关掉树。没有显式的 "apply" 按键，移动即应用。

fold：直线段超过 3 个节点，就把段首 2 个之外的全部折成一行

### workflow

1. 线性回退（90% 场景）
   - `u` / `<C-r>`：undo/redo 一步一步走主线
   - `U`：撤销当前行的所有最近修改（本身也算一次 change，可被 `u` 撤销）

2. 控制 undo 粒度
   - 在 insert mode 中按 `<C-g>u`：把当前 insert 切成两个 undo block，下次 `u` 只回退到这里而不是整段输入
   - 长输入（一段话、一个函数）建议在「自然停顿处」按 `<C-g>u`，方便后面精修
   - 写 mapping / 脚本时如果想合并到上一步，用 `:undojoin | <cmd>`

3. 时间穿梭（不关心分支）
   - `g-` / `g+`：按时间顺序遍历**所有**文本状态（会跨分支），比 `u`/`<C-r>` 全
   - `:earlier 5m` / `:later 30s`：按时间
   - `:earlier 1f` / `:later 1f`：按 file write 跳，等价于「回到上次 `:w` 的样子」/「回到最新保存」——大改动前先 `:w` 一下，相当于打了个 checkpoint

4. 跨分支精确跳转（需要找回「之前那条路」）
   - `:undolist` 看所有 leaf 的 change number、时间、对应第几次 save
   - `:undo {N}` 跳到指定 change number
   - 或者直接 `:Undotree` 看树形图，交互式选

5. 危险操作
   - `:undo! {N}`：跳到 N 并丢弃当前分支后续历史，不可逆，仅用于真的不想要那条分支时
   - `:setlocal undolevels=-1` + 一次空改动：彻底清空 undo（见 `:h clear-undo`），用于「这段历史不希望被 undofile 持久化」

## plugin: abolish

> 面向“词及其变体”的查找、替换 / 转换能力

`变体`有两层：flag `I` 可禁用默认大小写变体
- 默认大小写变体：3 种 case 变体：全小写、首字母大写、全大写
- `{}` 控制词形 / 拼写变体：展开多个候选形式，再套默认大小写变体

1. 增强搜索、替换：
   - `:S/box{,es}/`
   - `:S /box{,es}/ *.txt`：带文件参数时走 `:grep`，用于跨文件搜索，结果进 quickfix
   - `:%S/box{,es}/bag{,s}/g`：当前 buffer 内替换
2. 缩写、自动纠错：本质上也是一种替换，区别在于`输入时自动触发`
3. 命名风格转换：`cr` mapping，见 `:h abolish-coercion`
