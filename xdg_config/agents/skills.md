# 工程技能的判断依据与参考资料

从扣款案例看不同技能怎样配合，或按问题查阅对应章节。每节标题链接到实际的 `SKILL.md`，正文链接到支持判断的资料。技能分组与用途见[资源目录](README.md)，编写规则见[维护指南](../../agents/skills/README.md)。

## 同一笔扣款，六种不同的判断

以下为假设案例。客户端在付款后超时，重试后看到了两条记录。用户要求加一把锁。

| 该做的判断 | 此时已有的证据 | 下一步要弄清什么 |
| --- | --- | --- |
| 澄清并陈述问题 | 用户看到两条记录 | 两条是请求日志、支付意图，还是已入账流水？只有后者能直接支持重复入账的报告。 |
| 确定验收标准 | 已确认同一次购买只能扣一次 | 怎样识别同一次购买？合法的新购买能否继续？失败后允许多久仍处于处理中？ |
| 划分职责并比较方案 | 同一请求可能同时到达两个实例 | 进程锁覆盖不了两个实例。数据库唯一约束可以限制本地行数，支付渠道的实际扣款还需要独立证据。 |
| 写契约和决策记录 | 支付渠道可能已扣款但响应丢失 | 对外说明重试返回什么、如何查询最终结果。另行记录为何依赖渠道的幂等保证，以及保证失效时何时复议。 |
| 复现、评审与测试 | 顺序重试未出现重复 | 加入并发、超时后重试与两笔合法购买。比较基线与修改版的真实副作用，避免只数函数调用。 |
| 校准判定器与归因 | 某次测试通过 | 用“所有请求都拒绝”和“本地一行、渠道扣两次”反例检验判定器。再分别移除改动，区分方案贡献与测试盲区。 |

这里最容易误判的是证据的适用范围。数据库中只有一行，能支持本地唯一性。若业务约束针对实际扣款，仍需核对渠道流水，或明确说明替身能模拟到哪一步。

## 阅读范围

书籍与论文提供判断方法，工具文档说明特定实现的行为。各节将这些依据用于工程场景，具体操作按项目契约和授权范围执行。部分资料只核对了书目、摘要或节选。文中场景供复核判断使用，论文中的数据仅适用于其报告的实验条件。

## 理解现状与排障

这组的对象是现有代码和已发生的故障（涵盖代码、日志、监控、链路与运行环境）。

### [`code-reading`](../../agents/skills/code-reading/SKILL.md) · 摸清模块边界并沿调用解释行为

读代码时，先用 [Sillito 等人的研究][questions-programmers-ask-during-software-evolution] 的问题分类确定要解释的是“谁调用它”“值从哪来”还是“改动会影响谁”。[Hermans][the-programmer-s-brain] 和 [Goedecke][how-to-read-code] 帮助缩小一次阅读需要记住的上下文，[Spinellis][code-reading-the-open-source-perspective] 和 [Naur][programming-as-theory-building] 则提醒读者重建实现背后的设计理由与归属边界。把设计理由暂列为解释，直到契约、测试或历史记录能支持它。

要确认动态分派选中了哪个实现，可参照 [VS Code 调试指南][vs-code-debugging] 检查实际调用栈。跨进程时，借助 [OpenTelemetry][context-propagation] 的上下文传播连接请求。一次轨迹能证明这次走了哪条路径，不能排除其他配置下的分支。分析变更时固定输入和配置，同时沿调用方和被调用方两个方向追踪。用 [Legacy Seam][legacy-seam] 描述替换点时，也要说明测试替换了哪些真实行为。

**检验场景**　用两个同名实现和一次运行轨迹，检查解释能否指出实际调用的是哪一个。

### [`debugging`](../../agents/skills/debugging/SKILL.md) · 跨代码与运行环境定位首次偏离

[Zeller《Why Programs Fail》][why-programs-fail]、[Agans][about-the-book-debugging-rules] 和 [Google SRE 排障指南][google-sre-effective-troubleshooting] 都把排障建立在可观察差异上。动手猜代码前，先查看日志、监控指标、链路追踪、告警时间线与近期发布或配置变更，并在本地与线上表现不同时比对环境变量、配置、依赖版本、数据状态与网络/TLS，先区分代码缺陷与配置、环境、数据或外部依赖故障。先写出互相竞争的解释，以及能让它们产生不同预测的最小检查。[Fowler 的差异调试][diff-debugging] 与 [git bisect][git-git-bisect-documentation] 适合把回归缩到版本区间，前提是同一判据在候选版本上都有意义。构建不了的中间版本应记为无法判断。

[Delta Debugging][simplifying-and-isolating-failure-inducing-input] 通过删减输入找出仍能触发错误的组合，[Zeller 的因果链研究][isolating-cause-effect-chains-from-computer] 通过干预程序状态追踪因果链。前者缩小复现条件，后者检验机制。若回归由混合改动引入，需隔离最小触发改动集，并留意耦合改动的联合撤销。若只有某个调度顺序才失败，先保存运行轨迹和复现频率，别把一次重跑成功当成推翻假设的证据。

**检验场景**　若坏版本同时换了依赖和配置，单独回退其中一项能否改变同一个失败结果？

## 定义问题与选择方案

这组的对象是要解决的问题、完成标准、候选方案与量化比较。

### [`problem-definition`](../../agents/skills/problem-definition/SKILL.md) · 界定真实问题与可观察通过条件

[Problem Frames][problem-frames-analysing-and-structuring-software] 和 [Zave 与 Jackson][four-dark-corners-of-requirements-engineering] 把环境事实、希望取得的结果和系统能控制的行为分开，[IREB 术语表][cpre-online-glossary-cpre] 可用于核对需求术语。用户提出缓存时，先确认当前发生了什么、谁受影响，以及外部系统能提供什么保证。若“必须使用现有缓存”已经是硬约束，就保留它。

