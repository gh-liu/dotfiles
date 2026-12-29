# Vim 插件的命名与代码组织

给一个名字之前，先确定两件事。**谁会通过这个名字找到代码？谁会在插件升级后继续使用它？**

- Vim 按函数名查找 autoload 实现时，名字和文件路径必须匹配。例如 `dispatch#rex#handle()` 的定义必须在 `autoload/dispatch/rex.vim`。
- 用户、配色方案或其他插件会引用的名字，发布后要考虑兼容性。例如命令、`<Plug>`、选项、事件和高亮组。
- 只有当前脚本使用的函数和状态，留在 `s:`。移到另一个文件会改变它们的可见范围。

本文以传统 Vimscript 为例。**Vim 规则**来自 Vim 9.1 help，违反后可能报错、加载不到或改变行为。**建议**是从 tpope 插件和本仓库提炼的默认做法。Vim9 script 的脚本作用域规则不同；查阅 Vim 9.1 的 `usr_51.txt`（如 `:help write-plugin`）时注意其中示例已改用 Vim9 语法。

## 1. 一个插件名，几种拼法

假设仓库叫 `vim-quotelines`。选 `quotelines` 作为统一前缀，尽量让用户从命令名就能猜出相关文件、配置和帮助标签。下面是各类名字的写法，按需选用。

| 对象                 | 推荐写法                                                                              | 约束和理由                                                                                                                       |
|----------------------|---------------------------------------------------------------------------------------|----------------------------------------------------------------------------------------------------------------------------------|
| 仓库、入口、帮助文件 | `vim-quotelines`、`plugin/quotelines.vim`、`doc/quotelines.txt`                       | `vim-` 是仓库命名惯例。入口文件名可以独立选择，用同一个词方便查找                                                                |
| 加载标记             | `g:loaded_quotelines`                                                                 | `:help write-plugin` 建议用 `g:loaded_` 加脚本名。按 `exists()` 判断时，预设为 `0` 也会跳过加载                                  |
| 用户命令             | `:QuoteLines`、`:QuoteLinesClear`                                                     | 必须 ASCII 大写字母开头，后面只允许 ASCII 字母和数字。多条相关命令共用前缀，便于 `:command QuoteLines` 列出整组                  |
| 普通全局函数         | `QuoteLinesStatus()`                                                                  | 传统 `:function` 定义的普通全局函数须以大写字母开头。加插件前缀，避免 `Status()` 这类共享名称                                    |
| 按需加载函数         | `quotelines#apply()`、`quotelines#format#apply()`                                     | `#` 前的各段决定文件路径，最后一段是函数名。每段只能含 ASCII 字母、数字和 `_`（不能用 `-`），首字母可小写，大小写和路径保持一致 |
| 脚本私有函数、变量   | `s:Parse()`、`s:cache`                                                                | 当前脚本内可见。无需再写 `s:QuoteLinesParse()`。私有函数首字母大小写是风格选择                                                   |
| 用户配置             | `g:quotelines_prefix`、`b:quotelines_prefix`                                          | 同一选项用同一后缀。若支持局部覆盖，说明读取顺序和默认值                                                                         |
| 可映射动作           | `<Plug>(quotelines-toggle)`                                                           | `<Plug>` 后的名字由插件选择。插件前缀避免重名；闭合括号充当定界符，防止 `hasmapto()` 子串误判和兄弟映射的前缀歧义                |
| 自动命令组           | `augroup quotelines`                                                                  | 组名区分大小写，不能含空白，`end`（不区分大小写）保留用于切回默认组。避免与事件名同名                                           |
| 对外事件             | `User QuoteLinesChanged`                                                              | `User` 是 Vim 事件，`QuoteLinesChanged` 是插件约定的匹配名。文档说明触发时机和可读取的状态                                       |
| 高亮组               | `QuoteLinesMarker`                                                                    | 按语义命名。用 `highlight default link QuoteLinesMarker Comment` 提供默认样式，保留已有设置                                     |
| 帮助标签             | `*quotelines.txt*`、`*:QuoteLines*`、`*g:quotelines_prefix*`、`*quotelines-mappings*` | 命令和变量沿用原名。主题标签加前缀，避免 `*settings*` 等通用词                                                                   |

查阅 `:help user-cmd-ambiguous`、`:help local-function`、`:help internal-variables`、`:help autoload`、`:help :augroup`、`:help User`、`:help group-name`、`:help :hi-default` 和 `:help help-writing`。

### 命令名最容易踩的三个坑

