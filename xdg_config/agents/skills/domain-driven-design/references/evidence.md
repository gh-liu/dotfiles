# Evidence and field notes

Use these sources to check a disputed modeling choice. Research identifies recurring problems; it does not select an aggregate, service boundary, or consistency guarantee for a particular business.

## What the studies measured

| Source | Evidence | Implication for the skill |
| --- | --- | --- |
| [Özkan, Babur & van den Brand, *Domain-Driven Design in software development*](https://doi.org/10.1016/j.jss.2025.112537) (2025) | Systematic review of 36 peer-reviewed studies. The authors report gaps in empirical evaluation and challenges with expertise and onboarding. | Require a concrete business case for added modeling effort. Do not promise a universal productivity gain. |
| [Zhong et al., *Domain-Driven Design for Microservices: An Evidence-Based Investigation*](https://doi.org/10.1109/TSE.2024.3385835) (2024) | Review of 34 studies and a survey of 63 practitioners. Participants varied in their understanding of domain modeling artifacts. | Validate terminology against examples and trace the model into the implementation. The study concerns microservices, not all DDD projects. |
| [Sangabriel-Alarcón et al., *Domain-Driven Design in Microservices-Based Systems Development*](https://doi.org/10.1134/S0361768824700749) (2024) | Thematic review of 35 articles. Identifying microservices was a leading motivation; implementations varied. | Treat a context as a candidate boundary to investigate, not a deployment instruction. |

These reviews may cover overlapping papers. Do not add their sample sizes or treat reported use as evidence of effectiveness.

### Recheck the data

The [Zenodo replication package, v1](https://doi.org/10.5281/zenodo.13294975) accompanies the third study. Count distinct nonempty `ID` values in `Primary studies.csv` (35), not spreadsheet rows. In `Codes and frequency.csv`, the authors report these coding frequencies:

| Code | Frequency |
| --- | ---: |
| Microservices identification | 27 |
| Bounded context as microservice | 22 |
| Domain experts interaction required | 6 |
| Specification gap between DDD models and implementation | 5 |

The codes can overlap. These are counts in the review's coding scheme, not percentages of teams, independent trials, or success rates.

## Where to look when a model fails

- **A word has different meanings.** [Eric Evans, *Domain-Driven Design Reference*](https://www.domainlanguage.com/wp-content/uploads/2016/05/DDD_Reference_2015-03.pdf) defines the scope of a model. Martin Fowler's [Bounded Context](https://martinfowler.com/bliki/BoundedContext.html) illustrates the different meanings of “meter”; [Ubiquitous Language](https://martinfowler.com/bliki/UbiquitousLanguage.html) explains how conversations test the model.
- **A workflow is unclear.** [DDD Crew's starter process](https://github.com/ddd-crew/ddd-starter-modelling-process) and [Bounded Context Canvas](https://github.com/ddd-crew/bounded-context-canvas) offer discovery prompts, not mandatory deliverables. Mathias Verraes describes [facilitating EventStorming](https://verraes.net/2013/08/facilitating-event-storming/). His [guide to message names](https://verraes.net/2019/06/messaging-patterns-natural-language-message-names/) distinguishes requests from facts.
- **Unrelated writes conflict.** Vaughn Vernon's *Effective Aggregate Design*, [part I](https://www.dddcommunity.org/wp-content/uploads/files/pdf_articles/Vernon_2011_1.pdf) and [part II](https://www.dddcommunity.org/wp-content/uploads/files/pdf_articles/Vernon_2011_2.pdf), contrasts object navigation with consistency boundaries. Check which facts must change together before adopting asynchronous coordination.
- **An external model leaks into local rules.** Microsoft's [anti-corruption layer](https://learn.microsoft.com/en-us/azure/architecture/patterns/anti-corruption-layer) and [tactical DDD guide](https://learn.microsoft.com/en-us/azure/architecture/microservices/model/tactical-domain-driven-design) illustrate translation and responsibility boundaries. Their deployment examples are not prerequisites.
- **A boundary looks clean in a diagram but changes spread.** Shopify's [initial modularization](https://shopify.engineering/deconstructing-monolith-designing-software-maximizes-developer-productivity) and [follow-up](https://shopify.engineering/shopify-monolith) explain why public interfaces alone did not resolve cycles and poor change locality. Check real dependencies and co-changes before splitting a process.
- **A retry might repeat a business effect.** [Amazon Builders' Library, *Making retries safe with idempotent APIs*](https://aws.amazon.com/builders-library/making-retries-safe-with-idempotent-APIs/) describes ambiguous timeouts and caller-provided request IDs. Verify the actual provider contract; the refund example is illustrative, not a guarantee about payment APIs.