按 [英国 Home Office][what-makes-a-good-interview]、[GOV.UK 深度访谈指南][using-in-depth-interviews-service-manual] 和 [GOV.UK 服务标准][gov-uk-understand-users-and-their] 的访谈方法，从一次真实经历找证据。结合 [Shape Up][shape-up-set-boundaries] 的投入边界和 [Conversational Stories][conversational-stories] 的对话方式，仅追问能改变范围、优先级或验收结论的分歧。用户不确定时，用两个会导致不同选择的场景说明差别。

陈述问题时，[Lamport][state-the-problem-before-describing-the] 要求问题脱离具体修法也能成立，[Shape Up 的提案写法][shape-up-write-the-pitch] 则强调用具体故事说明为什么值得做。结合 [Bettenburg 等人][what-makes-a-good-bug-report] 对缺陷报告的调查与 [Joel Spolsky][painless-bug-tracking]、[Mozilla][mozilla-bug-writing-guidelines] 的复现指南，优先留下能让别人重现差异的信息，包括触发条件、可见结果和预期行为的依据。[Google SRE 事故复盘样例][google-sre-incident-postmortem-example-for] 和 [GitHub Issues][syntax-for-issue-forms-github-docs] 提醒把影响、触发与成因分开记录；若问题是新能力，写清目前无法完成的任务和期望结果，不虚构回归。

界定完成标准时，将 [Robertson 夫妇][writing-the-requirements] 的可度量验收条件与 [Specification by Example][specification-by-example]、[Given–When–Then][given-when-then]、[Example Mapping][cucumber-example-mapping] 的具体例子配对。[Defining Liveness][defining-liveness] 和 [Recognizing Safety and Liveness][recognizing-safety-and-liveness] 区分安全性与活性：一次重复扣款就能推翻“至多扣一次”，而要把“最终完成”转成有界检查，必须明确依赖恢复、重试与时限假设。[Google SRE 的 SLO 指南][google-sre-continuous-improvement-to-get] 可用于约定统计窗口和分母，不能代替业务方决定阈值。

**检验场景**　删除“加锁”后，读者还能否复现两次提交导致重复扣款的现象？“至多扣一次”允许永远不扣款——合法请求应在什么条件下完成？

### [`solution-design`](../../agents/skills/solution-design/SKILL.md) · 在约束下设计并比较候选方案

[QOC][questions-options-and-criteria] 把问题、选项和标准分开。用 [The Hard Parts 第七章][software-architecture-the-hard-parts-7] 和 [ATAM][the-architecture-tradeoff-analysis-method] 挑出能改变取舍的场景，再用 [YAGNI][yagni]、[Shape Up 的风险分析][risks-and-rabbit-holes] 检查额外复杂度解决的是当前需要还是未来猜测。保留能满足目标的最小方案作为比较基线。

[端到端原则][end-to-end-arguments-in-system] 和 [抽象泄漏原则][the-law-of-leaky-abstractions] 帮助判断保证应由哪一层承担。例如传输层重试改善可达性，业务层仍需判定扣款是否生效。按 [NASA 决策分析][nasa-6-8-decision-analysis] 记录会改变选择的不确定性，同时对比权威写入一致性归属与跨版本兼容/回滚成本。能靠一次小实验排除的风险，优先给出该实验和判据。

**检验场景**　缓存位置与失效策略通常可以组合。哪种部署条件会使其中某个组合不可行？

### [`decision-analysis`](../../agents/skills/decision-analysis/SKILL.md) · 量化比较与稳定性检验

[NASA 决策分析][nasa-6-8-decision-analysis]、[GOV.UK MCDA 指南][gov-uk-mcda] 与 [Keeney 和 Raiffa][decisions-with-multiple-objectives] 指出，加权评分只在资格明确、指标尺度可比且满足可加性时成立。先排除确定违反硬约束的候选；若有候选资格未明或合格不足两个，就停在筛选阶段。为每项指标定义 0–1 尺度与单位后，再按这段改善对用户的价值确定权重；串联瓶颈或互补能力会破坏可加性，此时应停止加权汇总并转向直接可测结果。借助模型做判断性评分时，参考 [MT-Bench 与 Chatbot Arena][judging-llm-as-a-judge] 保持证据呈现对称、成对比较交换顺序、区分评分与置信度，并逐次核对返回状态与答案类型。输入完整后用代码复算并做权重/评分敏感性分析，只有唯一领先且结论稳定时才推荐。

**检验场景**　A 得分为 (1, 0)、B 为 (0, 1)；权重在 0.6/0.4 与 0.4/0.6 之间翻转领先者时，是否报告 0.5 分界点并保留推荐？

## 规划与实现

这组的对象是已定方案的实施步骤与代码实现结构。

### [`implementation-planning`](../../agents/skills/implementation-planning/SKILL.md) · 将已定方案拆成可验证的实施步骤

结合 [Specification by Example][specification-by-example]、[Given–When–Then][given-when-then]、[Example Mapping][cucumber-example-mapping] 与 [NASA 需求验证矩阵][nasa-appendix-d-rvm]，从已选定方案出发检查代码、契约与测试，将每条重要规则落成带起始条件、动作、预期结果和禁止副作用的具体用例，映射到已有检查与待补用例，并按依赖顺序给出影响文件与验证方法。遇到局部未决决策时只标出受阻步骤，继续规划独立部分；简单局部修复保持轻量。

**检验场景**　首次扣款成功但响应丢失后重试，计划是否覆盖最终扣款次数核对，并将未决的重试返回值语义单独标出？

### [`code-implementation`](../../agents/skills/code-implementation/SKILL.md) · 围绕变化组织实现与安全边界

[Parnas][on-the-criteria-to-be-used] 按需要隐藏的设计决定分解模块，[Ousterhout][a-philosophy-of-software-design] 强调接口替调用方承担多少复杂性。将两者合用，先问下一次变化会迫使哪些调用方一起改，再考虑 [Extract Function][refactoring-extract-function] 的函数提取。仅把一段长流程拆成多次跳转，可能增加阅读成本。

