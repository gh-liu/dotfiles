# pi agent

## session, tree

| 概念             | 推荐理解                                 |
|------------------|------------------------------------------|
| session          | 一个主线任务的工作空间                   |
| session 的主路径 | 已确认的事实、决策与实现进展             |
| /tree 产生的旁支 | 服务于同一目标的探索、调查、实验、review |
| /fork、/clone    | 继承已有背景，另起一条独立推进的工作线   |

其中 /fork 与 /clone 的区别主要是从哪里继承：

- /fork：回到过去某次提问前，换一种要求重新走。 例如：“之前决定用 Redis，现在改成 PostgreSQL，重新设计。”
- /clone：保留当前已经走到的状态，从这里分出去。 例如：“方案已确定，原会话继续实现；新会话基于这些结论编写迁移方案。”

这段工作是为了回到原目标继续推进，还是要独立推进、独立收尾？

- 要回来 → 优先 /tree。
- 要独立推进 → 优先 /fork 或 /clone。
- 与原任务基本无关，也不需要继承背景 → 直接新 session，避免带入无关上下文。

## prompts

本地 Prompt 模板位于 `agent/prompts/`，文件名即 `/` 命令名。各模板的用途、示例与参考资料见 [agent/prompts.md](agent/prompts.md)，何时该写 Prompt 见 [agents/README.md](../agents/README.md) 第 2 节。

### 编写约束

- **frontmatter**：`description` 用一句话说明产出与读写边界，显示在命令补全中，[`agyprompts`](../bin/agyprompts) 也用它生成 Antigravity CLI 的 skill 描述。Prompt 名称 `plan` 在 Antigravity 中映射为 `/implementation-plan`，避免与内置 `/plan` 冲突。`argument-hint` 中可选参数写 `[...]`，必填参数写 `<...>`。
- **首行**：`<动作>: ${@:-<无参数时的默认目标>}`，默认目标指向当前会话中最近的相关对象。只用 `${@:-default}` 这一种参数展开，`agyprompts` 仅转换这种写法。
- **正文三段**：`Strategy` 只写动作本身、必要前提与缺失时的停止条件；`Output` 写最小交付骨架；`Boundary` 用一行写读写与决策边界。
- **薄入口解耦**：具体分析、评分、评审与验证方法由 L2 Skill 通过描述语义路由承担；Prompt 不硬编码 Skill 名称，也不在模板中重复展开方法细则。
- **生效**：修改后在活动会话中执行 `/reload`；运行 `make agy-prompts` 同步到 Antigravity CLI。

## extensions

