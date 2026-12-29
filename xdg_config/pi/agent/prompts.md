# Pi 动作与参考资料

这六个只读入口可单独使用。普通实现任务由 Agent 根据反馈继续推进，无需用户逐步调用。Prompt 模板只声明动作、必要前提、最小交付骨架与只读/决策边界；具体分析、评分、规划、评审与验证方法由对应的 L2 Skill 通过描述按需承担，两者不硬编码耦合。

| 当前问题               | 现行模板                         | 对应方法（L2 Skill）                                                                     | 输出                     |
|------------------------|----------------------------------|------------------------------------------------------------------------------------------|--------------------------|
| 双方理解一致吗？       | [`/restate`](prompts/restate.md) | 无（仅依据对话对齐，无独立方法）                                                         | 当前共识与待确认的推断   |
| 有哪些可行路径？       | [`/explore`](prompts/explore.md) | [`solution-design`](../../../agents/skills/solution-design/SKILL.md)                     | 方案、取舍与可行性证据   |
| 哪些方案值得推荐？     | [`/score`](prompts/score.md)     | [`decision-analysis`](../../../agents/skills/decision-analysis/SKILL.md)                 | 评分依据与推荐条件       |
| 选定方案怎样实施？     | [`/plan`](prompts/plan.md)       | [`implementation-planning`](../../../agents/skills/implementation-planning/SKILL.md)     | 验收标准、用例与实施步骤 |
| 结论或产物哪里有问题？ | [`/review`](prompts/review.md)   | [`critical-review`](../../../agents/skills/critical-review/SKILL.md)                     | 按影响排序的发现         |
| 结果满足约定吗？       | [`/verify`](prompts/verify.md)   | [`verification`](../../../agents/skills/verification/SKILL.md)                           | 逐项判定与证据缺口       |

各方法的理论依据与参考书目统一维护在 [`xdg_config/agents/skills.md`](../../agents/skills.md)；下节仅保留各入口的典型边界示例，以及无对应 Skill 的 `/restate` 参考资料。

## /restate · 复述当前理解

仅依据当前对话与已引用材料，用自己的话复述最新目标、范围、约束和验收条件。分清已确认事实、已定决策、执行授权、推断和待考虑提案；只追问会改变后续工作的歧义，不调查、不评价、不规划、不实施。

**示例**　用户说“可以考虑缓存”时，缓存仍是候选方案。即使助手此前已写过缓存计划，也不能把它列为已定决策或执行授权。

**参考资料**

- [Negotiation Skills for Win-Win Negotiations](https://www.pon.harvard.edu/daily/negotiation-skills-daily/listening-skills-for-maximum-success/)
- [Tool: Check-Back (or Repeat-Back)](https://www.ahrq.gov/teamstepps-program/curriculum/communication/tools/checkback.html)
- [Difficult Conversations](https://www.pon.harvard.edu/shop/difficult-conversations-how-to-discuss-what-matters-most/)（简介与摘要）
- [Grounding in communication.](https://doi.org/10.1037/10096-006)（简介与摘要）
- [The Relative Effectiveness of Active Listening in Initial Interactions](https://doi.org/10.1080/10904018.2013.813234)（简介与摘要）

## /explore · 探索可行方案

列出硬约束与非目标，围绕当前问题探索并排可比的可行方案（含最小改动或保持现状），说明取舍与可行性缺口。只读且保持中立，不替用户推荐或选择。详细方法与参考资料见 [`skills.md#solution-design`](../../agents/skills.md)。

**示例**　“在哪里缓存”和“何时失效”可以分别决定。如果多进程部署使本地缓存无法及时失效，再展开这个组合的限制。

## /score · 比较并评分

只比较已提供的候选方案，不发明新选项。先核查硬约束资格，再按明确标准、可比证据和稳定性检验比较合格候选；仅在结论稳定且唯一领先时推荐，否则保留推荐并说明原因。详细方法与参考资料见 [`skills.md#decision-analysis`](../../agents/skills.md)。

**示例**　A 的两项得分为 (1, 0)，B 为 (0, 1)。第一项权重为 0.6 时 A 领先，为 0.4 时 B 领先。若两组权重都合理，应报告 0.5 这个分界点，暂不推荐。

## /plan · 制定实施计划

从已选定的方案出发，只读输出范围、非目标、验收标准、具体用例、影响文件、已有/待补检查与按依赖排序的实施步骤；局部修复保持轻量。方案未定时指出缺失决策并停止。详细方法与参考资料见 [`skills.md#implementation-planning`](../../agents/skills.md)。

**示例**　约定重复请求只能扣款一次时，计划应覆盖“首次已扣款但响应丢失，随后重试”，并核对最终扣款次数。若未约定重试的返回值，单列为待决问题。

## /review · 评审观点或产物

只读评审指定观点、提案、规格、计划、提交、diff 或工作区变更（含 untracked 文件）。按目标、契约与基线匹配证据，反证发现并按影响排序报告已确认缺陷、未核实风险和可选建议，给出最小修正办法，不改文件也不替用户决策。详细方法与参考资料见 [`skills.md#critical-review`](../../agents/skills.md)。

**示例**　看到可空字段被解引用时，先检查入口校验和调用路径。若空值是否可达仍未知，报告缺少的证据。若入口已排除空值，撤掉这条缺陷。

## /verify · 验证已有结果

对照既定要求、约定标准或契约执行只读验证，逐项报告预期、实际观察、证据、适用版本与缺口，并按严格优先级给出总判定：任一要求确认违反判 `Fail`，否则任一要求未决判 `Inconclusive`，全部有充分证据通过才判 `Pass`。验证期间不修复问题，必要时仅使用并清理隔离临时文件。详细方法与参考资料见 [`skills.md#verification`](../../agents/skills.md)。

**示例**　一项检查因环境缺失无法启动，另一项已证实重复扣款。前者为 `Inconclusive`，后者为 `Fail`，总判定为 `Fail`。