[Parse, Don’t Validate][parse-don-t-validate]、[Minsky][ocaml-for-the-masses-why-the]、[matklad][what-is-an-invariant] 和 [Rust 类型状态][typestate-programming-the-embedded-rust-book] 从解析、类型与状态转移保护不变量。类型适合排除本地不合法状态，并发唯一性与跨 `await`/I/O 的状态转移还需在共享写入边界保证；同时控制并发 fan-out 上界、避免事务内持锁调外网，并把语法解析与对象级鉴权/路径规范化分开。涉及跨版本或持久化格式变更时采用 expand–migrate–contract 分阶段演进。按 [Fowler《Refactoring》][refactoring] 和 [预备性重构][an-example-of-preparatory-refactoring] 先做可验证的等价重构，再引入业务变化，便于判断回归来自哪一步。

**检验场景**　替换输入格式时，哪些业务调用点还要重复判断字段是否合法？提取函数后是否真的减少了这种依赖？

## 测试、评审与验证

这组的对象是测试设计、观点/产物评审与结果验收判定。

### [`behavior-testing`](../../agents/skills/behavior-testing/SKILL.md) · 设计能捕获错误的测试

用 [Feathers][working-effectively-with-legacy-code] 的替换点控制难以构造的依赖，按 [Google 的测试替身章节][software-engineering-at-google] 与 [测试保真度指南][google-testing-blog-increase-test-fidelity] 考虑替身偏差。[Google 的行为测试建议][test-behaviors-not-methods] 和 [Playwright 指南][playwright-best-practices] 共同指向调用方可观察的断言。若行为依赖数据库事务或文件权限，在获授权的环境中用真实组件验证该契约。若只能使用替身，说明还缺少哪些证据。

[Yuan 等人的研究][simple-testing-can-prevent-most-critical] 说明在所研究的系统中，简单的错误处理测试也能发现严重缺陷，[Luo 等人的研究][an-empirical-analysis-of-flaky-tests] 和 [Fowler][eradicating-non-determinism-in-tests] 补充不稳定测试的成因。注入写失败时同时看返回值、残留状态和重试。遇到偶发失败先隔离时间、顺序与共享状态，保留首次失败证据。

**检验场景**　模拟写入失败后，检查调用方收到的错误、持久化状态和重试效果。只断言 mock 调用次数会漏掉什么？

### [`critical-review`](../../agents/skills/critical-review/SKILL.md) · 审查观点、设计产物与代码改动

[Wiegers][peer-reviews-in-software-a-practical]、[Software Engineering at Google][software-engineering-at-google-code-review] 与 [Google 评审指南][google-what-to-look-for-in] 界定了评审目标与检查范围，[微软的评审研究][expectations-outcomes-and-challenges-of-modern] 与 [Google 的反馈建议][better-feedback-makes-for-faster-reviews]、[尊重式评审实践][google-testing-blog-code-health-respectful] 强调可回应性与影响排序。按产物成熟度匹配证据：观点与结论看前提和推理，提案看问题与假设，规格看契约能否拒绝近似错误，计划看依赖与可验证性，代码或配置看可达触发条件、基线对比与不变量。每条重要发现先尝试反证，撤销被推翻的项，区分确认缺陷、未核实风险和可选建议。

**检验场景**　看到可空字段被解引用时，是否先查入口校验和调用路径，并在基线已有该问题时避免误报为新增回归？

### [`verification`](../../agents/skills/verification/SKILL.md) · 对照既定要求收集证据并做三态判定

参考 [Software Engineering at Google · 测试概览][software-engineering-at-google-testing]、[Google 偶发测试治理][google-flaky-tests]、[NASA 验证计划大纲][nasa-appendix-i-vv]、[ETSI 判定规则][etsi-verdict-rules] 与 [Test Oracle 综述][the-oracle-problem-in-software-testing]，逐项核对预期结果来源、最小充分检查与适用版本条件。独立观察最终状态；对禁止发生的副作用，必要时核查操作记录以防事后还原掩盖违规。原检查受阻时仅用能证明同一主张的替代检查并公开缺口；冲突观察全部保留，单次重试通过不能抹去已确认违规。总判定遵循严格优先级：任一要求确认违反判 `Fail`，否则任一要求未决判 `Inconclusive`，全部有充分证据通过才判 `Pass`。

**检验场景**　一项检查因环境缺失受阻、另一项证实重复扣款时，分项是否为 `Inconclusive` 与 `Fail`，总判定是否为 `Fail`？

## 交付提交

这组的对象是可独立核查的提交。

### [`git-commit`](../../agents/skills/git-commit/SKILL.md) · 保持提交可单独核查

[Pro Git][pro-git-contributing-to-a-project]、[Herzig 与 Zeller][the-impact-of-tangled-code-changes] 与 [Linux 补丁指南][submitting-patches-the-essential-guide-to] 共同支持按可解释的变化拆分。[Chris Beams][how-to-write-a-git-commit] 说明如何把目的写进提交说明。若更改契约时必须同步迁移调用方与测试，就一起交付。一个文件也可能包含两个可独立回退的目的。

[Git 对象模型][git-git-objects]、[git diff][git-git-diff-documentation] 和 [git add][git-git-add] 解释工作区、索引与提交树的差别。用部分暂存后，工作区测试可能借用了下一次提交的修复。按 [git bisect][git-git-bisect-documentation] 的回归定位需求检查中间提交，必要时独立检验索引快照。历史重写的授权范围由项目决定。

**检验场景**　工作区有尚未暂存的修复时，如何确认提交本身也能通过测试？

## 可选技能（`optional-skills/`）

以下专项技能保留源码与参考资料，不参与默认全局加载，按需启用。

### [`performance-profiling`](optional-skills/performance-profiling/SKILL.md) · 识别测量偏差

[SRE 黄金信号][google-sre-sre-responsibilities-and-management] 和 [The Tail at Scale][the-tail-at-scale] 从用户看到的延迟、流量与错误出发，[Gregg《Systems Performance》][systems-performance] 和 [USE 检查表][use-method-linux-checklist] 从资源使用、排队与错误查找原因。先定位端到端关键路径，再用 [Gregg 的 Off-CPU 分析][linux-perf-events-off-cpu-time] 检查等待与阻塞。仅看 CPU 火焰图会遗漏线程未运行时的耗时。

