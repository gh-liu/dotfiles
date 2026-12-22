# Agent 配置：分层、落点与工作流

本文档记录个人 Agent 配置的分层架构、资源选型准则与日常协作工作流。

## 1. 四层资源模型

Agent 的能力与行为按**触发方式**、**职责边界**和**上下文成本**分为四层：

| 层级   | 资源                                         | 本质              | 解决什么问题                                                             | 触发方式           | 上下文成本                                          |
|:-------|:---------------------------------------------|:------------------|:-------------------------------------------------------------------------|:-------------------|:----------------------------------------------------|
| **L0** | 常驻规范（`AGENTS.md` / `APPEND_SYSTEM.md`） | 全局协议          | **底线、原则与默认推进方式**（语言、红线、证据标准、工程原则、推进方式） | 每轮自动注入       | 高（全文常驻）                                      |
| **L1** | 能力层（内置工具、扩展工具、MCP tools）      | 执行原语          | **能干什么**（有严格 schema，连接外部世界与隔离环境）                    | 模型按需调用       | 中（直接声明的工具常驻 schema；延迟加载的工具更低） |
| **L2** | 方法层（Skills）                             | 可复用 SOP / 策略 | **怎么做**（分析框架、判断标准、CLI 工具使用手册）                       | 模型按语义按需加载 | 低（`description` 常驻，正文按需加载）              |
| **L3** | 入口层（本地模板、MCP prompts）              | 任务模板          | **现在做什么**（参数化高频任务、声明读写护栏与输出结构）                 | 用户显式触发       | 正文在调用时进入上下文                              |

同一个 MCP 服务可以同时提供 L1 工具和 L3 任务模板。用户可以在支持 MCP prompts 的客户端中选择并展开模板。

### 我如何理解 AGENTS.md

我主要用 Agent 做软件工程。个人 [AGENTS.md](AGENTS.md) 用三个问题表达我希望跨工具、跨项目沿用的约定。

