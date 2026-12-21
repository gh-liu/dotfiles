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

`agent/prompts/` 下的一级 `.md` 文件会注册为 `/` 命令。说明与约束写在这里，不在该目录放 README。

各入口可以独立调用。除 `/verify` 可运行已授权的验收检查外，其余入口均为只读。省略宾语时按下表确定目标。

| 想确认什么 | Prompt | 交付与边界 | 默认目标（省略宾语时） |
|---|---|---|---|
| 我们理解一致吗？ | `/restate` | 复述目标、约束和已确认的验收标准，标明推断，不评价对错 | 当前会话正在讨论的主题 |
| 有哪些可行方案？ | `/explore` | 比较约束和取舍，不推荐或选型 | 当前会话最新的问题或需求 |
| 哪个方案更合适？ | `/score` | 核实硬约束后加权比较，证据充分且排名稳定时给出推荐，不实施 | 当前问题下讨论的候选方案 |
| 准备怎么做？ | `/plan` | 按改动规模列出实施范围、步骤和验证方法，不实施 | 当前会话最新敲定的解决方案 |
| 这样合理吗？ | `/review` | 判断是否合理，区分缺陷、待核实风险与偏好，多项发现保留编号，不动手改 | 当前会话最近讨论的相关想法、提案、结论、决定或成果；会话中无对象时才看工作区变更 |
| 成果达标了吗？ | `/verify` | 对照验收标准运行检查，逐项给出证据和结论，保留未验证项，不修复 | 当前会话最近讨论的相关成果或行为 |

### 使用习惯

- **随时核对理解或判断合理性**：讨论缓存过期时间时，`/restate` 说明哪些时效要求已确认、哪些只是推测；`/review` 判断提议的过期时间能否满足这些要求。两者都可指定主题。
- **选定方案**：需要备选方案时用 `/explore`，需要加权比较时用 `/score`。方案确定后，若想先审阅实施计划，再用 `/plan`。
- **直接交办**：明确的任务直接用自然语言提出，例如“修复这个问题并验证”。诊断、实现、测试和汇报不依赖专用命令。只想诊断或补测时，明确说“只查原因，不修改”或“只改测试，不改生产代码”。
- **指定审阅对象**：`/review 刚才的评分依据` 审阅会话中的判断，`/review <path>` 审阅文件现状，`/review changes in <path>` 或 `/review <git ref>` 审阅变更。调查较长时可用 `/tree` 旁支。
- **验收已有成果**：`/review 缓存设计` 判断失效机制是否合理。`/verify 缓存实现` 检查重复读取是否减少、更新后能否在约定时间内读到新值。只验证了前者时，后者仍为证据不足。任一必需条件明确失败，整体验收失败。全部必需条件通过，整体才通过。
- **验证权限**：检查产生的临时文件须隔离并清理。更新快照、修改项目文件与修复问题均不在验收范围内。涉及外部服务的操作须已有相应授权。

### 何时新增 Prompt

Prompt 约定一次任务委托。新增前，用一次正常调用和一次容易越界的调用回答四个问题。

1. **意图是否独立？** 这个命令表达的需求是否反复出现，且现有入口无法清楚表达？
2. **委托是否明确？** Agent 可以做到哪一步，哪些操作和决定仍需用户授权？
3. **交付是否可判断？** 用户如何判断本次委托已完成，前提缺失时还能得到什么？
4. **是否独立于具体方法？** 更换工具、模型或 Skill 后，用户要求的结果和边界是否仍然成立？

### 模板格式

所有模板统一采用轻量标签分节的固定 Markdown 骨架（frontmatter + 目标首句 + `Strategy:` / `Output:` / `Boundary:`）：

```markdown
---
description: <verb-first summary of the action>
argument-hint: "[<optional target>]"
---

<Command> [qualifier]: ${@:-<latest default target in the current session>}

Strategy:
- <Anchor to latest effective state; guard missing preconditions or target.>
- <How to execute and core criteria; inline conditional stops that change execution.>

Output:
- <Information priority and required decision elements; degraded output when preconditions fail.>

Boundary: <Side-effect and authority limits for this action.>
```

### 编写约束

