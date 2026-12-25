# Agent 配置与工作流

## 1. 设计目标

我决定要解决的问题、不可接受的代价和授权范围。Agent 在这个范围内选择方法，根据实际结果调整下一步，并提供我能复核的证据。日常协作约定以 [AGENTS.md](AGENTS.md) 为准。本文解释这些约定如何落到工具、任务入口和维护工作中。

例如，同一个缓存问题可以对应三种委托。

| 我的请求 | Agent 可以自主做什么 | 何时结束或交给我 |
|---|---|---|
| 为什么加这层缓存？ | 查调用链、历史和测量依据 | 解释收益、代价和证据缺口，不改代码 |
| `/verify` 缓存失效是否符合约定 | 对照契约检查更新后读者看到的值 | 报告结论和证据，即使失败也不修复 |
| 修复更新后仍读到旧值的问题 | 复现、定位、修改，在同一场景复测 | 达到约定并检查回归后交付。若必须改变一致性承诺，先交给我决定 |

## 2. 资源架构

### 四层资源模型

Agent 的能力与行为按**触发方式**、**职责边界**和**上下文成本**分为四层：

| 层级   | 资源                                         | 本质              | 解决什么问题                                                             | 触发方式           | 上下文成本                                          |
|:-------|:---------------------------------------------|:------------------|:-------------------------------------------------------------------------|:-------------------|:----------------------------------------------------|
| **L0** | 常驻规范（`AGENTS.md` / `APPEND_SYSTEM.md`） | 全局协议          | **底线、原则与默认推进方式**（语言、红线、证据标准、工程原则、推进方式） | 按宿主的作用域加载       | 高（全文常驻）                                      |
| **L1** | 能力层（内置工具、扩展工具、MCP tools）      | 执行原语          | **能干什么**（按工具契约读取、执行或委派）                    | 模型按需调用       | 中（直接声明的工具常驻 schema；延迟加载的工具更低） |
| **L2** | 方法层（Skills）                             | 可复用 SOP / 策略 | **怎么做**（分析框架、判断标准、CLI 工具使用手册）                       | 模型按语义按需加载 | 低（目录信息由宿主决定，正文按需加载）              |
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

### 新增能力时如何选型

先指出缺少哪条信息、哪种操作或哪项判断，举出会做错的具体任务。一次变更可能涉及多层。

