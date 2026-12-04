# neovim config

Requires Nvim `v0.13.0`

## 7 habits of effective text editing

1. 快速移动(Moving around quickly): hlsearch可视化搜索、hjkl、mark、%...
2. 不要重复(Don't type it twice): 补全、abbr缩写、宏、dot重复命令...
3. 错误时就修复它(Fix it when it's wrong): spell拼写检查、abbr纠正拼写错误...
4. 文件很少单独出现(A file seldom comes alone): grep跨文件搜索 + qf调整修改
5. 协同工作(Let's work together): 善用`!cmd`或`%!filter`、管道等与外部工具配置
6. 文本是有结构的(Text is structured): 正则pattern、`matchit`、`treesitter`...
7. 快速更新(Sharpen the saw): 定义审视工作流，优化重复操作

核心思想：发现低效 → 找到更好的方式 → 养成习惯，循环迭代

1. 发现效率低的地方: 找到浪费时间的点
2. 寻找更高效率的方法：在线帮助文档、搜索引擎
3. 将第2中寻找到的方法变成习惯：不断提高

### links

1. https://www.moolenaar.net/habits.html
2. https://www.moolenaar.net/habits_2007.pdf
3. https://www.youtube.com/watch?v=p6K4iIMlouI

## How I Use NVim

- **Command > Map**: 优先用命令而非映射（可发现、可脚本化、可组合）
- **Trust > Prompt**: 信任用户而非防御性提问（Vim只在不可逆时提示）
- **Minimal Intervention > Maximum Power**: 工具克制，用户掌控

本质：显式优于隐式，可发现优于隐藏。

### 事后录宏

- 完成一组操作后，按 `N<leader>@`，将最近 N 个可重放动作送入命令窗口；最多保留 20 个动作。这里一个动作指一个 CmdAtom，例如一次完整插入，而不是一个按键。
- 在命令窗口修改 `vim.g.atom_macro` 的步骤，按 `<Enter>` 保存（不会立即重放），`:q` 取消。`<Esc>`、`<CR>` 等特殊键以可编辑的键名显示。
- 不带计数按 `<leader>@` 重放已保存的宏；当前 leader 是 Space，例如 `3 Space @` 编辑最近三步，`Space @` 重放。
- 不记录宏管理操作、命令窗口编辑和无法重放的动作。其他移动、修改、撤销等动作都会占用历史步骤，需要时从草稿中删除。
- 宏仅保存在当前 Neovim 会话中，不持久化。传统 `q` 宏和 Normal `.` 的行为不变。
- 进入 Insert 模式或触发 `CursorHold` 时自动清除搜索高亮，不注入按键，避免干扰 CmdAtom；再次搜索会恢复高亮。

### Mermaid 预览与图片链接

- **本地浮窗预览（`:MermaidPreview`）**：将光标放到任意 Mermaid 围栏代码块内执行 `:MermaidPreview`，异步调用本地 `selkie` 渲染 PNG 并通过 Neovim 内置 `vim.ui.img`（Kitty Graphics Protocol）在居中浮窗中展示；按 `q`、`<Esc>` 或离开浮窗时自动清理图片，相同内容与主题的结果会在当前会话中缓存。
- **浏览器链接兜底**：Markdown 中的 Mermaid 围栏代码块会在开头的 `mermaid` 文本上设置 URL extmark，显示为下划线；编辑后自动更新，删除代码块时清理。
- 使用 decoration provider 的 `on_win` 驱动更新，以 buffer 的 `changedtick` 缓存结果；没有编辑事件监听，未显示的 buffer 在下次显示时更新。保留持久化 extmark，使内置 `gx` 能在重绘之外查询 URL。
- 支持反引号和波浪线围栏，忽略其他代码块内嵌套的示例；目前不处理 blockquote（`>`）中的围栏。
- 在支持 OSC 8 的终端中使用终端的超链接点击手势打开图片，也可把光标放到 `mermaid` 上按 `gx`，由默认浏览器打开 SVG（通过 `mermaid.ink` 按需生成，打开链接时才会发送内容）。

回归测试（在 Neovim 配置目录运行）：

```sh
nvim --headless -u NONE -i NONE -l tests/mermaid.lua
```

### mini.files bookmarks

- `<leader>E` 从 cwd 打开，`<leader>e` 从当前文件附近打开；两者的持久化书签均按打开时的 cwd 隔离，不推断 Git root。
- `mA` 设置当前聚焦目录的书签，`` `A `` 跳转；仅持久化 `A-Z`，排除预设的 `C`（Neovim 配置目录）。
- 打开时恢复，关闭 explorer 时保存到 `stdpath("state")/mini-files-bookmarks/<cwd 的 SHA256>.json`；保存后可跨 Neovim 重启恢复。
- 多标签页关闭时仅合并本次新增或修改的书签，不用旧快照覆盖其他 explorer 的修改；同一书签被双方修改时，以后关闭者的修改为准。原子写入不提供多个 Neovim 进程同时写入时的锁保护。
- 设置后需先关闭 explorer 才会落盘；直接退出 Neovim、崩溃或强制终止前未关闭的新增书签不会保存。
- 已不存在的目录在恢复时跳过；损坏的 JSON 会提示警告，并禁用本次 explorer 的保存，避免覆盖原文件。

回归测试（在仓库根目录运行，需要已安装 mini.nvim）：

```sh
nvim --headless -u NONE -i NONE -l xdg_config/nvim/tests/mini-files-bookmarks.lua
```

## vimscript or lua

总方针：
- **按宿主插件对齐**：Lua 插件用 Lua 扩展，Vim 插件用 Vimscript 扩展
- **独立配置/内置扩展默认用 Lua**
- 遇到"更像`命令`语言的`纯声明`片段"，允许保留 Vimscript（或 `vim.cmd[[...]]`）

具体：
- 扩展 Vim 插件（如 `vim-fugitive`、`vim-dispatch`）：用 `Vimscript`
- 扩展 Lua 插件（如 `mini.files`）或编写独立模块/回调/闭包（LSP attach 等）：用 Lua
- 纯声明、短且稳定、无需复用（`:set`/`:hi`/简单 `:autocmd`）：用 `Vimscript`/`vim.cmd`

## How I Use Fold

> 使用哲学：折叠是工具而非默认。自动设置Treesitter/LSP的精确折叠方法，但默认禁用保持清爽，需要时手动启用。

**默认配置**
- 默认禁用（`foldenable = false`），全部展开（`foldlevelstart = 99`）
- 显示折叠列（`foldcolumn = "1"`）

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

> mini.diff 对比 working vs index，`[h` `]h` 移动，`gh` 推到 index，`gH` 以 index 为准（即丢弃）；不用 overlay 
> `:h diff-mode` 内建的 diff 能力: diffthis,diffoff; diffget,diffput; diffsplit, diffupdate, diffpatch 
> vim-fugitive 使用 vim diff 的能力，比较git任意Blob对象（即文件）

diffe.vim 日常工作流
refuge.vim git review

TODO: diffopt, diffanchors(Mark,Pattern,Visual,line)

### 高亮

- `DiffAdd` `DiffChange` `DiffDelete` `DiffText` 用 `bg`，表示整块 diff 区域或行内变更块
- `Added` `Removed` `Changed` 用 `fg`，表示增删改语义色，适合 signs、treesitter、文本标签等不该整块铺底色的场景
- mini.diff Gutter ( MiniDiffSignAdd MiniDiffSignChange MiniDiffSignDelete )
- treesitter ( @diff.plus @diff.minus @diff.delta )

## view, session

> `:h views-sessions`：
> View = 窗口快照（`'viewoptions'`）
> Session = 工作区快照（`'sessionoptions'`），Session 内含每窗口的 View

- **View（仅折叠）**：`mkview 9` / `loadview 9` 专用编号，`viewoptions=folds` 只存折叠；`BufWinLeave` 保存，`BufWinEnter` 用 `timer_start(0, …)` 延迟恢复
- **Session（vim-obsession）**：`sessionoptions -=buffers +=globals`；`:Obsess` 续写，`VimEnter` 空启动时自动 source 

## change

> operator + motion

y 复制(yank)
p 粘贴(paste)
d 删除(delete)
c 修改(change) Normal->Insert
r 替换(replace) Normal->Replace
gu/gU 大小写替换(upper)
gq/gw 格式化
<</>> 缩进
!外部命令过滤

可以使用"寄存器，读取/写入寄存器

:substitute 替换
:sort 排序
:uniq 去重

### gq, gw, =

`gq` 用于格式化文本，会优先使用 `formatexpr`、`formatprg` 或内建格式化。  
`gw` 也格式化文本，但只使用内建格式化，并尽量保留光标位置。  
`=` 只负责重新缩进，不会像 `gq`/`gw` 那样重排段落或注释内容。

内建格式化：按自身规则对段落/注释重新换行、续注释、保持缩进。

## pattern, search

- \c 忽略大小写
- \C 区分大小写
- \zs 设置匹配开始位置
- \ze 设置匹配结束位置
- `\<` 单词开头
- `\>` 单词结尾

## abbr, snippet

> https://vonheikemen.github.io/devlog/tools/using-vim-abbreviations

abbreviation: insert/command mode 里的轻量自动化机制；适合少量、高频、局部、能用`Vim 动作表达`的展开。

- 纠正输入习惯
- 可以放 Vim 特殊按键，比如 <CR>、<Tab>、<Left>、<Esc>、<C-o> 等；最好设计成带触发符号的短语，比如后缀带@
- 可以调用 Vim 的编辑能力，比如在 insert mode 临时执行一个 normal mode 命令
   * 不只是“文本替换”，变成输入上下文 + Vim motion + register + search + paste 的组合自动化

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
   - `u` / `<C-r>`：redo/undo 一步一步走主线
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