1. **仓库名可以有 `-`，命令名和 autoload 路径不能有。** `:command quoteLines …` 报 `E183`，`Quote_Lines` 和 `Quote-Lines` 报 `E182`；`autoload/quote-lines.vim` 也无法定义 `quote-lines#apply()`（`E128`）。Vim 9.1 保留 `:Next` 和 `:X`；Neovim 已移除 `:X`，兼容两端时仍应同时避开这两个名字。
2. **缩写取决于当前加载的命令集合。** 只有 `:QuoteLines` 时，`:QuoteLi` 能用。加上 `:QuoteList` 后就有歧义。脚本和映射写全名。检查完整命令用 `exists(':QuoteLines') == 2`，返回 `1` 表示前缀匹配，`3` 表示匹配多个用户命令；因此检查短别名要用 `exists(':S') != 2`，不能写成 `!exists(':S')`（已有 `:Subvert` 时它会返回真值 `1`）。
3. **短别名有独立的冲突策略。** `command!` 可以覆盖已有命令。对可选短名，已有同名命令就让给用户。如果不打算覆盖其他脚本的主命令，用 `command` 让冲突可见。加载标记只能防止自己的入口重复执行。

[vim-abolish](https://github.com/tpope/vim-abolish/blob/dcbfe065297d31823561ba787f51056c147aa682/plugin/abolish.vim#L621-L631) 用 `command!` 定义 `:Subvert`，只在 `exists(':S') != 2` 时补 `:S`。[vim-fugitive](https://github.com/tpope/vim-fugitive/blob/3b753cf8c6a4dcde6edee8827d464ba9b8c4a6f0/plugin/fugitive.vim#L547-L550) 对 `:Git` 和 `:G` 也做了同样区分。参见 `:help :command` 和 `:help exists()`。

## 2. 文件放在哪里，由加载时机决定

| 代码需要何时生效         | 路径                             | 放什么，容易错在哪里                                                                                                                   |
|--------------------------|----------------------------------|----------------------------------------------------------------------------------------------------------------------------------------|
| 正常启动时               | `plugin/quotelines.vim`          | 注册命令、映射、事件，必要时提供全局函数。Vim 会递归加载 `plugin/**/*.vim`，放在 `plugin/lib/` 的辅助脚本也会执行                      |
| 第一次调用函数时         | `autoload/quotelines.vim`        | 定义 `quotelines#apply()` 及其 `s:` 辅助函数。入口里立即调用它，启动时就会加载这个文件                                                 |
| 单独加载一个后端时       | `autoload/quotelines/format.vim` | 定义 `quotelines#format#apply()`。多一层目录就多一段 `#` 前缀                                                                          |
| 识别文件类型时           | `ftdetect/notes.vim`             | 根据文件名或内容设置 `'filetype'`。不覆盖已有类型时用 `:setfiletype`；脚本已在 `filetypedetect` 组内执行，不要再套 `augroup`           |
| 加载某类文件的行为时     | `ftplugin/notes.vim`             | 主 ftplugin 设置 `b:did_ftplugin`；选项用 `setlocal`，命令、映射和自动命令限制在当前 buffer。需要启用 filetype 插件加载                |
| 给已有文件类型追加行为时 | `after/ftplugin/markdown.vim`    | 让默认脚本先执行。不要因为 `b:did_ftplugin` 已存在就退出。向 `b:undo_ftplugin` 追加前先检查 `exists('b:undo_ftplugin')`，保留上游内容 |
| 常规启动插件加载后       | `after/plugin/quotelines.vim`    | 多用于个人配置或跨插件集成（独立分发插件通常不放这里）。运行时另行延迟加载的依赖仍需单独处理                                           |
| 用户查询帮助时           | `doc/quotelines.txt`             | 首行用文件名标签和简述。新增或改名后用 `:helptags` 更新索引                                                                            |

**两类路径最容易混淆。** `plugin/quotelines.vim` 的文件名主要服务于人，Vim 会扫描整个目录。`autoload/quotelines.vim` 的路径参与函数查找。改名时函数前缀、调用方和文件路径要一起改。找不到定义时常见 `E117`，把带 `#` 的函数定义放进不匹配的脚本会报 `E746`。

`ftplugin/` 还有自己的匹配规则。对 `notes` 文件类型，`ftplugin/notes.vim`、`ftplugin/notes_extra.vim`、`ftplugin/notes/extra.vim` 都能匹配。`ftplugin/notes-extra.vim` 不属于这三种形式。追加脚本若需要独立的防重标记，用自己的 `b:did_quotelines`，避免拦截主 ftplugin。

查阅 `:help load-plugins`、`:help autoload`、`:help ftdetect`、`:help ftplugin-name`、`:help write-filetype-plugin`、`:help undo_ftplugin` 和 `:help after-directory`。

## 3. 什么时候值得拆文件

**默认把只被一个入口使用的逻辑留在同一脚本，函数用 `s:`。** 出现不同的加载时机、独立的可选后端，或确实需要跨脚本调用时再拆。拆出去的每个 `#` 函数都多占用一个全局名字，原脚本的 `s:` 也不能直接共享。

| tpope 插件                                                                                                                          | 实际组织                                                                                                                                                                               | 适用场景                                                 |
|-------------------------------------------------------------------------------------------------------------------------------------|----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|----------------------------------------------------------|
| [vim-obsession](https://github.com/tpope/vim-obsession/blob/dad3b5a1f9b661e27cb77fc69308287349d3cf30/plugin/obsession.vim#L6-L136)  | 同一个 `plugin/obsession.vim` 里有 `:Obsession`、`s:dispatch()`、`s:persist()`、`ObsessionStatus()` 和事件组                                                                           | 命令和事件操作同一份状态，只有状态查询函数需要给外部调用 |
| [vim-tbone](https://github.com/tpope/vim-tbone/blob/79d28199d5edf70337957e13942b5d970755d943/plugin/tbone.vim#L12-L26)              | 入口注册 `:Twrite` 和补全，[autoload/tbone.vim](https://github.com/tpope/vim-tbone/blob/79d28199d5edf70337957e13942b5d970755d943/autoload/tbone.vim#L330-L379) 负责处理文本和调用 tmux | 命令需要早注册，具体工作可以等调用或补全时再加载         |
| [vim-dispatch](https://github.com/tpope/vim-dispatch/blob/a2ff28abdb2d89725192db5b8562977d392a4d3f/autoload/dispatch.vim#L411-L431) | `autoload/dispatch.vim` 选择后端，`autoload/dispatch/{handler}.vim` 各自实现同名的 `handle` 函数                                                                                       | 各后端独立，可按名字选择和扩展                           |
| [vim-repeat](https://github.com/tpope/vim-repeat/blob/65846025c15494983dafe5e3b46c8f88ab2e9635/autoload/repeat.vim#L48-L70)         | 只提供 `autoload/repeat.vim`，其他插件调用 `repeat#set()` 时加载                                                                                                                       | 调用方已经有入口，库本身无需再提供启动命令               |

### 单文件内怎么排

可以沿用 Obsession 的顺序，让读者从公开入口一路读到具体实现。

1. 文件头写用途和依赖，紧接着检查加载标记和必要能力。全局入口用 `g:loaded_…`，每个 buffer 都要执行的初始化不能用全局标记挡住。
2. 把命令声明放在一起。范围、参数、补全和 `!` 在声明处可见，实际处理交给函数。
3. 按功能把入口函数和它调用的私有函数放在一起。只用一次的局部变量留在函数里，多次调用需要共享的状态靠近管理它的函数。
4. 集中注册事件，便于核对哪些回调会自动运行、哪些条件会触发它们。

这是阅读顺序上的建议。真正影响执行的是**调用时间**。声明 `command QuoteLines call s:Apply()` 时，函数可以写在后面。脚本顶层直接执行 `call s:Apply()` 时，函数在那一行就得已经定义。

### 本仓库为什么有 `autoload/dispatch/rex.vim`

```text
lua/liu/pack.lua                   vim.g.dispatch_handlers = { "rex", "tmux", … }
        ↓
vim-dispatch/autoload/dispatch.vim  call('dispatch#'.handler.'#handle', [request])
        ↓  handler = 'rex'
autoload/dispatch/rex.vim          dispatch#rex#handle(request)
                                   ├─ s:write_launcher()   私有
                                   └─ s:block_id()         私有
```

[配置](../lua/liu/pack.lua#L693-L694)给出 `rex`，[上游调度器](https://github.com/tpope/vim-dispatch/blob/a2ff28abdb2d89725192db5b8562977d392a4d3f/autoload/dispatch.vim#L411-L431)按字符串拼出函数名，Vim 再按函数名找到[本仓库的实现](../autoload/dispatch/rex.vim#L49-L102)。这里有两层约束。

- **Vim 规定** `dispatch#rex#handle()` 对应 `autoload/dispatch/rex.vim`。
- **Dispatch 规定** 后端入口叫 `handle`，接受一个请求。返回 `0` 时调度器可以继续尝试下一个后端。把它改成 `dispatch#rex#run()` 仍符合 Vim 的路径规则，但调度器找不到它。

所以改动 `s:block_id()` 只需检查当前脚本。改动 `rex` 需要同时检查配置、路径和函数前缀。只搜索完整的 `dispatch#rex#handle` 会漏掉动态调用方。

## 4. 作用域和接口怎么选

### 状态跟着谁走

| 状态属于谁           | 作用域                                | 例子                                                             |
|----------------------|---------------------------------------|------------------------------------------------------------------|
| 本次函数调用         | 参数 `a:`，局部变量 `l:` 或函数内裸名 | `a:request`、`let result = []`                                   |
| 当前脚本，跨调用保留 | `s:`                                  | 各次调用共享的 `s:waiting`                                       |
| 当前 buffer          | `b:`                                  | `b:quotelines_prefix`，同一 buffer 在两个窗口里共享              |
| 当前窗口或标签页     | `w:`、`t:`                            | 当前窗口的显示偏好、当前标签页的任务状态                         |
| 整个编辑器           | `g:`                                  | 用户设置的 `g:quotelines_prefix`、入口标记 `g:loaded_quotelines` |

普通变量名用字母、数字和下划线，不能以数字开头。传统 Vimscript 在脚本顶层写 `let cache = {}` 会创建全局变量。在函数里写同一句才是局部变量。`s:` 只隔离脚本，不隔离 buffer。把“当前文件的选择”放进 `s:last_target`，切换文件后就可能沿用另一个文件的选择。参见 `:help variable-scope`。

[vim-sleuth](https://github.com/tpope/vim-sleuth/blob/be69bff86754b1aa5adcbb527d7fcd1635a84080/plugin/sleuth.vim#L544-L554) 读取 `sleuth_neighbor_limit` 时按 buffer、全局、默认值的顺序查找。相同模式可以写成 `get(b:, 'quotelines_prefix', get(g:, 'quotelines_prefix', '> '))`。这保留了用户显式指定的空字符串。

### 哪些名字要承诺兼容

`#` 表示 Vim 如何加载函数。**一个函数能被外部调用，不足以说明插件作者承诺兼容它。** [Fugitive 的 API 说明](https://github.com/tpope/vim-fugitive/blob/3b753cf8c6a4dcde6edee8827d464ba9b8c4a6f0/doc/fugitive.txt#L693-L701)明确把支持范围指向入口脚本中的注释。例如 [FugitiveHead()](https://github.com/tpope/vim-fugitive/blob/3b753cf8c6a4dcde6edee8827d464ba9b8c4a6f0/plugin/fugitive.vim#L229-L251) 说明了参数和返回值，内部再调用 `fugitive#Head()`。给外部调用者写文档时，也应明确推荐哪一层。

映射和事件同样有两层名字。本仓库的 [after/plugin/fudiff.vim](../after/plugin/fudiff.vim#L782-L797) 同时展示了两种边界。

- 用户映射到 `<Plug>(fudifftool-from-list)`。映射内部的 `<SID>QfDifftoolCmd()` 指向当前脚本的 `s:QfDifftoolCmd()`。`:command` 和 `:autocmd` 保留脚本上下文，可以直接调用 `s:`；映射在脚本外展开，必须用 `<SID>`。改私有函数名时保留 `<Plug>`，用户的按键就不用跟着改。
- `augroup Fudiff` 管理本插件的监听器。`User FugitiveChanged` 是上游发出的事件。清理时只清自己的组。若同一组为多个 buffer 分别注册监听器，在组内用 `autocmd! * <buffer>` 只清当前 buffer 的规则。直接 `autocmd!` 会把组内其他 buffer 的规则也删掉。

如果插件提供默认按键，分开检查两件事：`hasmapto('<Plug>(quotelines-toggle)', 'n')` 检查用户是否已为动作绑键，`empty(maparg('<Leader>q', 'n'))` 检查候选按键在普通模式下是否为空（`maparg()` 返回字符串，不能写成 `!maparg(...)`，否则非数字字符串会被当作 `0` 导致误判）。绑定到 `<Plug>` 必须用递归映射（如 `nmap` 而非 `nnoremap`），否则 `<Plug>` 不会被展开。若希望冲突时报错而非静默跳过，可用 `<unique>`。参见 `:help using-<Plug>`、`:help hasmapto()`、`:help maparg()` 和 `:help autocmd-buflocal`。

## 5. 提交前检查

- [ ] 新增的全局名字能看出归属吗？有没有本可留在 `s:` 的函数、顶层裸变量或不必要的短命令？
- [ ] 只给一种文件类型用的选项、命令、映射和自动命令，是否分别用了 `setlocal`、`-buffer` 和 `<buffer>`？切换文件类型后能否通过 `b:undo_ftplugin` 清理？
- [ ] `:scriptnames` 在第一次调用前后是否符合预期？入口有没有提前调用按需加载的函数？
- [ ] 用 `:verbose command QuoteLines`、`:verbose nmap <Plug>(quotelines-toggle)`、`:verbose autocmd quotelines` 检查来源，是否覆盖了其他脚本的定义？
- [ ] 改名时是否查过用户配置、帮助标签、按字符串拼出的调用和下游插件？要保留的旧名是否有兼容入口？

本仓库把个人工作流放在 `after/plugin/`，文件类型定制放在 `after/ftplugin/`，沿用上游扩展协议时按协议选择路径。参见 [README](../README.md#directory-structure)。上文 tpope 源码链接固定到 [nvim-pack-lock.json](../nvim-pack-lock.json) 中的提交。
