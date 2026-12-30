# Agent Skills 编写规范

基于 [Agent Skills 规范](https://agentskills.io/specification) 的自建 L2 Skill 编写约定。

## 目录结构与 frontmatter

每个 Skill 位于 `<name>/SKILL.md`，可选的配套文件放在 `scripts/`、`references/` 或 `assets/` 下，并通过相对路径引用。
较大的模板、参考表、数据集或长示例放到 `references/` 中，保持 `SKILL.md` 聚焦。

```markdown
---
name: <skill-name>
description: <What the skill does.> Use when <concrete task or decision>.
metadata:
  kind: <strategy | tactic | practice>
  uses: <comma-separated skill names, optional>
---
```

- `name`：与父目录名一致（1–64 个小写 ASCII 字母、数字和单个内部连字符）。使用领域或对象在前的自然名词短语。
- `description`：单行（不超过 1024 字符）。对 YAML 敏感字符（如 `: `、`# `）加引号，禁用多行块标量。
- `metadata`：符合规范的 `string -> string` 映射，`kind` 和 `uses` 分别是其中的字符串值。
- `metadata.kind`：编写标签，取值为 `strategy`、`tactic` 或 `practice`。
- `metadata.uses`：可选的管理标签，用逗号分隔的字符串记录直接复用的 Skill 专属方法。仅消费上游产物、共享 L0 原则或间接依赖时不列入。该标签不参与路由或加载。
- 声明 `uses` 时，在首个相关的行动小节中写清必要的行为前提，条件性复用注明适用场景。单独加载时应能执行，不要求先读取其他 Skill。
- **Routing**：先写任务本身，再用 `Use when ...` 给出具体触发条件。仅在需要区分易混淆的相邻任务时添加负向排除。不要在这里点名兄弟 Skill 或概括执行步骤。

## 结构与行文

- **语言与清晰度**：
  - 正文使用英文，用具体主语和祈使句，每句只表达一个主要意思，保持术语一致。
  - 每条 bullet 只处理一个决策，把条件和例外放在一起，避免把多条独立规则塞进一段话。
- **信息密度与格式**：
  - 不对 `SKILL.md` 正文设行数或字数硬上限（仅 `description` 有 1024 字符规范限制），改为追求高信噪比：只保留删掉后会导致模型做错决定的非显而易见信息；
  - 将大模板、参考表、数据集和长示例移至 `references/`；每段或每条 bullet 保持单行，不做硬折行，不使用装饰性分隔线（`---`）。
- **信息顺序**：按三层组织内容，但不强求固定的样板标题（`What` / `Why` / `How`）：
  - **是什么**：在 `# Title` 下用 1 句话说明 Skill 的核心目的或立场——可选附带一句失败模式锚点说明缺少它会出什么问题。不要以执行步骤开头。
  - **何时用或跳过**：接着用 1–2 句话说明入口、跳过条件或深度伸缩标准——短 Skill 直接放在开篇段落（开篇段落总共 1–3 句，不写执行步骤）；范围判断较复杂时单列为第一个 `##` 小节。避免冗长的动机铺垫。
  - **怎么用**：
    - 使用扁平、祈使式的 `##` 标题划分决策或动作，不要全部嵌套在一个 `## How` 下。
    - `strategy` 类 Skill 按决策点或执行阶段组织；工具/CLI 类 Skill 按任务流程、安全护栏和事后验证组织。每条规则只写一次，不要在原则、步骤、停止条件和反模式清单之间重复。
- **示例**：一组示例统一放在 `## Examples` 下，每个示例用加粗标签开头。单个示例产物（如一条 commit message）直接用代码块放在它所说明的规则下面。
- **参考资料**：若 Skill 引用了书籍、论文或标准，在 `SKILL.md` 末尾加一行 `References:` 页脚，只列作者与标题（标准条款编号如 `§24.1` 可保留）；不单设 `## References` 标题，也不写书摘或主题括注。

## 边界与分层

- **Strategy 与 tactics（`metadata.kind`）**：保持判断框架与载体/工具执行正交，便于 Skill 之间组合而不漂移：
  - `strategy`：与工具、载体无关的判断或界定原则。不绑定具体文档模板、排版规则或 CLI 命令。
  - `tactic`：工具/CLI 工作流、文档/记录治理或沟通技巧。不重复归属 `strategy` Skill 的通用推理原则。
  - `practice`：面向单一闭环任务的紧耦合策略与执行卫生。仅当执行卫生脱离该策略没有独立复用价值、且拆分会带来局部加载风险时使用；文件内仍需区分判断标准与执行卫生。
- **跨 Skill 边界**：保持每个 Skill 自包含、可组合，同一决策不出现冲突默认值。同级 `strategy` Skill 按可独立进入的决策与交付物拆分；若拆分会导致局部加载破坏闭环（如定义问题及其可观察通过条件），则保持合并。自建 Skill 与第三方 Skill 重叠时，通过 `description` 中的负向触发收窄范围，不要修改第三方 Skill。
- **相邻 Skill**：容易竞争同一请求的 Skill 必须为共享词给出明确且互不冲突的含义。问题的通过条件不是实施计划或测试套件；生成并定性比较方案不是对固定候选做正式加权评分；追踪正常代码行为不是缺陷评审或故障诊断；编写测试不是正式的 `Pass` / `Fail` / `Inconclusive` 验收判定。
- **渐进式披露**：把入口条件、核心判断规则、停止条件和指向 `references/` 的显式链接保留在 `SKILL.md` 内，确保 `description` 中的每项正向承诺都能在主文件中核实。
- **与 Prompt 解耦**：L2 Skill 不得依赖特定的 slash prompt、宿主命令或安装路径；L3 Prompt 同样保持解耦，依赖 Skill 描述进行语义路由。
- **与 L0 的重叠**：以 [AGENTS.md](../../xdg_config/agents/AGENTS.md) 作为全局协作与工程规则的权威来源，Skill 只保留专属的决策、机制和反例。仅在某流程可能把内部过程标签暴露进答复时才提及它。
