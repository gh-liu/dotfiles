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

`agent/prompts/*.md` 是可按需触发的阶段性控制点（`prompts/` 下的一级 `.md` 会直接注册为 `/` 命令，因此说明与约束记录在本文件，不在 `prompts/` 下放 README）：

| 阶段       | Prompt       | 职责                                                               | 默认目标（省略宾语时）                   | 写边界                             |
|:-----------|:-------------|:-------------------------------------------------------------------|:-----------------------------------------|:-----------------------------------|
| 状态对齐   | `/restate`   | 压缩重述目标、约束/不变量、方案进展与未决问题                      | 当前会话推进的任务状态                   | 只读（仅总结）                     |
| 问题与方案 | `/explore`   | 基于会话与代码约束发散候选方案并对比核心取舍                       | 当前会话最新的问题或需求                 | 只读（不推荐）                     |
| 方案收敛   | `/score`     | 过滤硬约束，按实测值与判断项评分，加权推荐                         | 当前会话最新需求/问题下讨论的候选方案    | 只读（只推荐）                     |
| 实现计划   | `/plan`      | 基于代码约束产出文件、接口、步骤与验证计划                         | 当前会话最新敲定的方向、方案或规格       | 只读（不实现）                     |
| 根因定位   | `/diagnose`  | 故障取证、竞争假设鉴别与根因定位                                   | 当前会话最新暴露的报错、失败或异常行为   | 只读（不修复）                     |
| 最小实现   | `/implement` | 按既定范围最小实现并完成针对性验证                                 | 当前会话最新敲定的方案、修复或修改项     | 仅改约定范围                       |
| 测试验证   | `/test`      | 复用或按合适分层补测可观测行为，必要时入口实测                     | 当前会话最新实现的能力或目标行为         | 仅改测试与 fixtures                |
| 代码审阅   | `/review`    | 审查指定代码或配置的现状，或审查变更及测试缺口                     | 当前会话或工作区的最新代码变更           | 只读                               |
| 交付提纯   | `/distill`   | 在隔离副本/worktree 中消融裁剪、原子拆分、独立验证与盲审并产出提案 | 当前会话或工作区的最新代码变更           | 原工作区只读（仅在隔离副本验证）   |
| 交付验收   | `/report`    | 核对实际改动与测试记录，对账需求约束并汇总实现、验证与落盘资产     | 当前会话最新完成的工作或任务变更         | 只读（不重跑测试、不代拍板）       |
| 周期复盘   | `/reflect`   | 审计近期提交、失败与修正，按三天法则缓冲教训并提议守卫测试或规则   | 当前仓库近期提交、失败记录与会话修正     | 只读（确认后再落盘）               |

### 常见工作流

按复杂度按需组合，不必每次走全套；上下文变长或切换思路前，可在任意节点插入 `/restate` 压缩对齐状态，大改动交付前可用 `/distill` 做隔离消融、原子拆分与独立盲审提案，收口前可用 `/report` 做零副作用验收对账。

```mermaid
flowchart LR
    E["/explore"] --> S["/score (可选)"] --> P["/plan"]
    E --> P
    D["/diagnose"] --> P
    D --> I["/implement"]
    P --> I
    I --> T["/test (可选)"] --> RV["/review"]
    I --> RV
    RV --> DS["/distill (大改动收口)"]
    RV --> RP["/report (验收对账)"]
    I -. "冲突停止" .-> E
    I -. "局部调整" .-> P
    T -. "暴露缺陷" .-> D
    RV -. "修复/简化" .-> I
    RV -. "补测" .-> T
```

- **方案未定型**：`/explore` → `/score`（难抉择时）→ `/plan` → `/implement` → `/test` → `/review`
- **方向已定、跨多文件**：`/plan` → `/implement` → `/review`
- **小而明确的改动**：`/implement` → `/review`
- **排障 / 修 Bug**：`/diagnose` →（复杂改动先 `/plan`）→ `/implement` → `/test` → `/review`
- **接手存量变更**：`/review <git ref>` 或 `/review changes in <path>` → 按需 `/implement` 或 `/test`
- **大改动交付提纯**：在 `/implement` 或多轮迭代后执行 `/distill`，在隔离副本中做消融裁剪、原子拆分与独立盲审，确认提案后再修改工作区
- **交付验收**：在 `/implement`、`/test` 或 `/review` 完成后执行 `/report`，零副作用核对需求、约束、验证结果与落盘资产

### 使用习惯

- **先只读、后修改**：问题未定型或根因未证实前，优先用只读入口（`/explore`、`/diagnose`、`/restate`、`/plan`）收敛共识，再进入 `/implement`。
- **把护栏留在入口**：通过 Prompt 的显式边界（只读 / 原工作区只读 / 只改测试 / 仅改约定范围）防止模型越界，比事后回滚成本更低。
- **旁支调查、主线收敛**：`/explore`、`/diagnose`、`/review` 等易产生大量中间读取的控制点适合放在 `/tree` 旁支，结论收敛后再回主路径推进 `/plan` 与 `/implement`。