| 核心问题 | 我的理解 | 写进 AGENTS.md 的内容 |
|---|---|---|
| **如何与我共事？** | 协作契约（Working Agreements） | [协作与底线](AGENTS.md#协作与底线)约定如何沟通、提出异议，以及哪些决定要交给我。 |
| **如何做工程判断？** | 工程品味（Engineering Taste） | [工程原则](AGENTS.md#工程原则)表达我看重哪些质量属性，以及它们相互牵制时我倾向如何取舍。 |
| **如何做好工程？** | 工程实践（Engineering Practices） | [推进方式](AGENTS.md#推进方式)说明如何从问题出发，验证假设、小步实施，并用证据说明结果。 |

**工程品味体现在多个方案都可行时的选择。** 安全、正确性和已承诺的契约是底线。满足这些约束后，我偏好状态更少、职责更清楚、行为更容易验证的方案。额外的复杂度要能换来具体收益。

以我问「为什么要加这层缓存？」为例。

- **共事**。先解释缓存解决什么问题、依据是什么。追问理由本身不代表我要求删掉缓存。
- **判断**。先看能否消除重复读取。若两种方案都能达标，我倾向于省掉缓存和失效逻辑。若仍需缓存，先确认业务允许数据滞后多久。
- **实践**。在已授权的优化任务中，先测基线，再用相同负载复测。引入缓存后，还要验证数据更新时读者能否在约定时间内看到新值。

个人 `AGENTS.md` 记录通用实践，Skills 展开专项方法。例如，同条件复测是通用要求，如何采样、定位瓶颈见[性能分析 Skill](skills/performance-profiling/SKILL.md)。

### 工程原则参考的设计法则

[工程原则](AGENTS.md#工程原则)只写期望的行为，不写法则名。写上名称会把模型对该法则的通常理解一并带进来，适用范围可能和我的写法不一致。下表仅记录来源，以条目原文为准。

| AGENTS.md 条目 | 参考法则 |
|---|---|
| 如非必要，勿增实体，做设计、找原因都一样 | Occam's Razor |
| 接口签名不变，也要评估行为变化的兼容性代价 | Hyrum's Law |
| 把安全、常用的路径做成默认或最简接口 | Pit of Success |
| 在信任边界将外部输入解析为带约束的类型 | Parse, don't validate |
| 违背契约或破坏不变量立即报错 | Fail Fast |
| 偶然相似的代码可以保留重复；新增抽象须有明确需求 | The Wrong Abstraction（Sandi Metz）、YAGNI |
| 删改看似多余的逻辑前，核实其保护的行为与约束 | Chesterton's Fence |
| 同一定义或状态只留唯一权威来源 | Single Source of Truth |
| 围绕已知变化划分职责 | Information Hiding（Parnas） |

### 用四种能力检查任务设计

L0–L3 决定配置放在哪里。设计任务时，再按预期产出选用下列能力。任务可以直接从验证开始，例如复查一个已有修复；验证失败后可以回到诊断，生成新的原因假设。

| 能力 | 设计时要回答的问题 | 配置中的例子 |
|---|---|---|
| Generation（生成） | 有哪些满足约束、机制确实不同的候选？ | `/explore` 比较可行方案，只有一个可行方案时说明原因。 |
| Decision（决策） | 哪些事实能排除选项，剩下的取舍由谁决定？ | `/score` 给出推荐，涉及目标或重大代价的选择由 LIU 决定。 |
| Execution（执行） | 哪个工具能在授权范围内完成状态变更？ | 用户要求修复问题后，Agent 在授权范围内用编辑工具修改文件。 |
| Verification（验证） | 什么可观察结果能证明行为达标，什么结果会推翻判断？ | `/verify` 运行授权范围内的检查，对照验收条件逐项给出结论和证据，不修复。 |

## 2. 选型决策规则

新增一条规则、能力或流程时，按以下顺序判断落点：

1. **是否每轮对话都必须遵守？**
   - 是 → 放 **L0**（`AGENTS.md` 放跨工具共识；`APPEND_SYSTEM.md` 放单一 harness 特有约定）。
   - 常驻指令不设行数上限。评审时看复杂度和冗余度，不用篇幅代替判断。
   - **复杂度**：每条只处理一个决策。独立动作分条写，条件、例外和对应动作放在一起。
   - **冗余度**：删掉这条规则，在哪个具体场景下会做出不同决定？说不出差别就不加；已有规则能覆盖就不重复写。
2. **现有工具（尤其是 `bash` / `read` / `edit`）能否完成底层动作？**
   - 不能（需要强类型约束、权限隔离、UI 渲染、外部服务接入或独立子会话）→ 新增 **L1**（Tool / Extension / MCP tool）。
   - 能 → 复用现有工具。能用 schema 或脚本直接检查的约束，优先用代码检查。
3. **分别判断是否需要 Prompt 和 Skill。** 两者可以同时需要，也可以都不需要。
   - **用户需要一个有明确约定的入口吗？** 需要 → 写 **L3（Prompt）**，约定调用时要完成什么、怎么执行、应交付什么结果以及读写与决策边界。Pi 本地模板的格式与编写规范见 [pi/README.md](../pi/README.md#prompts)。
   - **即使不通过这个入口，这类任务是否仍需要模型无法可靠推断的指导？** 需要 → 写 **L2（Skill）**。例如两份数据冲突时以哪份为准，或几种做法都可行时团队选哪种。已知的内部约定不必等模型反复犯错才记录。编写规范见 [skills/README.md](skills/README.md)。

### 关键边界

- **L0 与 L2/L3 分工（避免跨层重复）**：L0 记录协作底线、工程原则、默认推进方式与触发词；L2 补充独立于入口的具体方法与示例，L3 补充入口契约与写边界。L0 已规定的纪律与原则不在 L2/L3 重复抄写，避免双源漂移。
- **软约束（L0）与硬护栏（L1）**：L0 跨 harness 生效但属软协议；需要强类型约束、权限隔离、命令拦截或外部接入的确定性保障，落到 L1（Tools / Extensions / MCP tools）。
- **按入口约定决定步骤放 L2 还是 L3**：删掉某个步骤会改变用户调用入口时得到的结果，就在 Prompt 中写明。例如某入口依赖特定模型或工具、并规定其失败时的降级输出，这些都属于入口约定。独立于具体入口的通用判断或方法留在 Skill 中，Prompt 与 Skill 彼此独立、不建立绑定关系。因为无法保证对应 Skill 被加载，Prompt 须自包含：入口结果所依赖的判断允许与 Skill 重复，这是“跨层不重复”的有意例外；修改一方的同类规则时检查另一方。
- **自建 Skill 边界清晰、可组合**：单个任务可按需组合多个 Skill（如先定位根因，再用消融实验验证单因素）；`description` 路由公式与冲突划界规则见 [skills/README.md](skills/README.md)。
- **用词符合目标语言语境（跨层通用）**：各层配置、规范、Skill 与 Prompt 采用哪种语言，就遵循该语言的自然工程表达——写中文贴合中文习惯，写英文贴合英文习惯，以此类推；避免跨语种直译、翻译腔或生造词（如中文里用“停机”代指暂停询问、用“可抛弃原型”直译 *throwaway prototype*），仅在确无更自然表达或需锚定精确技术概念时保留原词。

## 3. 目录结构与单一真源（SSOT）

配置按**跨 Harness 可移植性**拆分：

```text
xdg_config/
├── agents/                        # 跨 Harness 单一真源（受 git 管理）
│   ├── README.md                  # 本文档
│   ├── AGENTS.md                  # L0 通用协作协议
│   ├── skills.md                  # 各 Skill 的判断依据与参考资料（供人阅读，不加载）
│   └── skills/                    # L2 自建通用工程方法论
│       ├── README.md              # Skill 编写与路由规范
│       └── <skill-name>/SKILL.md
├── amp/
│   └── AGENTS.md -> <dotfiles>/xdg_config/agents/AGENTS.md
├── bin/skillsu                    # Skills 安装/同步脚本
└── pi/                            # Harness 专属层（以 pi 为例）
    ├── README.md                  # Pi 会话、Prompt 模板格式与扩展编写规范
    └── agent/
        ├── AGENTS.md -> <dotfiles>/xdg_config/agents/AGENTS.md
        ├── APPEND_SYSTEM.md       # L0 pi 专属补充（codemode、classifier）
        ├── settings.json          # Pi 运行配置
        ├── keybindings.json       # pi 快捷键
        ├── mcp.json               # MCP 服务连接配置
        ├── extensions/            # L1 pi 扩展工具（subagent、sessions 等）
        ├── prompts.md             # 各 Prompt 的用途、示例与参考资料（供人阅读，不加载）
        └── prompts/               # L3 任务入口模板

~/.agents/skills/                  # L2 全局加载目录（Pi、Amp、Antigravity CLI 共用）
```

`AGENTS.md` 的跨 harness symlink（`pi`、`amp`、`codex`、`gemini` 等）通过 `make agents` 创建（[zsh/.zshrc](../zsh/.zshrc) 中的 `mdagent` 转调该目标，链接清单只维护在 [Makefile](../../Makefile)），使用绝对路径，仓库位置变化后重新执行即可。

各层编写规范单一入口：**L0** 见本文档第 2 节、**L1（Extensions）** 见 [pi/README.md](../pi/README.md#extensions)、**L2（Skills）** 见 [skills/README.md](skills/README.md)、**L3（Prompts）** 见 [pi/README.md](../pi/README.md#prompts)。

### 归口原则

- **`xdg_config/agents/`**：工具无关的个人资产（协作协议、自建方法论 Skills）。
- **`~/.agents/skills/`**：存放自建 Skills 的安装副本、第三方 Skills 和本地业务项目链接。修改自建 Skills 时只编辑仓库源码。
- **`xdg_config/<harness>/`**：依赖特定运行时的配置、扩展、MCP 与快捷键。
  - `prompts/` 的任务语义工具无关，但语法依赖 pi：frontmatter 的 `argument-hint` 与正文的 `${@:-...}` 参数展开是 pi 模板语法；`score.md` 优先通过可用工具调用 decision 模型（pi 中为通过 codemode 调用的 classifier），无对应工具时可通过脚本调用。Antigravity CLI 通过 [`agyprompts`](../bin/agyprompts) 同步为带 `disable-model-invocation: true` 的纯 `/` 命令，避免与 L2 Skills 竞争自动路由。

### 安装与同步

Skills 通过 [`skillsu`](../bin/skillsu) 安装，用法为 `skillsu [agent]`（默认 `pi`）：

- **Pi、Amp、Antigravity CLI**：自动读取 `~/.agents/skills/`。首次安装或修改自建 Skills 后，运行 `make skills` 同步到共享目录（即 `skillsu antigravity-cli`，`make agy` 也会执行这一步）；未同步时各 harness 加载的仍是旧副本。Pi 不再单独引用仓库源码，以免重复加载。
- **其他 harness**：运行 `skillsu <agent>`，由 `skills add` 安装自建 Skills 到目标 harness 可见的位置。`skillsu pi` 不同步自建 Skills；它仍会在设置了 `PI_CODING_AGENT_DIR` 时将 `~/.pi/agent/skills` 链接到 `$PI_CODING_AGENT_DIR/skills`。
- **第三方 Skills**：所有 harness 都由脚本通过 `skills add -g` 安装（当前为 agent-browser、typesafe-ai、worktrunk、tui）；业务项目专属 Skill 可在 `~/.agents/skills/` 下手动软链（如 `devops-cli`）。

## 4. 自建 Skills 与维护习惯

自建 Skills（L2）按 **纵 4 环（工程主循环）+ 横 2 轴（贯穿支撑）** 组织，编码环节保持克制，重投入放在左端（理解/诊断/建模/设计）、右端（审查/验证）与横轴（工具/表达）：

- **理解与诊断（逆向/存量）**：`code-reading`（追踪并按合适层级讲清代码行为与 diff）、`failure-diagnosis`（定位未知故障与回归根因）、`performance-profiling`（基于可复现测量定位瓶颈与验证优化收益）
- **问题澄清与方案设计（正向定义）**：`problem-clarification`（澄清模糊需求与边界，并独立于实现陈述问题）、`acceptance-criteria`（独立于实现定义可证伪的验收标准与不变量）、`domain-driven-design`（从业务场景提炼统一语言、限界上下文和聚合不变量）、`solution-exploration`（根据约束提出并比较可行方案）、`spec-authoring`（起草与修订面向评审或实现交接的软件规格与外部契约）、`adr-management`（ADR 查阅、生命周期治理与记录规程）
- **编码**：`code-structuring`（模块分解、结构重构与接口边界设计）
- **审查与验证**：`code-and-design-review`（审阅代码、配置、设计与计划的正确性、必要性与测试缺口）、`behavior-testing`（通过测试和真实入口验证软件行为）、`verifier-building`（构建并校准用于评估候选结果的判定器）、`ablation-study`（单因素对照实验）
- **工具使用**：`git-commit`（原子提交与本地历史整理）、`gemini-decisions`（Gemini Decision 2 请求设计与概率解读）；第三方工具见上方 `skillsu` 清单
- **人类交互与记忆沉淀**：`agents-md-authoring`（编写与评审项目级 `AGENTS.md`，确定规则归属、清理冲突并验证行为影响）、`technical-writing`（面向决策、操作、交接与组件契约的技术写作）、`visual-explanation`（基于证据的最小图表、表格与 diff 展示）

上述 4+2 分类作为仓库全局盘点地图，单一真源维护在本节，不在各 `SKILL.md` frontmatter 中重复加分类标签。各 Skill 仅在 frontmatter 中以 `metadata.kind` 标注编写边界（`strategy` 纯道 / `tactic` 纯术 / `practice` 闭环共生），编写与治理细则见 [skills/README.md](skills/README.md)。

各 Harness 的任务入口模板（如 Pi 的 Prompts，见 [pi/README.md](../pi/README.md#prompts)）独立维护，不与具体 Skill 绑定。

### 使用习惯

- **问题驱动演进（三天升格漏斗）**：漏斗只管**观察到的失误**：单次踩坑先记入缓冲（如项目 `LESSONS.md`，附日期与 commit/日志证据），不直接塞进 L0/L2；同类失误跨 **3 个独立日期** 复发再升格，且优先固化为仓库守卫测试、lint 或类型检查，仅对无法机械检查的判断性规则沉淀为 Skill 或补充反例；需要随任务入口显式声明的读写护栏放在 Prompt，不为填满分类表预先造 Skill。已确认的内部约定与代价明确的陷阱不走漏斗，按第 2 节直接记录。
- **定期回收与瘦身**：长期不再触发或增量（delta）已被 L0/其他 Skill 吸收的 Skill 或 Prompt → 及时合并或清理，保持路由清晰。