本仓库维护的 Pi 扩展位于 `agent/extensions/`（每个子目录为独立 npm 包；[Pi extension API documentation](https://pi.dev/docs/latest/extensions)）：

| Extension                                             | Purpose                                                        |
|-------------------------------------------------------|----------------------------------------------------------------|
| [auth](agent/extensions/auth/README.md)               | 启动 Pi 会话时导入 Codex OAuth 凭证。                          |
| [status](agent/extensions/status/README.md)           | 在底部状态栏显示活动状态、模型、token 用量、费用与上下文占比。 |
| [subagent](agent/extensions/subagent/README.md)       | 将有界任务委派给全新隔离的 Pi 会话并返回交接结果，另提供提示词只读的事实收集工具 `scout` 与专家顾问 `oracle`。 |
| [sessions](agent/extensions/sessions/README.md)       | 按目录与标题检索已保存的 Pi 会话。                             |
| [ask](agent/extensions/ask/README.md)                 | 以内联步进交互向用户提出 1–5 个结构化选择题并无框回放问答结果。|
| [timing](agent/extensions/timing/README.md)           | 在模型上下文中标注工具耗时、距最近用户输入和上次助手文字回复的时间。     |
| [extract](agent/extensions/extract/README.md)         | 在 `codemode` 中对给定文本做单次无状态抽取，返回校验后的 JSON 或浓缩文本。 |

### 编写约束

- **渐进式披露模式（Tool Companion Doc vs. Skill）**：Tool `README.md` 与 L2 Skill 同属“常驻短路由 + 按需 `read` 正文”机制，按**有无宿主 Tool**分落点——绑定专属 Tool 的随工具放同目录 `README.md`（1 对 1 路由、不占 `<skills>` 槽位、随工具同生共死）；无专属 Tool 的跨工具方法论或外部 CLI 放 L2 Skill。
- **Custom Tool 字段分工与重要性（不复述、不脱节）**：

  | 字段 / 文件                   | 注入位置与生命周期                                                                                           | 职责与重要性                                                                                                                                                                                                                   | 编写约束                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
  |-------------------------------|--------------------------------------------------------------------------------------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
  | `promptSnippet`               | 默认 system prompt `<tools>` 的一行目录（仅 active 时出现；**不填则省略**）                                  | **决定模型能否在系统提示里看见该工具**（opt-in）。                                                                                                                                                                             | 只写一句短目录，说明核心用途和最关键边界；不放触发策略、参数、其他工具路由或实现细节。                                                                                                                                                                                                                                                                                                                                                                                 |
  | `promptGuidelines`            | 默认 system prompt `<rules>` 的平铺条目（仅 active 时出现，随 `excludeTools` / `setActiveTools()` 自动启停）；未声明在顶层的 `codemode` / `deferred` 工具还会附带进 `<codemode>` 区段、`api()`、`describeTool()` 与 `ALL_TOOLS` 声明 | **决定模型是否主动调用该工具的核心杠杆**；相比写进 `APPEND_SYSTEM.md`，不会污染禁用该工具的子会话，也避免双源漂移。                                                                                                            | **无工具名前缀**：每条必须显式点名工具（优先放句首，如 `Use scout ...`，禁止写 `Use this tool when...`）；只写该工具的触发策略、工具选择和关键红线。凡只在该工具 active 时才有意义的规则，优先放这里；只有跨工具、跨会话都适用的原则才放 `APPEND_SYSTEM.md`。                                                                                                                                                                                                                                                                                             |
  | `description`                 | 工具 JSON 声明（模型调用时的完整说明）                                                                       | **常驻路由与契约摘要**，在调用决策时提供范围、排除项与按需文档指针。                                                                                                                                                           | 不含路径控制在 `200–400` 字符内：① 祈使句说明做什么与关键副作用/信任边界；② `Use when/for ..., rather than ...` 写触发条件与负向排除；③ 同目录 `README.md` 路由——已将关键边界前置到常驻描述与 `promptGuidelines` 的工具写非阻塞指针 `Reference: <readmePath> (...)` 按需查阅，避免强制预读阻碍正常调用；仅首次调用必须知晓非常规返回或强前置风险语义时才写 `Read <readmePath> before first use for ...`（列出的每一项主题必须在 `README.md` 中有对应正文）。 |
  | `parameters` / `outputSchema` | 工具 JSON Schema（常驻硬契约）                                                                               | 字段类型、枚举、必填、默认值与一句话说明。                                                                                                                                                                                     | 参数唯一真相源，`README.md` 不再抄写参数表或枚举清单。                                                                                                                                                                                                                                                                                                                                                                                                       |
  | 同目录 `README.md`            | 按需 `read`（不常驻上下文）                                                                                  | 只写 schema 表达不了的两类信息：① **运行时硬边界**（偏 `tactic`：截断上限、信任继承、并发/无续聊、特殊回退/报错语义、外部配置格式）；② **仅绑定该工具的调用判断**（工具级 `practice`：何时调 vs 不调、高质量输入写法与反例）。 | 不混入跨工具通用方法论（归 L2 Skill）或纯人类/UI 实现细节（按键表、折叠行数、测试命令）；实现设计、UI 交互和模块关系另放同目录 `DESIGN.md`；`description` 承诺的每项主题必须在 `README.md` 中有对应正文。                                                                                                                                                                                                                                                                                                       |

- **注册、激活与 `exposure` / `defaultActive` / `setActiveTools()`**：
  - **动态注册与即时生效**：`pi.registerTool()` 在扩展加载期与运行期（`session_start`、命令或事件回调）均可调用，新工具立即刷新进当前会话并出现在 `pi.getAllTools()`，无需 `/reload`。
  - **默认激活规则**：注册工具默认即激活，**除非**显式设置 `defaultActive: false`，或使用 `direct` / `model-only` 之外的 `exposure`。
  - **运行期启停（`pi.setActiveTools()`）**：运行期可按会话环境动态启用或停用工具（含动态注册工具），同步增删其工具声明、`<tools>` 的 `promptSnippet` 与 `<rules>` 的 `promptGuidelines`（例如 `ask_question` 在 `session_start` 检测到非 TUI 模式 `ctx.mode !== "tui"` 时自动停用）。
  - **`exposure` 按发现性与调用路径选择**：
    - `direct`（注册即激活，模型直调 + `codemode` 可调）：需要模型主动感知并优先选用的常规工具（配合简短 `promptSnippet` 进入 `<tools>` 列表，通过精简描述控制常驻 token，而不是靠 `deferred` 隐藏）；
    - `model-only`（注册即激活，仅模型直调、不可被脚本嵌套调用）：编排类或交互类工具（如 `subagent`、`scout`、`oracle`、`ask_question`）；
    - `codemode`（注册后不激活顶层声明，但始终可从脚本调用并列在系统提示的 `<codemode>` 区段中）：面向脚本组合的辅助工具；
    - `deferred`（不常驻顶层工具列表或系统提示的 `codemode` 单工具清单，仅列所属命名空间；顶层可用 `tool_search` 按需发现，脚本内可用 `await api("exa")` 查看命名空间的工具签名或用 `await api({ query, namespace })` 搜索）：适合低频或已有明确检索入口的工具；
    - `hidden`（已注册但不可达，`setActiveTools()` 亦不会激活）。

## 模型能力与 thinking level

- `settings.json` 的 `thinkingLevel` 是意图值；Pi 优先向上选择可用级别。`group/scout` 当前只声明 `xhigh` 与 `max`，所以当前配置里的 `low` 实际按 `xhigh` 运行。该能力由 magpie 路由组成员的 effort 决定。