- **`/动词 [宾语]` 语法与纯宾语参数**：命令名统一取单一动词，调用形式为 `/动词 [宾语]`，`argument-hint` 用方括号标注可选宾语（如 `"[idea, proposal, conclusion, or work product]"`）。由于正文首句通过 `${@:-...}` 在传参时会**整体替换**默认目标，`argument-hint` 只能放可直接充当该动词宾语的目标，不混入权重、标准等辅助修饰参数（避免只传修饰参数时顶掉默认会话对象）。需要作用到会话外目标时由调用方显式传参，不在模板内堆叠多级 Git 回退猜测逻辑。
- **锚定当前会话最新生效状态（`latest effective`）**：首句指定默认目标。`Strategy:` 须以该目标最新生效的要求、约束和契约为准，即使调用方显式传入宾语也不例外。
- **前提缺失时的处理**：
  - `/restate`：复述已知内容，标明缺失或模糊之处，不猜测。
  - `/explore`：没有具体问题或需求时，询问目标并停止。没有可确认的方案时，区分约束冲突和证据不足。
  - `/score`：缺少候选时先询问。已确认违规的方案说明理由后排除。硬约束待核实时说明缺少的证据，暂缓评分和排名。合格方案不足两个时不给出优胜者。
  - `/plan`：尚未敲定方案时不替用户选型。局部决策未定时，标出依赖并继续规划其余部分。
  - `/review`：对象有歧义时先询问。审阅想法、结论或现状不要求存在变更。仅审阅变更时，若指定 diff 为空或范围内没有工作区变更（含未跟踪文件），报告并停止。
  - `/verify`：对象不明确时先询问。没有验收依据时询问预期结果，不自定阈值。检查受阻时继续其他独立检查，并说明剩余缺口。
