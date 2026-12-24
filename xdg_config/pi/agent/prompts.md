# Pi 动作与参考资料

这六个只读入口可单独使用。普通实现任务由 Agent 根据反馈继续推进，无需用户逐步调用。表中链接指向各动作的实际模板。

| 当前问题               | 现行模板                         | 输出                     |
|------------------------|----------------------------------|--------------------------|
| 双方理解一致吗？       | [`/restate`](prompts/restate.md) | 当前共识与待确认的推断   |
| 有哪些可行路径？       | [`/explore`](prompts/explore.md) | 方案、取舍与可行性证据   |
| 哪些方案值得推荐？     | [`/score`](prompts/score.md)     | 评分依据与推荐条件       |
| 选定方案怎样实施？     | [`/plan`](prompts/plan.md)       | 验收标准、用例与实施步骤 |
| 结论或产物哪里有问题？ | [`/review`](prompts/review.md)   | 按影响排序的发现         |
| 结果满足约定吗？       | [`/verify`](prompts/verify.md)   | 逐项判定与证据缺口       |

资料按核读范围分组。标注“简介与摘要”的条目只核对了书目、目录、简介或摘要，其余条目核读了相关正文或节选。命令的权限、停止条件和输出格式由本项目定义。

## /restate · 复述当前理解

用自己的话复述当前目标、范围、约束和验收条件，以用户最近的修正为准。分清已确认的事实、已做出的决定、推断和待考虑的建议。只有当不同理解会改变后续工作时，才提出针对性问题。复述只依据对话和已引用的材料。

**示例**　用户说“可以考虑缓存”时，缓存仍是候选方案。即使助手此前已写过缓存计划，也不能把它列为已定决策。

**参考资料**