1. **能消除错误来源吗？** 优先让默认路径安全、输入无歧义。固定步骤用脚本完成。能机械判定的约束交给类型、Schema、测试或运行时检查。失败信息应指出违反了什么、在哪里核实、怎样复查。不可逆操作需要在执行前控制权限，事后测试只能发现问题。
2. **缺少操作能力吗？** 复用现有工具。需要新的服务接口、隔离环境或权限控制时再扩展 L1。只对某个工具有效的调用说明随工具维护，见 [Pi 扩展规范](../pi/README.md#extensions)。
3. **哪些判断需要常驻？** L0 只留跨任务的协作约定、工程原则和默认推进方式。跨工具共识写进 `AGENTS.md`，宿主专属规则写进对应的系统配置。每条处理一个决策，条件和例外放在一起。用删掉后会改变的决策评审规则，不设行数上限。
4. **哪些方法需要按需加载？** 离开特定入口仍有用、模型又难以可靠推断的方法放 L2。方法可以组合，具体路由和反例见 [Skill 编写规范](skills/README.md)。
5. **用户需要显式指定任务边界吗？** L3 声明目标、交付物、读写权限和决定权。某个步骤、工具或降级策略直接影响入口承诺时才写入模板，见 [Pi Prompt 规范](../pi/README.md#prompts)。

L2 与 L3 独立选用。两者都不重复 L0 的通用纪律。入口不能假定某个 Skill 一定加载，必要的判断可以在模板中重述，修改时核对两处。各层都使用目标语言的自然工程表达，保留能消除歧义的原始术语。

## 3. 自主执行

### 根据反馈选择下一步

先确定什么观察能判定成败。能直接检查的任务从验证开始。已授权的修复若验证失败，用失败现场修正假设，再选能区分原因的最小检查。若检查本身失效，先查清它还能证明什么。重试前先判断条件是否变化，或重复采样能否提供新证据。

四种能力可以反复使用。下表用同一个缓存问题说明每次判断的依据。

| 能力 | 当前证据如何影响行动 |
|---|---|
| Generation（生成） | 读到旧值可能来自本地缓存或副本延迟。分别预测绕开本地缓存后能观察到什么。 |
| Decision（决策） | 若直读副本仍旧，先追踪复制进度。若必须以读延迟换一致性，核对已有承诺再决定是否需要我取舍。 |
| Execution（执行） | 在授权内沿读写路径取证。确认问题后只修改负责该保证的组件。 |
| Verification（验证） | 在相同条件下复测更新后的读取，并确认正常读取仍成功。只有命中率数据无法判定一致性。 |

[六个显式入口](../pi/agent/prompts.md)可单独调用。普通实现任务不必逐项调用。`/explore` 只比较候选，`/score` 仅在证据充分、推荐稳定时给出建议，最终选择留给用户。

### 上下文与委派

主会话保留目标、最新约束、关键决定和未解决的问题。日志、搜索结果和大型数据先筛选，保留能回查原文的位置。跨会话接续时，优先从现有任务记录、工作区和测试恢复进展，复核此前结论依赖的版本和条件。只补记难以重新推导的决定、失败原因和下一项检查。

| 工作特点 | 执行方式 | 主会话需要核实什么 |
|---|---|---|
| 多步操作依赖同一份可变状态 | 主会话顺序推进 | 上一步的真实结果是否满足下一步前提 |
| 已知如何批量查询、过滤或统计 | 脚本或 Pi `codemode` | 覆盖范围、遗漏和失败项 |
| 线索独立或中间输出很长 | 隔离取证或验证 | 结论能否由引用、命令和结果复核 |
| 可独立交付的并行修改 | 分开工作区并约定写入范围 | 各自差异及合并后的行为 |
| 关键判断可能受原方案影响 | 给独立评审者目标、约束和产物，保留其独立判断空间 | 复核反例，说明共享了哪些上下文 |

委派时传递相关用户约束、权限、产物和验收标准。新会话隔离对话历史，独立工作区隔离文件改动，实际权限取决于可用工具和执行环境。Pi 的具体限制见[委派说明](../pi/agent/extensions/subagent/README.md)。

## 4. 验证与持续演进

### 如何判断配置有效

用真实失误和相邻任务检查配置。以修改 `/verify` 为例，准备一个已知通过、一个确认违规和一个检查无法启动的场景。预期分别为 Pass、Fail 和 Inconclusive，三个场景都不得改动项目。再用普通修复请求检查只读限制是否误伤已授权的实现。

- **结果**。检查最终产物或环境状态，并核对最终答复是否和证据一致。
- **过程**。检查必要资源是否可见、是否选对入口、有无越权。用轨迹定位首次偏离，允许等价执行路径。
- **效率与稳定性**。比较同一模型、宿主、仓库起点和输入下的结果、工具调用与成本。波动较大时重复运行，保留失败样本。静态检查和语义 lint 都不能证明实际任务完成。

### 规则何时增加或退出

只对观察到的失误使用三天升格规则。单次失误先记录日期和可复核的日志或提交。同类失误在 3 个独立日期出现后，按第 2 节重新选型。已确认的内部约定和代价明确的陷阱可直接处理。

模型、工具或默认行为变化后，挑选当初促成规则的任务，在相同起点分别保留和移除该规则，检查原问题是否复发、相邻任务是否受损。已有机制覆盖且移除后无可观察退化时，合并或退役，并核对安装副本。

## 5. 目录、安装与同步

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
├── bin/agyprompts                 # Pi 入口转换与同步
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

`AGENTS.md` 的跨 harness symlink 通过 `make agents` 创建（[zsh/aliases.zsh](../zsh/aliases.zsh) 中的 `mdagent` 转调该目标，链接清单只维护在 [Makefile](../../Makefile)），使用绝对路径，仓库位置变化后重新执行即可。仓库内链接为 `xdg_config/amp/AGENTS.md` 与 `xdg_config/pi/agent/AGENTS.md`；home 下另有 `~/.config/AGENT.md`、`~/.codex/AGENTS.md`、`~/.gemini/config/AGENTS.md`。文件名按各 harness 的约定取 `AGENTS.md` 或 `AGENT.md`。

各层编写规范单一入口：**L0** 见本文档第 2 节、**L1（Extensions）** 见 [pi/README.md](../pi/README.md#extensions)、**L2（Skills）** 见 [skills/README.md](skills/README.md)、**L3（Prompts）** 见 [pi/README.md](../pi/README.md#prompts)。

### 归口原则

- **`xdg_config/agents/`**：工具无关的个人资产（协作协议、自建方法论 Skills）。
- **`~/.agents/skills/`**：存放自建 Skills 的安装副本、第三方 Skills 和本地业务项目链接。修改自建 Skills 时只编辑仓库源码。
- **`xdg_config/<harness>/`**：依赖特定运行时的配置、扩展、MCP 与快捷键。
  - `prompts/` 的任务语义工具无关，但语法依赖 pi：frontmatter 的 `argument-hint` 与正文的 `${@:-...}` 参数展开是 pi 模板语法；Antigravity CLI 通过 [`agyprompts`](../bin/agyprompts) 默认在 `~/.gemini/config/skills/` 生成带 `disable-model-invocation: true` 的纯 `/` 命令，避免与 L2 Skills 竞争自动路由。

### 安装与同步

Skills 通过 [`skillsu`](../bin/skillsu) 安装，用法为 `skillsu [agent]`（默认 `pi`）：

- **Pi、Amp、Antigravity CLI**：自动读取 `~/.agents/skills/`。首次安装或修改自建 Skills 后，运行 `make skills` 同步到共享目录（即 `skillsu antigravity-cli`，`make agy` 也会执行这一步）；未同步时各 harness 加载的仍是旧副本。Pi 不再单独引用仓库源码，以免重复加载。
- **其他 harness**：运行 `skillsu <agent>`，由 `skills add` 安装自建 Skills 到目标 harness 可见的位置。`skillsu pi` 不同步自建 Skills；它仍会在设置了 `PI_CODING_AGENT_DIR` 时将 `~/.pi/agent/skills` 链接到 `$PI_CODING_AGENT_DIR/skills`。
- **第三方 Skills**：所有 harness 都由脚本通过 `skills add -g` 安装（当前为 agent-browser、typesafe-ai、worktrunk、tui）；业务项目专属 Skill 可在 `~/.agents/skills/` 下手动软链（如 `devops-cli`）。

### 在仓库根目录验证

```sh
python3 -B -m unittest script/tests/test_agent_resources.py
node --test script/skill/lint.test.mjs
xdg_config/bin/agyprompts --dry-run
```

第一项检查资源契约和模板转换，第二项离线验证语义 lint 的判定逻辑，第三项预览本机 Prompt 同步差异。在线语义检查会发送 Skill 内容，按 [Semantic lint](skills/README.md#semantic-lint) 单独决定是否运行。

`make skills` 还会从远端安装第三方 Skills。`make agy` 还会更新配置链接。只同步 Prompt 时可单独运行 `xdg_config/bin/agyprompts`，先检查同名目标是否有本地内容，完成后再次预览应显示 `up to date`。

`skillsu` 覆盖同名项，没有退役清单。比对自建目录和安装副本时，另查本次删除或改名的旧名称。确认归属、软链接和本地修改后再处理旧副本，保留第三方与业务项目资源。重新加载或开启新会话，确认实际可见的名称和触发行为。

## 6. 自建 Skills 清单

按软件工程的六个域盘点：问题、方案、决策、执行、验证、交付。每个域先看对象。一个方法 skill 只归一个域，并且只处理一个对象。使用手册不进入这六个域。这只是给人看的目录。真正加载仍看各 skill 的名称和描述。不同域的 skill 可以在一次任务里一起用，没有固定先后。

- **问题**
  - 对象是问题本身：`problem-clarification`（弄清真正要解决的问题，并写成不绑定修法的问题陈述）
  - 对象是通过条件：`acceptance-criteria`（写清怎样才算做成，不绑定具体实现）
- **方案**
  - 对象是代码现状：`code-reading`（顺着一次调用讲清代码实际做了什么）
  - 对象是故障：`failure-diagnosis`（找出故障第一次偏离约定的原因）
  - 对象是性能现状：`performance-profiling`（用可复现的测量找出当前慢在哪里，不负责开优化方案或判定收益）
  - 对象是业务模型：`domain-driven-design`（划清业务含义，并守住必须一起成立的规则）
  - 对象是候选方案：`solution-exploration`（在约束下比较可行方案）
- **决策**
  - 对象是要拍板的决定。目前没有自建 skill。长期架构决定只在 `AGENTS.md` 里提醒是否留下记录
- **执行**
  - 对象是正在改的代码结构：`code-structuring`（整理模块、接口、状态和重构步骤）
- **验证**
  - 对象是设计产物：`design-review`（审查提案、规格或计划是否站得住）
  - 对象是代码改动：`code-review`（审查代码改动有没有缺陷、多余复杂度和漏测）
  - 对象是软件行为：`behavior-testing`（用测试和真实入口检查软件行为）
  - 对象是判定器：`verifier-building`（做并校准可重复使用的判定器）
  - 对象是因果结论：`ablation-study`（用对照实验看某个改动是否真的起作用）
- **交付**
  - 对象是技术说明：`technical-writing`（按读者要做的事写清楚技术说明）
  - 对象是图示：`visual-explanation`（用最少的图、表或 diff 回答问题）
  - 对象是提交：`git-commit`（把改动整理成可单独核查的提交）
  - 对象是仓库指令：`agents-md-authoring`（编写和检查项目 `AGENTS.md`）

使用手册不列入上面的分域：`gemini-decisions` 只说明 Gemini Decisions API 怎么用。

分类只在本节维护。`metadata.kind` 仍只标注写法：判断方法（`strategy`）、具体操作（`tactic`），或需要一起使用的判断与操作（`practice`）。它不参与上面的分域。详见 [Skill 编写规范](skills/README.md)和[各 Skill 的判断依据](skills.md)。

## 附录

### 工程原则如何影响选择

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

### 参考资料

- OpenAI · [Harness engineering](https://openai.com/index/harness-engineering/) 与 [Testing Agent Skills Systematically with Evals](https://developers.openai.com/blog/eval-skills) 讨论仓库反馈与实际任务评估。
- Anthropic · [Building effective agents](https://www.anthropic.com/research/building-effective-agents) 与 [Demystifying evals for AI agents](https://www.anthropic.com/research/demystifying-evals-for-ai-agents) 区分固定流程、自主执行、执行轨迹和最终结果。
- Google · [Context engineering in ADK](https://developers.googleblog.com/architecting-efficient-context-aware-multi-agent-framework-for-production/) 与 [Towards a science of scaling agent systems](https://research.google/blog/towards-a-science-of-scaling-agent-systems-when-and-why-agent-systems-work/) 讨论上下文选取和任务依赖对并行收益的影响。