### 模板格式

所有模板统一采用轻量标签分节的固定 Markdown 骨架（frontmatter + 目标首句 + `Strategy:` / `Output:` / `Boundary:` / `Continuation:`）：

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

Continuation: <When the result supports an already authorized next action, do it; otherwise state where to stop.>
```

### 编写约束

- **`/动词 [宾语]` 语法与纯宾语参数**：命令名统一取单一动词，调用形式为 `/动词 [宾语]`，`argument-hint` 用方括号标注可选宾语（如 `"[changes, git ref, or path]"`）。由于正文首句通过 `${@:-...}` 在传参时会**整体替换**默认目标，`argument-hint` 只能放可直接充当该动词宾语的目标，不混入权重、标准等辅助修饰参数（避免只传修饰参数时顶掉默认会话对象）。需要作用到会话外目标时由调用方显式传参，不在模板内堆叠多级 Git 回退猜测逻辑。
- **锚定当前会话最新生效状态（`latest effective`）**：长会话经多轮迭代后，早期需求、约束或故障可能已失效。默认首句统一绑定到当前会话的 `latest` 目标；受需求、硬约束、非目标或契约支配的阶段（如 `/explore`、`/score`、`/plan`、`/implement`、`/test`、`/review`、`/distill`、`/report`），须在 `Strategy:` 显式要求以当前会话最新生效的约束与契约为准——即使调用方显式传入宾语，也不丢失最新约束基线。
- **入口前置条件与缺失目标分级护栏**：在 `Strategy:` 开头明确前提不满足时的阻断动作，防止模型在前提未就绪时自行脑补、越权拍板或盲目改文件：
  - **强上游依赖或写操作阶段**（`/score` 需候选方案、`/plan` 与 `/implement` 需已敲定方向/方案、`/test` 需待测目标）：前置条件缺失时**明确拒绝并停止（`refuse and stop`）**，不自行编造方案、替用户选型或猜着改代码/测试。
  - **开放分析/取证入口**（`/explore`、`/diagnose`）：未传参且会话中无具体问题、现象或对象时，**询问目标并停止（`ask for one and stop`）**。
  - **空输入检查入口**（`/review`、`/distill`、`/report`）：目标 diff 为空，或报告入口无已完成工作可核验时**报告并停止（`report that and stop`）**。
  - **状态压缩入口**（`/restate`）：不中断，将缺失或模糊项显式列为未决问题而非自行推断。
- **统一模板结构，聚焦单一能力**：每个模板描述一个动作，并区分当前动作的边界与完成后的衔接条件：
  1. **任务目标（首句）**：首词即命令名（首字母大写），明确动作并绑定默认目标（`${@:-...}`）。命令名单独作动词时语义须与 `Boundary:` 一致：仅不够精确时在其后加限定短语（如 `Score and compare:`）；与边界冲突时改命令名（如隐含「修复」的 `debug` 改为只读的 `diagnose`）。
  2. **执行策略与约束（`Strategy:`）**：规定如何执行及核心判准，与结果表述分离。前提不满足或触发异常时的**条件退化/停止分支**写在它影响的那一段，避免硬凑结论：改变执行方式的（如方案失效时停止并保留已有改动、已有覆盖时不新增测试）紧贴 `Strategy:` 对应条目；改变交付内容的写在 `Output:`（见下条）。
  3. **执行结果（`Output:`）**：聚焦结果本身与核心决策要素，约束信息优先级而非死板排版格式；前提不满足时的降级输出（如证据不足时报剩余可能与下一步检查、决策模型失败时留空分数且不推荐）也写在这里。
  4. **任务边界（`Boundary:`）**：用一行声明当前动作的红线，同时划清**副作用/写边界**（如 `Read-only`、`Modify only test files and fixtures`）与**决策权/阶段边界**（如不替用户推荐、只总结不新开调查、只推荐不实现）。
  5. **后续动作（`Continuation:`）**：写明哪种结果足以推进用户已授权的下一步。条件满足就直接执行，不必再问“是否继续”；任务已完成就停止，只有缺少关键决定或授权时才询问。它不是自动调用下一条命令的钩子，也不扩大 `Boundary:`：例如，单独要求 `/plan` 就止于计划；要求“规划并实现”且计划没有阻塞项，才进入实现。
- **保持独立，严守 L2/L3 分层并解耦底层 API**：正文内不硬编码其他 `/prompt` 名称（靠会话上下文自然衔接），不绑定或引用特定 Skill，不重复 `AGENTS.md` 已有的全局纪律（如保护无关未提交改动、引用证据），也不抄入工具沙箱的内部函数签名；独立于具体入口的通用工程方法论（如测试分层与断言设计、绘图选型与介质适配、代码审阅细则）沉淀到 L2 Skill，Prompt 只保留改变该入口行为、交付或边界的约定，避免双源维护。
- **单点声明，去除套话与段间重复**：每条约束或枚举只在生效的一段声明一次，不在 `Strategy:` 与 `Output:` 之间重复列举同一组状态或检查项；不写 `Keep it concise`、`Reason from first principles` 这类无判别力的口号式措辞，靠具体边界和输出优先级约束篇幅与分析深度。
- **结论面向人类可读（推理脚手架与输出分离）**：假设鉴别、必要性反问、量化打分等仅作为推理骨架；输出用直白工程语言先给结论再附证据，不暴露内部流程标签或模型协议字段。

## extensions

本仓库维护的 Pi 扩展位于 `agent/extensions/`（每个子目录为独立 npm 包；[Pi extension API documentation](https://pi.dev/docs/latest/extensions)）：

| Extension                                             | Purpose                                                        |
|-------------------------------------------------------|----------------------------------------------------------------|
| [auth](agent/extensions/auth/README.md)               | 启动 Pi 会话时导入 Codex OAuth 凭证。                          |
| [status](agent/extensions/status/README.md)           | 在底部状态栏显示活动状态、模型、token 用量、费用与上下文占比。 |
| [subagent](agent/extensions/subagent/README.md)       | 将有界任务委派给全新隔离的 Pi 会话并返回交接结果，另提供提示词只读的专家顾问 `oracle`。 |
| [sessions](agent/extensions/sessions/README.md)       | 按目录与标题检索已保存的 Pi 会话。                             |
| [ask](agent/extensions/ask/README.md)                 | 以内联步进交互向用户提出 1–5 个结构化选择题并无框回放问答结果。|

### 编写约束

- **渐进式披露模式（Tool Companion Doc vs. Skill）**：Tool `README.md` 与 L2 Skill 同属“常驻短路由 + 按需 `read` 正文”机制，按**有无宿主 Tool**分落点——绑定专属 Tool 的随工具放同目录 `README.md`（1 对 1 路由、不占 `<skills>` 槽位、随工具同生共死）；无专属 Tool 的跨工具方法论或外部 CLI 放 L2 Skill。
- **Tool 三层内容分工（不复述、不脱节）**：
  - **`parameters` / `outputSchema`（常驻硬契约）**：字段类型、枚举、必填、默认值与一句话说明；`README.md` 中不再抄写参数表或枚举清单。
  - **Tool `description`（常驻路由层）**：与 Skill `description` 同源，不含路径控制在 `200–400` 字符内，按三段写齐：① 祈使句说明**做什么**及关键副作用/信任边界（如 `prompt-enforced read-only`、不得绕过审批）；② `Use when/for ..., rather than ...` 说明**何时使用及负向排除**（可点名替代工具）；③ `Read <readmePath> before first use for ...` 列出同目录 `README.md` 的精确主题清单，承诺的每一项主题必须在 `README.md` 中有对应正文。
  - **同目录 `README.md`（按需正文层）**：只写 schema 表达不了的两类信息——① **运行时硬边界**（偏 `tactic`：截断上限、信任继承、并发/无续聊、特殊回退/报错语义、外部配置格式）；② **仅绑定该工具的调用判断**（工具级 `practice`：何时调 vs 不调、高质量输入写法与反例）。不混入跨工具通用方法论（归 L2 Skill）或纯人类/UI 实现细节（按键表、折叠行数、测试命令）。
- **`exposure` 按发现性选择**：
  - 需要模型主动感知并优先选用的工具使用 `exposure: "direct"`（配合简短 `promptSnippet` 进入 `<tools>` 列表），通过精简描述控制常驻 token，而不是靠 `deferred` 隐藏；
  - `exposure: "deferred"` 不会出现在顶层工具列表或 `codemode` 描述中，只有模型主动发起 `tool_search` / `searchTools()` 时才能加载，仅适合低频或在系统提示/工作流中已显式引导检索的工具；
  - 仅用于编排或不应被脚本嵌套调用的工具使用 `exposure: "model-only"`。

### 安装与测试

各扩展目录均为独立 npm 包。使用 Node.js 24 及以上版本，在对应扩展目录（`agent/extensions/<name>/`）执行：

```sh
npm ci
npm test
```

`npm test` 会执行类型检查与 Vitest 单测。各包开发依赖固定在 Pi 1.8.0；运行时由 Pi 宿主提供 `pi-ai`、`pi-coding-agent`、`pi-tui` 与 `typebox` peer dependencies。

在 `agent/extensions/` 下可使用脚本统一升级全部扩展包的 Pi 依赖版本并运行各包测试：

```sh
./update-pi-deps.mjs           # latest version on npm
./update-pi-deps.mjs --from-pi # match local `pi --version`
./update-pi-deps.mjs --dry-run # preview changes only
```