- [Negotiation Skills for Win-Win Negotiations](https://www.pon.harvard.edu/daily/negotiation-skills-daily/listening-skills-for-maximum-success/)
- [Tool: Check-Back (or Repeat-Back)](https://www.ahrq.gov/teamstepps-program/curriculum/communication/tools/checkback.html)
- [Difficult Conversations](https://www.pon.harvard.edu/shop/difficult-conversations-how-to-discuss-what-matters-most/)（简介与摘要）
- [Grounding in communication.](https://doi.org/10.1037/10096-006)（简介与摘要）
- [The Relative Effectiveness of Active Listening in Initial Interactions](https://doi.org/10.1080/10904018.2013.813234)（简介与摘要）

## /explore · 探索可行方案

先列出硬约束和非目标，再把设计问题拆成可以独立决定的部分。对互斥方案使用相同标准比较，包含能解决问题的最小改动，或在仍然成立时保持现状或推迟变更。若可行性尚未确定，指出缺少什么证据。选择留给用户。

**示例**　“在哪里缓存”和“何时失效”可以分别决定。如果多进程部署使本地缓存无法及时失效，再展开这个组合的限制。

**参考资料**

- [Risks and Rabbit Holes](https://basecamp.com/shapeup/1.4-chapter-05)
- [Scaling the Practice of Architecture, Conversationally](https://martinfowler.com/articles/scaling-architecture-conversationally.html)
- [Master architecture decision records (ADRs): Best practices for effective decision-making](https://aws.amazon.com/blogs/architecture/master-architecture-decision-records-adrs-best-practices-for-effective-decision-making/)
- [4.4 Design Solution Definition - NASA](https://www.nasa.gov/reference/4-4-design-solution-definition/)
- [Questions, Options, and Criteria: Elements of Design Space Analysis](https://doi.org/10.1207/s15327051hci0603&4_2)（简介与摘要）

## /score · 比较并评分

只比较已有候选方案。先用可读取的契约和测量结果核实资格。排除确定违反约束的方案。如果资格仍有疑问，或合格方案不足两个，就停在筛选阶段。

为每项指标说明 0 分和 1 分代表什么，再按这段改善对用户的价值确定权重。避免重复计算同一收益。即使只有两项指标，也要检查改善一项的价值是否取决于另一项，例如串联阶段的吞吐瓶颈。还要检查第三项是否改变两项之间的取舍。若无法确定加权求和是否适用，说明原因，暂停汇总、排名和推荐，并尽可能提出可直接测量的结果指标。将模型置信度与方案得分分开记录。逐次核对调用状态与答案类型，缺失或无效的答案按调用失败处理。证据齐全后用代码复算，并检查合理的权重或评分变化能否改变领先者。只有唯一领先且结论稳定时才推荐。

**示例**　A 的两项得分为 (1, 0)，B 为 (0, 1)。第一项权重为 0.6 时 A 领先，为 0.4 时 B 领先。若两组权重都合理，应报告 0.5 这个分界点，暂不推荐。

**参考资料**

- [6.8 Decision Analysis - NASA](https://www.nasa.gov/reference/6-8-decision-analysis/)
- [Use of Multi-Criteria Decision Analysis in options appraisal of economic cases - GOV.UK](https://www.gov.uk/government/publications/green-book-supplementary-guidance-multi-criteria-decision-analysis/use-of-multi-criteria-decision-analysis-in-options-appraisal-of-economic-cases)
- [An Introductory Guide to Multi-Criteria Decision Analysis (MCDA) – Government Analysis Function](https://analysisfunction.civilservice.gov.uk/policy-store/an-introductory-guide-to-mcda/)
- [Judging LLM-as-a-Judge with MT-Bench and Chatbot Arena](https://arxiv.org/abs/2306.05685)
- [Chatbot Arena Leaderboard Week 8: Introducing MT-Bench and Vicuna-33B - LMSYS Org](https://www.lmsys.org/blog/2023-06-22-leaderboard/)
- [From Live Data to High-Quality Benchmarks: The Arena-Hard Pipeline - LMSYS Org](https://www.lmsys.org/blog/2024-04-19-arena-hard/)
- [Decisions with Multiple Objectives](https://www.cambridge.org/core/books/decisions-with-multiple-objectives/DEF338459C327778C3F8C4C4A682032F)（简介与摘要）

## /plan · 制定实施计划

从已选定的方案出发，检查现有代码、契约和测试。用具体场景描述起始条件、动作和可观察结果，把每条验收标准对应到已有检查和待补用例。按依赖顺序列出改动位置与验证方法。遇到未决规则，标出受阻步骤，继续规划其余部分。

**示例**　约定重复请求只能扣款一次时，计划应覆盖“首次已扣款但响应丢失，随后重试”，并核对最终扣款次数。若未约定重试的返回值，单列为待决问题。

**参考资料**

- [Given When Then](https://www.martinfowler.com/bliki/GivenWhenThen.html)
- [Example Mapping](https://cucumber.io/docs/bdd/example-mapping/)
- [Appendix D: Requirements Verification Matrix - NASA](https://www.nasa.gov/reference/appendix-d-requirements-verification-matrix/)
- [Specification by Example - Gojko Adzic](https://www.manning.com/books/specification-by-example)（简介与摘要）
- [Executable Acceptance Tests for Communicating Business Requirements: Customer Perspective](https://doi.org/10.1109/agile.2006.26)（简介与摘要）
- [Multiple Perspectives on Executable Acceptance Test-Driven Development](https://link.springer.com/chapter/10.1007/978-3-540-73101-6_46)（简介与摘要）

## /review · 评审观点或产物

按目标和契约审视观点、方案或工作成果。评审论证时，指出缺少依据的前提或推理。评审代码时，追踪触发条件和后果，并对照基线区分新增问题与已有问题。按影响排序，分别标明已确认缺陷、待核实风险和可选建议，给出最小修正办法。

**示例**　看到可空字段被解引用时，先检查入口校验和调用路径。若空值是否可达仍未知，报告缺少的证据。若入口已排除空值，撤掉这条缺陷。

**参考资料**

- [Software Engineering at Google · Code Review](https://abseil.io/resources/swe-book/html/ch09.html)
- [Better Feedback Makes for Faster Reviews](https://testing.googleblog.com/2023/08/testing-on-toilet-presents.html)
- [Code Health: Respectful Reviews == Useful Reviews](https://testing.googleblog.com/2019/11/code-health-respectful-reviews-useful.html)
- [What to look for in a code review](https://google.github.io/eng-practices/review/reviewer/looking-for.html)
- [The Code Reviewer’s Guide](https://google.github.io/eng-practices/review/)
- [Expectations, Outcomes, and Challenges of Modern Code Review - Microsoft Research](https://www.microsoft.com/en-us/research/publication/expectations-outcomes-and-challenges-of-modern-code-review/)（简介与摘要）

## /verify · 验证已有结果

逐项说明预期结果的来源、实际观察和证据适用的版本与条件。在授权范围内，执行足以验证该结果的最少一组检查，并确认它们能发现相关错误。检查最终状态，若禁止某种操作，还要检查操作记录。原检查受阻时，说明替代检查能证明什么。若覆盖不足且未证实违规，该项判为 Inconclusive。重试通过后仍保留此前的失败证据，区分产品行为和测试环境故障。

任一要求确认违反，整体判为 Fail。没有确认违反但仍有要求无法判定，整体判为 Inconclusive。全部要求都有通过证据时，才判为 Pass。验证期间不修复问题。

**示例**　一项检查因环境缺失无法启动，另一项已证实重复扣款。前者为 Inconclusive，后者为 Fail，总判定为 Fail。

**参考资料**

- [Software Engineering at Google · Testing Overview](https://abseil.io/resources/swe-book/html/ch11.html)
- [Flaky Tests at Google and How We Mitigate Them](https://testing.googleblog.com/2016/05/flaky-tests-at-google-and-how-we.html)
- [Where do our flaky tests come from?](https://testing.googleblog.com/2017/04/where-do-our-flaky-tests-come-from.html)
- [Appendix I: Verification and Validation Plan Outline - NASA](https://www.nasa.gov/reference/appendix-i-verification-and-validation-plan-outline/)
- [ETSI ES 201 873-1 V4.17.1 §24.1](https://www.etsi.org/deliver/etsi_es/201800_201899/20187301/04.17.01_60/es_20187301v041701p.pdf)
- [The Oracle Problem in Software Testing: A Survey](https://doi.org/10.1109/tse.2014.2372785)（简介与摘要）