[Brooker 的负载模型分析][open-and-closed-omission-and-collapse] 与 [Grafana k6][open-and-closed-models] 解释客户端等待如何改变实际到达率。闭环适合模拟固定并发用户，独立到达的请求则需关注计划发出量、实际发出量与丢弃量。结合 [Mytkowicz 等人的测量研究][producing-wrong-data-without-doing-anything] 和 [主动基准分析][active-benchmarking]，测量时固定构建参数与运行环境，同时检查负载生成器是否先饱和。这个 skill 只负责定位当前瓶颈，不负责提出优化方案或判定改动后的收益。

**检验场景**　服务停顿时记录计划到达量与实际发出量。两次压测负载不同，就不能只凭 p99 判断当前慢在哪里。

### [`domain-driven-design`](optional-skills/domain-driven-design/SKILL.md) · 围绕不变量划分一致性边界

[Evans][domain-driven-design-eric-evans]、[Ubiquitous Language][ubiquitous-language] 和 [Bounded Context][bounded-context] 先解决术语归属，[Vernon 的实现指南][implementing-domain-driven-design]、[Effective Aggregate Design][effective-aggregate-design-part-i-modeling] 和 [微软的战术 DDD 指南][microsoft-tactical-ddd] 再解决哪些变化必须共同提交。拿一个具体命令问领域专家，假如系统在两次写入之间停机，什么状态绝对不能对外出现？由答案决定一致性边界。

[Helland][life-beyond-distributed-transactions] 讨论跨实体事务不可依赖时的设计，[AWS 的幂等 API 实践][making-retries-safe-with-idempotent-apis] 补充重试时怎样辨认同一意图。两个请求载荷相同也可能是两次购买。定义请求身份、冲突参数的处理和去重期限，再决定跨边界采用同步协调、异步收敛还是补偿。

**检验场景**　订单已提交但库存消息重复到达时，哪个边界拥有去重责任？何时允许短暂不一致？

### [`verifier-building`](optional-skills/verifier-building/SKILL.md) · 校准可复用判定器

[Test Oracle 综述][the-oracle-problem-in-software-testing] 和 [The Debugging Book][asserting-expectations-the-debugging-book] 要求解释正确答案如何得知。结合 [Jason Wei 的验证成本分析][asymmetry-of-verification-and-verifier-s]，先判断验证是否比生成更可靠、更便宜。只能检查部分性质时，在判定结果中明确覆盖范围。例如一条 SQL 查询能执行，并不能证明返回了正确的行。

[The Fuzzing Book][the-fuzzing-book-mutation-analysis] 与 [Just 等人的实验][are-mutants-a-valid-substitute-for] 让人工变异和真实历史错误互相校准。[Anthropic 的 Agent 评估实践][demystifying-evals-for-ai-agents]、[OpenAI 的评估指南][openai-evaluation-best-practices] 和 [奖励模型过度优化研究][scaling-laws-for-reward-model-overoptimization] 则提醒，反复优化同一评分器可能让评分上升而实际质量下降。向搜索过程提供能帮助修正错误的反馈，同时用独立保留集估计误放、误拒与不可判定比例。

**检验场景**　准备一个格式正确但结论错误的输出，以及一个表达不同但语义正确的输出，分别测误放和误拒。

### [`ablation-study`](optional-skills/ablation-study/SKILL.md) · 限定因果结论

[Cohen][empirical-methods-for-artificial-intelligence]、[Trustworthy Online Controlled Experiments][trustworthy-online-controlled-experiments] 和 [Lipton 与 Steinhardt][troubling-trends-in-machine-learning-scholarship] 支持在动手前写出想归因的变化、主要指标与反证。依据 [Bouthillier 等人的研究][accounting-for-variance-in-machine-learning] 控制任务采样、初始化和调参。先按任务配对，重复运行估计同一任务的噪声。十次重复同一任务不能代替十个独立任务。

[NIST][7-3-1-2-confidence-intervals] 解释配对差值的区间估计，[RLiable][rliable-reliable-evaluation-and-reporting] 与 [Google 的评分者研究][building-better-ai-benchmarks-how-many] 提醒关注任务和评价者的变异。按 [NIST 的单因素分析][nist-one-variable-at-a-time]，怀疑交互时增加组合条件。删掉 A 后结果变差，只能说明在其余配置固定时 A 有贡献，不能据此宣布 A 在所有配置下都不可缺少。

**检验场景**　若 A 只在启用 B 时有效，比较基线、A、B、A+B 四组。报告 A 在两种 B 状态下分别带来多少变化。

### [`technical-writing`](optional-skills/technical-writing/SKILL.md) · 按读者任务组织内容

[Diátaxis][di-taxis-the-compass] 用读者的目标区分文档类型，[Google 的读者分析][audience]、[Defra][how-to-improve-user-needs-defra] 和 [Google 工程文档实践][software-engineering-at-google-documentation] 帮助根据读者已有知识和维护成本取舍内容。要执行操作的读者先看前提和步骤，要决定是否采纳的人先看结论、代价与关键证据。把详细背景链接出去。

[Williams][style-lessons-in-clarity-and-grace] 和 [Gopen 与 Swan][the-science-of-scientific-writing] 解释读者如何依靠主语、动作与句末信息建立理解。结合 [Google 技术写作实践][teaching-the-art-of-great-documentation] 和 [微软操作说明指南][writing-step-by-step-instructions-microsoft]，操作手册应把影响判断的条件放在动作前面。让未参加讨论的人试读，观察他会在哪一步误判成功或错过恢复条件。

**检验场景**　交给值班工程师一份操作说明。读者能否在执行前判断适用范围，执行后识别成功、失败和恢复条件？

### [`agents-md-authoring`](optional-skills/agents-md-authoring/SKILL.md) · 检验仓库指令的净效果