- **统一模板结构，聚焦单一能力**：每个模板只描述当前动作，以 `Boundary:` 结束。跨阶段授权遵循 [AGENTS.md 的决策边界](../agents/AGENTS.md#推进方式)。
  1. **任务目标（首句）**：首词即命令名（首字母大写），明确动作并绑定默认目标（`${@:-...}`）。命令名单独作动词时语义须与 `Boundary:` 一致：仅不够精确时在其后加限定短语（如 `Score and compare:`）；与边界冲突时改命令名（如隐含「修改」的 `fix` 改为只读的 `review`）。
  2. **执行策略与约束（`Strategy:`）**：规定如何执行及核心判准，与结果表述分离。前提不满足或触发异常时的**条件退化/停止分支**写在它影响的那一段，避免硬凑结论：改变执行方式的（如可行方案不足两个时不评分）紧贴 `Strategy:` 对应条目；改变交付内容的写在 `Output:`（见下条）。
  3. **执行结果（`Output:`）**：聚焦结果本身与核心决策要素，约束信息优先级而非死板排版格式；前提不满足时的降级输出（如证据不足时报剩余可能与下一步检查、决策模型失败时留空分数且不推荐）也写在这里。
  4. **任务边界（`Boundary:`）**：用一行声明当前阶段的红线，同时划清**副作用/写边界**（如 `Read-only for this step`）与**决策权/阶段边界**（如不替用户推荐、只总结不新开调查、只推荐不实现）。
- **保持独立，严守 L2/L3 分层并解耦底层 API**：正文内不硬编码其他 `/prompt` 名称（靠会话上下文自然衔接），不绑定或引用特定 Skill，不重复 `AGENTS.md` 已有的全局纪律（如保护无关未提交改动、引用证据），也不抄入工具沙箱的内部函数签名；独立于具体入口的通用工程方法论（如测试分层与断言设计、绘图选型与介质适配、代码审阅细则）沉淀到 L2 Skill，Prompt 只保留改变该入口行为、交付或边界的约定，避免双源维护。
- **单点声明，去除套话与段间重复**：每条约束或枚举只在生效的一段声明一次，不在 `Strategy:` 与 `Output:` 之间重复列举同一组状态或检查项；不写 `Keep it concise`、`Reason from first principles` 这类无判别力的口号式措辞，靠具体边界和输出优先级约束篇幅与分析深度。
- **结论面向人类可读（推理脚手架与输出分离）**：假设鉴别、必要性反问、量化打分等仅作为推理骨架；输出用直白工程语言先给结论再附证据，不暴露内部流程标签或模型协议字段。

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

接入 Magpie 时，Magpie 还会在 `agent/extensions/magpie.ts` 自动生成并维护托管扩展（为 `codemode` 注册 `magpie-systemone` 决策模型与 `magpie-images` 图像模型）；该文件随本地模型配置动态覆写，已纳入 `.gitignore`，不入库手工维护。

### 编写约束

- **渐进式披露模式（Tool Companion Doc vs. Skill）**：Tool `README.md` 与 L2 Skill 同属“常驻短路由 + 按需 `read` 正文”机制，按**有无宿主 Tool**分落点——绑定专属 Tool 的随工具放同目录 `README.md`（1 对 1 路由、不占 `<skills>` 槽位、随工具同生共死）；无专属 Tool 的跨工具方法论或外部 CLI 放 L2 Skill。
- **Custom Tool 字段分工与重要性（不复述、不脱节）**：

  | 字段 / 文件 | 注入位置与生命周期 | 职责与重要性 | 编写约束 |
  | --- | --- | --- | --- |
  | `promptSnippet` | 默认 system prompt `<tools>` 的一行目录（仅 active 时出现；**不填则省略**） | **决定模型能否在系统提示里看见该工具**（opt-in）。 | 一句话说清核心用途与关键边界（如 `prompt-enforced read-only`），不展开细节。 |
  | `promptGuidelines` | 默认 system prompt `<rules>` 的平铺条目（仅 active 时出现，随 `excludeTools` / `setActiveTools()` 自动启停） | **决定模型是否主动调用该工具的核心杠杆**；相比写进 `APPEND_SYSTEM.md`，不会污染禁用该工具的子会话，也避免双源漂移。 | **无工具名前缀**：每条必须显式点名工具（优先放句首，如 `Use scout ...`，禁止写 `Use this tool when...`）；只写触发策略与关键红线，不与 `APPEND_SYSTEM.md` 重复。 |
  | `description` | 工具 JSON 声明（模型调用时的完整说明） | **常驻路由与契约摘要**，在调用决策时提供范围、排除项与按需文档指针。 | 不含路径控制在 `200–400` 字符内：① 祈使句说明做什么与关键副作用/信任边界；② `Use when/for ..., rather than ...` 写触发条件与负向排除；③ 同目录 `README.md` 路由——已将关键边界前置到常驻描述与 `promptGuidelines` 的工具写非阻塞指针 `Reference: <readmePath> (...)` 按需查阅，避免强制预读阻碍正常调用；仅首次调用必须知晓非常规返回或强前置风险语义时才写 `Read <readmePath> before first use for ...`（列出的每一项主题必须在 `README.md` 中有对应正文）。 |
  | `parameters` / `outputSchema` | 工具 JSON Schema（常驻硬契约） | 字段类型、枚举、必填、默认值与一句话说明。 | 参数唯一真相源，`README.md` 不再抄写参数表或枚举清单。 |
  | 同目录 `README.md` | 按需 `read`（不常驻上下文） | 只写 schema 表达不了的两类信息：① **运行时硬边界**（偏 `tactic`：截断上限、信任继承、并发/无续聊、特殊回退/报错语义、外部配置格式）；② **仅绑定该工具的调用判断**（工具级 `practice`：何时调 vs 不调、高质量输入写法与反例）。 | 不混入跨工具通用方法论（归 L2 Skill）或纯人类/UI 实现细节（按键表、折叠行数、测试命令）；`description` 承诺的每项主题必须在 `README.md` 中有对应正文。 |

- **注册、激活与 `exposure` / `defaultActive` / `setActiveTools()`**：
  - **动态注册与即时生效**：`pi.registerTool()` 在扩展加载期与运行期（`session_start`、命令或事件回调）均可调用，新工具立即刷新进当前会话并出现在 `pi.getAllTools()`，无需 `/reload`。
  - **默认激活规则**：注册工具默认即激活，**除非**显式设置 `defaultActive: false`，或使用 `direct` / `model-only` 之外的 `exposure`。
  - **运行期启停（`pi.setActiveTools()`）**：运行期可按会话环境动态启用或停用工具（含动态注册工具），同步增删其工具声明、`<tools>` 的 `promptSnippet` 与 `<rules>` 的 `promptGuidelines`（例如 `ask_question` 在 `session_start` 检测到非 TUI 模式 `ctx.mode !== "tui"` 时自动停用）。
  - **`exposure` 按发现性与调用路径选择**：
    - `direct`（注册即激活，模型直调 + `codemode` 可调）：需要模型主动感知并优先选用的常规工具（配合简短 `promptSnippet` 进入 `<tools>` 列表，通过精简描述控制常驻 token，而不是靠 `deferred` 隐藏）；
    - `model-only`（注册即激活，仅模型直调、不可被脚本嵌套调用）：编排类或交互类工具（如 `subagent`、`scout`、`oracle`、`ask_question`）；
    - `codemode`（注册后不激活顶层声明，但始终可从脚本调用并列在 `codemode` 描述中）：面向脚本组合的辅助工具；
    - `deferred`（不常驻顶层工具列表或系统提示的 `codemode` 单工具清单，仅列所属命名空间；顶层可用 `tool_search` 按需发现，脚本内可用 `await api("exa")` 查看命名空间的工具签名或用 `await api({ query, namespace })` 搜索）：适合低频或已有明确检索入口的工具；
    - `hidden`（已注册但不可达，`setActiveTools()` 亦不会激活）。

### 安装与测试

各扩展目录均为独立 npm 包。使用 Node.js 24 及以上版本，在对应扩展目录（`agent/extensions/<name>/`）执行：

```sh
npm ci
npm test
```

`npm test` 会执行类型检查与 Vitest 单测。各包开发依赖固定在 Pi 1.10.0；运行时由 Pi 宿主提供 `pi-ai`、`pi-coding-agent`、`pi-tui` 与 `typebox` peer dependencies。

在 `agent/extensions/` 下可使用脚本统一升级全部扩展包的 Pi 依赖版本并运行各包测试：

```sh
./update-pi-deps.mjs           # latest version on npm
./update-pi-deps.mjs --from-pi # match local `pi --version`
./update-pi-deps.mjs --dry-run # preview changes only
```
