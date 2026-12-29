# Knowledge management with an LLM wiki

[![CI](https://github.com/ggustin93/llm-wiki-knowledge-base/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ggustin93/llm-wiki-knowledge-base/actions/workflows/ci.yml)
[![Python 3.9+](https://img.shields.io/badge/Python-3.9%2B-3776AB)](docs/setup.md#setup)
[![Tested on macOS and Ubuntu](https://img.shields.io/badge/tested_on-macOS_%7C_Ubuntu-526579)](.github/workflows/ci.yml)
[![Apache 2.0 licence](https://img.shields.io/badge/license-Apache_2.0-405b78)](LICENSE)

This project adapts Andrej Karpathy’s [LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f) pattern to private document collections. During ingestion, an LLM agent updates a Markdown knowledge base, links related findings and cites the supporting passages.

Readers can follow a decision back to its sources. When the wiki leaves a question open, the agent combines **keyword and semantic search** to find relevant passages in the converted documents.

![Two documents feed one wiki page. The supplier requested 15 September, but the committee approved 31 August 2026. The answer cites the minutes.](docs/assets/wiki-concept.svg)

*In the fictional Atlas project, the [wiki page](docs/example/wiki/projets/atlas.md) connects a [supplier’s request](docs/example/originaux/atlas/atlas-rapport-t1-2026.md) to the [committee’s decision](docs/example/originaux/atlas/atlas-comite-2026-04-23.md).*

[Architecture](#architecture) · [Atlas demo](#atlas-demo) · [Evaluation](#evaluation) · [Room for improvement](#room-for-improvement) · [Setup](docs/setup.md)

## Architecture

The [agent instructions](AGENTS.md) call for a [summary of each source](scripts/templates/page-source.md), updates to related pages and human review of conflicting accounts. Reviewers can inspect the wiki in Quartz and correct it in Git.

![Originals are converted to Markdown. The agent maintains the wiki under human review. Two collections share one qmd index. For each question the agent reads the wiki first, then searches sources if needed.](docs/assets/wiki-architecture.svg)

For retrieval-augmented generation (RAG), the agent starts with the [wiki index](wiki/index.md). [qmd](https://github.com/tobi/qmd) keeps wiki pages and [converted sources](scripts/convert.sh) in two collections within one local search index.

## Atlas demo

The [local demo](docs/atlas-search/README.md) offers three ways to explore the same two French documents and nine wiki pages. It uses a temporary search index. Readers can search, browse and verify passages without generating a new answer.

With Python 3.9+ and qmd installed, run this command from the repository root. The first run may download the embedding model.

```sh
python3 -I docs/atlas-search/serve.py
```

### Search

In [Search](http://127.0.0.1:8787/#search), try **“Which delivery deadline was approved?”** EmbeddingGemma 300M represents the English question and French passages as vectors. Semantic and Hybrid ranked the committee’s decision first and the supplier’s request second. Keyword found no matches.

![The committee decision and the supplier’s request in separate search results](docs/assets/atlas-search.png)

For *29 mai 2026*, Hybrid and Keyword ranked the [handover table](docs/example/conversions/atlas/atlas-comite-2026-04-23.md#4-remises-intermédiaires) first. Semantic missed it in the top three. [Compare the rankings](docs/atlas-search/README.md#retrieval-results) or [try qmd in a terminal](docs/atlas-search/terminal.md).

### Wiki

The [project page](http://127.0.0.1:8787/#wiki/projets/atlas) brings the original, requested and approved dates together. Hover over the first citation or focus it with Tab to check the decision against the minutes.

![Wiki preview of section 3 of the minutes confirming the 31 August deadline](docs/assets/atlas-preview.png)

### Network

Select the supplier [Beta](http://127.0.0.1:8787/#network/acteurs/beta) to highlight its connections. Follow *Contrôle qualité* ↗ to see how Beta checks the plans. Each line represents a [link between wiki pages](docs/atlas-search/README.md#page-network).

![Network with Beta selected and links to the project, the client, two concepts and two source summaries](docs/assets/atlas-network.png)

## Evaluation

### What the Atlas demo showed

The [four original questions](docs/example/questions.md) were written before ingestion. In one [French-language run](docs/example/traces/reponses.md), the agent answered the first three from the wiki alone. Each answer matched the key and cited the relevant source sections. The agent copied all four references from the wiki without opening the documents.

| Scenario | Observed behaviour |
| --- | --- |
| Reconciling two documents | The agent distinguished the original deadline (30 June), the supplier’s request (15 September) and the committee’s decision (31 August). |
| Missing information | For the fourth question, the agent searched with `grep`, read both documents and declined to infer a daily penalty. |
| Incomplete summary | A [fresh agent](docs/example/traces/reponse-seule.md) traced a [detail omitted from the wiki](docs/example/question-ajoutee.md) to a note on a folder flap. This question was added after ingestion. |

In a [separate search check](docs/atlas-search/README.md#original-questions), **how many results did a reader need to scan to find all required sections?** Hybrid and Semantic returned the same rankings for each full query.

| Question | French query | English query |
| --- | ---: | ---: |
| Plans digitised | 1 | 1 |
| Original, requested and approved deadlines | 2 | 2 |
| Box number on the movement slip | 3 | 1 |

The previews contained all required facts for all three French queries and two of their English translations. For the movement slip, the English query ranked the right section first, but the preview omitted the second paragraph containing the answer, *box 7*.

These [observations](docs/example/README.md#limits) cover two fictional French documents. The same model wrote the documents and original questions, then answered in a separate session. One coordinator graded the answers.

### Planned evaluation

**Does starting from the wiki help an agent give more accurate, better-supported answers than searching the sources directly?**

The [proposed comparison](docs/served-rag.md#evaluate-the-current-workflow-first) would use the same independently written questions, model and context budget for both workflows. Reviewers would score answers without knowing which workflow produced them.

The primary measure would be the share of answerable questions where the answer is complete, correct and supported by citations for every required fact. We would report correct abstentions separately.

## Room for improvement

| Open question | Next check |
| --- | --- |
| Can readers verify claims? | Check summaries against cited passages. Record whether excerpts contain the evidence and how long verification takes. |
| How does the agent handle gaps and conflicts? | Count unsupported answers, unnecessary refusals and missed contradictions separately. |
| What survives conversion and masking? | Check scanned tables and measure missed identifiers and false positives on labelled fictional records. |
| How much can one person review? | Track minutes and corrections per source as the collection grows. |

## Setup

Follow the [setup guide](docs/setup.md) to create a private base. Conversion and search can run locally. A hosted model receives any passages the agent sends it. Review [data protection](docs/setup.md#data-protection) before ingestion.

Run `tests/run.sh atlas` to check the published example offline. The [test guide](docs/setup.md#tests) describes the full suite and the checks that use real models.

## Authorship

Guillaume Gustin designed the concept and the architecture, building on Andrej Karpathy’s LLM Wiki pattern. Specialised AI agents wrote the code under his direction. Other agents reviewed most changes, and automated tests run in CI. He decides what is merged.