[Google 的文档实践][software-engineering-at-google-documentation]、[Anthropic 的上下文工程][effective-context-engineering-for-ai-agents] 和 [Agent Skills][equipping-agents-with-agent-skills-anthropic] 提供常驻说明与按需加载的取舍。先查 [Codex][codex-custom-instructions-with-agents-md]、[Copilot][adding-repository-custom-instructions-for-github]、[Claude Code][how-claude-remembers-your-project-claude] 支持的文件名与作用范围，再核实目标工具实际加载了什么。[Agent READMEs][agent-readmes-an-empirical-study-of] 是仓库文件使用情况的观察研究，常见写法未必提高任务成功率。

[Lulla 等人][on-the-impact-of-agents-md] 在 10 个仓库的 124 个 PR 上报告运行时间中位数下降 28.64%，输出 token 数中位数下降 16.58%。[Gloaguen 等人][evaluating-agents-md] 在另一组基准中观察到推理成本增加超过 20%，成功率倾向下降。[Khatri 的小样本消融研究][do-context-files-help-coding-agents] 提醒区分缺少仓库信息和执行能力不足。输出 token、总成本和任务成功率不能互相替代。在本项目比较指令效果时，可同时记录指令加载、目标错误、任务通过率与成本。

**检验场景**　固定任务、模型、起始版本与检查，比较有无某条指令时的错误率、成本和其他任务回退。只看到代理复述规则还不够。

[questions-programmers-ask-during-software-evolution]: <https://dl.acm.org/doi/10.1145/1181775.1181779> "Questions Programmers Ask During Software Evolution Tasks"
[the-programmer-s-brain]: <https://www.manning.com/books/the-programmers-brain> "The Programmer’s Brain"
[how-to-read-code]: <https://www.seangoedecke.com/how-to-read-code/> "How to Read Code"
[code-reading-the-open-source-perspective]: <https://www.informit.com/store/code-reading-the-open-source-perspective-9780201799408> "Code Reading: The Open Source Perspective"
[programming-as-theory-building]: <https://doi.org/10.1016/0165-6074(85)90032-8> "Programming as theory building"
[vs-code-debugging]: <https://code.visualstudio.com/docs/introvideos/debugging> "VS Code · Debugging"
[context-propagation]: <https://opentelemetry.io/docs/concepts/context-propagation/> "Context propagation"
[legacy-seam]: <https://www.martinfowler.com/bliki/LegacySeam.html> "Legacy Seam"
[why-programs-fail]: <https://dl.acm.org/doi/10.5555/1718010> "Why Programs Fail"
[about-the-book-debugging-rules]: <https://debuggingrules.com/about-the-book/> "About the Book – Debugging Rules!"
[google-sre-effective-troubleshooting]: <https://sre.google/sre-book/effective-troubleshooting/> "Google SRE · Effective Troubleshooting"
[diff-debugging]: <https://www.martinfowler.com/bliki/DiffDebugging.html> "Diff Debugging"
[git-git-bisect-documentation]: <https://git-scm.com/docs/git-bisect> "Git - git-bisect Documentation"
[simplifying-and-isolating-failure-inducing-input]: <https://doi.org/10.1109/32.988498> "Simplifying and isolating failure-inducing input"
[isolating-cause-effect-chains-from-computer]: <https://dl.acm.org/doi/10.1145/587051.587053> "Isolating Cause-Effect Chains from Computer Programs"
[google-sre-sre-responsibilities-and-management]: <https://sre.google/sre-book/monitoring-distributed-systems/> "Google SRE: SRE Responsibilities and Management Frameworks"
[the-tail-at-scale]: <https://research.google/pubs/the-tail-at-scale/> "The Tail at Scale"
[systems-performance]: <https://www.brendangregg.com/systems-performance-2nd-edition-book.html> "Systems Performance"
[use-method-linux-checklist]: <https://www.brendangregg.com/USEmethod/use-linux.html> "USE Method · Linux Checklist"
[linux-perf-events-off-cpu-time]: <https://www.brendangregg.com/blog/2015-02-26/linux-perf-off-cpu-flame-graph.html> "Linux perf_events Off-CPU Time Flame Graph"
[open-and-closed-omission-and-collapse]: <https://brooker.co.za/blog/2023/05/10/open-closed.html> "Open and Closed, Omission and Collapse"
[open-and-closed-models]: <https://grafana.com/docs/k6/latest/using-k6/scenarios/concepts/open-vs-closed/> "Open and closed models"
[producing-wrong-data-without-doing-anything]: <https://dl.acm.org/doi/10.1145/1508244.1508275> "Producing wrong data without doing anything obviously wrong!"
[active-benchmarking]: <https://www.brendangregg.com/activebenchmarking.html> "Active Benchmarking"
[problem-frames-analysing-and-structuring-software]: <https://books.google.com/books/about/Problem_Frames.html?id=8fqIP83Q2IAC> "Problem Frames: Analysing and Structuring Software Development Problems - M. A. Jackson - Google Books"
[four-dark-corners-of-requirements-engineering]: <https://doi.org/10.1145/237432.237434> "Four Dark Corners of Requirements Engineering"
[cpre-online-glossary-cpre]: <https://cpre.ireb.org/en/downloads-and-resources/glossary> "CPRE Online Glossary – CPRE"
[what-makes-a-good-interview]: <https://hodigital.blog.gov.uk/2018/02/06/what-makes-a-good-interview/> "What Makes a Good Interview?"
[using-in-depth-interviews-service-manual]: <https://www.gov.uk/service-manual/user-research/using-in-depth-interviews> "Using in-depth interviews - Service Manual - GOV.UK"
[gov-uk-understand-users-and-their]: <https://www.gov.uk/service-manual/service-standard/point-1-understand-user-needs> "GOV.UK · Understand Users and Their Needs"
[shape-up-set-boundaries]: <https://basecamp.com/shapeup/1.2-chapter-03> "Shape Up · Set Boundaries"
[conversational-stories]: <https://martinfowler.com/bliki/ConversationalStories.html> "Conversational Stories"
[state-the-problem-before-describing-the]: <https://lamport.azurewebsites.net/pubs/state-the-problem.pdf> "State the Problem Before Describing the Solution"
[shape-up-write-the-pitch]: <https://basecamp.com/shapeup/1.5-chapter-06> "Shape Up · Write the Pitch"
[what-makes-a-good-bug-report]: <https://doi.org/10.1145/1453101.1453146> "What makes a good bug report?"
[painless-bug-tracking]: <https://www.joelonsoftware.com/2000/11/08/painless-bug-tracking/> "Painless Bug Tracking"
[mozilla-bug-writing-guidelines]: <https://bugzilla.mozilla.org/page.cgi?id=bug-writing.html> "Mozilla · Bug Writing Guidelines"
[google-sre-incident-postmortem-example-for]: <https://sre.google/sre-book/example-postmortem/> "Google SRE: Incident Postmortem Example for Outage Resolution"
[syntax-for-issue-forms-github-docs]: <https://docs.github.com/en/communities/using-templates-to-encourage-useful-issues-and-pull-requests/syntax-for-issue-forms> "Syntax for issue forms - GitHub Docs"
[writing-the-requirements]: <https://www.informit.com/articles/article.aspx?p=1929849&seqNum=7> "Writing the Requirements"
[specification-by-example]: <https://www.manning.com/books/specification-by-example> "Specification by Example"
[given-when-then]: <https://www.martinfowler.com/bliki/GivenWhenThen.html> "Given When Then"
[cucumber-example-mapping]: <https://cucumber.io/docs/bdd/example-mapping/> "Cucumber · Example Mapping"
[defining-liveness]: <https://doi.org/10.1016/0020-0190(85)90056-0> "Defining liveness"
[recognizing-safety-and-liveness]: <https://link.springer.com/article/10.1007/BF01782772> "Recognizing Safety and Liveness"
[google-sre-continuous-improvement-to-get]: <https://sre.google/workbook/implementing-slos/> "Google SRE - Continuous Improvement To Get Reliability"
[domain-driven-design-eric-evans]: <https://www.informit.com/store/domain-driven-design-tackling-complexity-in-the-heart-9780132181266> "Domain-Driven Design · Eric Evans"
[ubiquitous-language]: <https://martinfowler.com/bliki/UbiquitousLanguage.html> "Ubiquitous Language"
[bounded-context]: <https://martinfowler.com/bliki/BoundedContext.html> "Bounded Context"
[implementing-domain-driven-design]: <https://www.informit.com/store/implementing-domain-driven-design-9780321834577> "Implementing Domain-Driven Design"
[effective-aggregate-design-part-i-modeling]: <https://www.dddcommunity.org/wp-content/uploads/files/pdf_articles/Vernon_2011_1.pdf> "Effective Aggregate Design Part I: Modeling a Single Aggregate"
[microsoft-tactical-ddd]: <https://learn.microsoft.com/en-us/azure/architecture/microservices/model/tactical-domain-driven-design> "Microsoft · Tactical DDD"
[life-beyond-distributed-transactions]: <https://15799.courses.cs.cmu.edu/fall2013/static/papers/cidr07p15.pdf> "Life Beyond Distributed Transactions"
[making-retries-safe-with-idempotent-apis]: <https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/?did=ba_card> "Making retries safe with idempotent APIs"
[questions-options-and-criteria]: <https://doi.org/10.1207/s15327051hci0603&4_2> "Questions, Options, and Criteria"
[software-architecture-the-hard-parts-7]: <https://www.thoughtworks.com/content/dam/thoughtworks/documents/books/bk_software_architecture_hard_parts_ch7_en.pdf> "Software Architecture · The Hard Parts（第 7 章）"
[the-architecture-tradeoff-analysis-method]: <https://www.sei.cmu.edu/library/the-architecture-tradeoff-analysis-method/> "The Architecture Tradeoff Analysis Method"
[yagni]: <https://martinfowler.com/bliki/Yagni.html> "Yagni"
[risks-and-rabbit-holes]: <https://basecamp.com/shapeup/1.4-chapter-05> "Risks and Rabbit Holes"
[end-to-end-arguments-in-system]: <https://dl.acm.org/doi/10.1145/357401.357402> "End-to-end arguments in system design"
[the-law-of-leaky-abstractions]: <https://www.joelonsoftware.com/2002/11/11/the-law-of-leaky-abstractions/> "The Law of Leaky Abstractions"
[nasa-6-8-decision-analysis]: <https://www.nasa.gov/reference/6-8-decision-analysis/> "NASA §6.8 · Decision Analysis"
[on-the-criteria-to-be-used]: <https://doi.org/10.1145/361598.361623> "On the Criteria To Be Used in Decomposing Systems into Modules"
[a-philosophy-of-software-design]: <https://web.stanford.edu/~ouster/cgi-bin/book.php> "A Philosophy of Software Design"
[refactoring-extract-function]: <https://refactoring.com/catalog/extractFunction.html> "Refactoring · Extract Function"
[parse-don-t-validate]: <https://lexi-lambda.github.io/blog/2019/11/05/parse-don-t-validate/> "Parse, Don’t Validate"
[ocaml-for-the-masses-why-the]: <https://queue.acm.org/doi/10.1145/2030256.2038036> "OCaml for the Masses: Why the next language you learn should be functional: Queue: Vol 9, No 9"
[what-is-an-invariant]: <https://matklad.github.io/2023/10/06/what-is-an-invariant.html> "What is an Invariant?"
[typestate-programming-the-embedded-rust-book]: <https://doc.rust-lang.org/embedded-book/static-guarantees/typestate-programming.html> "Typestate Programming - The Embedded Rust Book"
[refactoring]: <https://www.martinfowler.com/books/refactoring.html> "Refactoring"
[an-example-of-preparatory-refactoring]: <https://martinfowler.com/articles/preparatory-refactoring-example.html> "An example of preparatory refactoring"
[peer-reviews-in-software-a-practical]: <https://www.informit.com/store/peer-reviews-in-software-a-practical-guide-9780201734850> "Peer Reviews in Software: A Practical Guide"
[software-engineering-at-google-code-review]: <https://abseil.io/resources/swe-book/html/ch09.html> "Software Engineering at Google · Code Review"
[google-what-to-look-for-in]: <https://google.github.io/eng-practices/review/reviewer/looking-for.html> "Google · What to Look For in a Code Review"
[expectations-outcomes-and-challenges-of-modern]: <https://www.microsoft.com/en-us/research/wp-content/uploads/2016/02/ICSE202013-codereview.pdf> "Expectations, Outcomes, and Challenges of Modern Code Review"
[modern-code-review-a-case-study]: <https://research.google/pubs/modern-code-review-a-case-study-at-google/> "Modern Code Review: A Case Study at Google"
[small-cls]: <https://google.github.io/eng-practices/review/developer/small-cls.html> "Small CLs"
[better-feedback-makes-for-faster-reviews]: <https://testing.googleblog.com/2023/08/testing-on-toilet-presents.html> "Better Feedback Makes for Faster Reviews"
[google-testing-blog-code-health-respectful]: <https://testing.googleblog.com/2019/11/code-health-respectful-reviews-useful.html> "Google Testing Blog: Code Health: Respectful Reviews == Useful Reviews"
[working-effectively-with-legacy-code]: <https://www.informit.com/store/working-effectively-with-legacy-code-9780132931779> "Working Effectively with Legacy Code"
[software-engineering-at-google]: <https://abseil.io/resources/swe-book/html/ch13.html> "Software Engineering at Google"
[google-testing-blog-increase-test-fidelity]: <https://testing.googleblog.com/2024/02/increase-test-fidelity-by-avoiding-mocks.html> "Google Testing Blog: Increase Test Fidelity By Avoiding Mocks"
[test-behaviors-not-methods]: <https://testing.googleblog.com/2014/04/testing-on-toilet-test-behaviors-not.html> "Test Behaviors, Not Methods"
[playwright-best-practices]: <https://playwright.dev/docs/best-practices> "Playwright · Best Practices"
[simple-testing-can-prevent-most-critical]: <https://www.usenix.org/conference/osdi14/technical-sessions/presentation/yuan> "Simple Testing Can Prevent Most Critical Failures"
[an-empirical-analysis-of-flaky-tests]: <https://dl.acm.org/doi/10.1145/2635868.2635920> "An empirical analysis of flaky tests"
[eradicating-non-determinism-in-tests]: <https://martinfowler.com/articles/nonDeterminism.html> "Eradicating Non-Determinism in Tests"
[the-oracle-problem-in-software-testing]: <https://doi.org/10.1109/tse.2014.2372785> "The Oracle Problem in Software Testing: A Survey"
[asserting-expectations-the-debugging-book]: <https://www.debuggingbook.org/html/Assertions.html> "Asserting Expectations - The Debugging Book"
[asymmetry-of-verification-and-verifier-s]: <https://www.jasonwei.net/blog/asymmetry-of-verification-and-verifiers-law> "Asymmetry of verification and verifier’s rule — Jason Wei"
[the-fuzzing-book-mutation-analysis]: <https://www.fuzzingbook.org/html/MutationAnalysis.html> "The Fuzzing Book · Mutation Analysis"
[are-mutants-a-valid-substitute-for]: <https://doi.org/10.1145/2635868.2635929> "Are Mutants a Valid Substitute for Real Faults in Software Testing?"
[demystifying-evals-for-ai-agents]: <https://www.anthropic.com/research/demystifying-evals-for-ai-agents> "Demystifying Evals for AI Agents"
[openai-evaluation-best-practices]: <https://developers.openai.com/api/docs/guides/evaluation-best-practices> "OpenAI · Evaluation Best Practices"
[scaling-laws-for-reward-model-overoptimization]: <https://openai.com/index/scaling-laws-for-reward-model-overoptimization/> "Scaling laws for reward model overoptimization"
[empirical-methods-for-artificial-intelligence]: <https://mitpress.mit.edu/9780262534178/> "Empirical Methods for Artificial Intelligence"
[trustworthy-online-controlled-experiments]: <https://www.cambridge.org/core/books/trustworthy-online-controlled-experiments/D97B26382EB0EB2DC2019A7A7B518F59> "Trustworthy Online Controlled Experiments"
[troubling-trends-in-machine-learning-scholarship]: <https://queue.acm.org/doi/full/10.1145/3317287.3328534> "Troubling Trends in Machine Learning Scholarship: Some ML papers suffer from flaws that could mislead the public and stymie future research.: Queue: Vol 17, No 1"
[accounting-for-variance-in-machine-learning]: <https://arxiv.org/abs/2103.03098> "Accounting for Variance in Machine Learning Benchmarks"
[7-3-1-2-confidence-intervals]: <https://www.itl.nist.gov/div898/handbook/prc/section3/prc312.htm> "7.3.1.2. Confidence intervals for differences between means"
[rliable-reliable-evaluation-and-reporting]: <https://research.google/blog/rliable-towards-reliable-evaluation-reporting-in-reinforcement-learning/> "RLiable · Reliable Evaluation and Reporting"
[building-better-ai-benchmarks-how-many]: <https://research.google/blog/building-better-ai-benchmarks-how-many-raters-are-enough/> "Building better AI benchmarks: How many raters are enough?"
[nist-one-variable-at-a-time]: <https://www.itl.nist.gov/div898/handbook/pri/section2/pri212.htm> "NIST · One Variable at a Time"
[pro-git-contributing-to-a-project]: <https://git-scm.com/book/en/v2/Distributed-Git-Contributing-to-a-Project> "Pro Git · Contributing to a Project"
[the-impact-of-tangled-code-changes]: <https://doi.org/10.1109/msr.2013.6624018> "The Impact of Tangled Code Changes"
[submitting-patches-the-essential-guide-to]: <https://docs.kernel.org/process/submitting-patches.html> "Submitting patches: the essential guide to getting your code into the kernel — The Linux Kernel documentation"
[how-to-write-a-git-commit]: <https://cbea.ms/git-commit/> "How to Write a Git Commit Message"
[git-git-objects]: <https://git-scm.com/book/en/v2/Git-Internals-Git-Objects> "Git - Git Objects"
[git-git-diff-documentation]: <https://git-scm.com/docs/git-diff> "Git - git-diff Documentation"
[git-git-add]: <https://git-scm.com/docs/git-add> "Git · git add"
[software-engineering-at-google-documentation]: <https://abseil.io/resources/swe-book/html/ch10.html> "Software Engineering at Google · Documentation"
[effective-context-engineering-for-ai-agents]: <https://www.anthropic.com/engineering/effective-context-engineering-for-ai-agents> "Effective Context Engineering for AI Agents"
[equipping-agents-with-agent-skills-anthropic]: <https://www.anthropic.com/research/equipping-agents-for-the-real-world-with-agent-skills> "Equipping agents with Agent Skills Anthropic"
[codex-custom-instructions-with-agents-md]: <https://learn.chatgpt.com/docs/agent-configuration/agents-md> "Codex · Custom Instructions with AGENTS.md"
[adding-repository-custom-instructions-for-github]: <https://docs.github.com/en/copilot/how-tos/copilot-on-github/customize-copilot/add-custom-instructions/add-repository-instructions> "Adding repository custom instructions for GitHub Copilot - GitHub Docs"
[how-claude-remembers-your-project-claude]: <https://code.claude.com/docs/en/memory> "How Claude remembers your project - Claude Code Docs"
[agent-readmes-an-empirical-study-of]: <https://arxiv.org/html/2511.12884> "Agent READMEs: An Empirical Study of Context Files for Agentic Coding"
[on-the-impact-of-agents-md]: <https://arxiv.org/html/2601.20404v2> "On the Impact of AGENTS.md Files on the Efficiency of AI Coding Agents"
[evaluating-agents-md]: <https://arxiv.org/abs/2602.11988> "Evaluating AGENTS.md（预印本）"
[do-context-files-help-coding-agents]: <https://arxiv.org/html/2607.27250> "Do Context Files Help Coding Agents?A Two-Agent Ablation Study on Real Repositories"
[di-taxis-the-compass]: <https://diataxis.fr/compass/> "Diátaxis · The Compass"
[audience]: <https://developers.google.com/tech-writing/one/audience> "Audience"
[how-to-improve-user-needs-defra]: <https://defradigital.blog.gov.uk/2016/01/22/how-to-improve-user-needs/> "How to improve user needs – Defra digital, data, technology and security"
[style-lessons-in-clarity-and-grace]: <https://www.pearson.com/en-us/subject-catalog/p/style-lessons-in-clarity-and-grace/P200000002140/9780137536603> "Style · Lessons in Clarity and Grace"
[the-science-of-scientific-writing]: <https://georgegopen.com/scientific-writing-articles/> "The Science of Scientific Writing（作者文章索引）"
[teaching-the-art-of-great-documentation]: <https://developers.googleblog.com/teaching-the-art-of-great-documentation/> "Teaching the Art of Great Documentation"
[writing-step-by-step-instructions-microsoft]: <https://learn.microsoft.com/en-us/style-guide/procedures-instructions/writing-step-by-step-instructions> "Writing step-by-step instructions - Microsoft Style Guide"
[graphical-perception]: <https://doi.org/10.2307/2288400> "Graphical Perception"
[crowdsourcing-graphical-perception]: <https://dl.acm.org/doi/10.1145/1753326.1753357> "Crowdsourcing graphical perception"
[the-visual-display-of-quantitative-information]: <https://www.edwardtufte.com/book/the-visual-display-of-quantitative-information/> "The Visual Display of Quantitative Information"
[fundamentals-of-data-visualization]: <https://clauswilke.com/dataviz/visualizing-amounts.html> "Fundamentals of Data Visualization"
[a-friendly-guide-to-choosing-a]: <https://www.datawrapper.de/blog/chart-types-guide> "A Friendly Guide to Choosing a Chart Type"
[c4-model-review-checklist]: <https://c4model.com/diagrams/checklist> "C4 Model · Review Checklist"
[what-to-consider-when-visualizing-data]: <https://www.datawrapper.de/blog/colorblindness-part2> "What to consider when visualizing data for colorblind readers"
[complex-images]: <https://www.w3.org/WAI/tutorials/images/complex/> "Complex Images"
[gov-uk-mcda]: <https://analysisfunction.civilservice.gov.uk/policy-store/an-introductory-guide-to-mcda/> "An Introductory Guide to Multi-Criteria Decision Analysis (MCDA)"
[decisions-with-multiple-objectives]: <https://www.cambridge.org/core/books/decisions-with-multiple-objectives/DEF338459C327778C3F8C4C4A682032F> "Decisions with Multiple Objectives"
[judging-llm-as-a-judge]: <https://arxiv.org/abs/2306.05685> "Judging LLM-as-a-Judge with MT-Bench and Chatbot Arena"
[nasa-appendix-d-rvm]: <https://www.nasa.gov/reference/appendix-d-requirements-verification-matrix/> "Appendix D: Requirements Verification Matrix - NASA"
[software-engineering-at-google-testing]: <https://abseil.io/resources/swe-book/html/ch11.html> "Software Engineering at Google · Testing Overview"
[google-flaky-tests]: <https://testing.googleblog.com/2016/05/flaky-tests-at-google-and-how-we.html> "Flaky Tests at Google and How We Mitigate Them"
[nasa-appendix-i-vv]: <https://www.nasa.gov/reference/appendix-i-verification-and-validation-plan-outline/> "Appendix I: Verification and Validation Plan Outline - NASA"
[etsi-verdict-rules]: <https://www.etsi.org/deliver/etsi_es/201800_201899/20187301/04.17.01_60/es_20187301v041701p.pdf> "ETSI ES 201 873-1 V4.17.1 §24.1"
