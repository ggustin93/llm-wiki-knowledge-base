# From documents to a navigable knowledge base

[![CI](https://github.com/ggustin93/llm-wiki-knowledge-base/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ggustin93/llm-wiki-knowledge-base/actions/workflows/ci.yml)
[![Python 3.9+](https://img.shields.io/badge/Python-3.9%2B-3776AB)](docs/setup.md#setup)
[![Tested on macOS and Ubuntu](https://img.shields.io/badge/tested_on-macOS_%7C_Ubuntu-526579)](.github/workflows/ci.yml)
[![Apache 2.0 licence](https://img.shields.io/badge/license-Apache_2.0-405b78)](LICENSE)

This project turns a private document collection into a wiki that people can browse and agents can query. It adapts Andrej Karpathy’s [LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f) pattern: an agent uses a large language model (LLM) to write linked Markdown pages, one per project, organisation, concept or source, with every fact cited. Synthesis takes place once, at ingestion; a question then starts from these pages and falls back on a [qmd](https://github.com/tobi/qmd) search of the sources only when needed (retrieval-augmented generation, RAG). People read the wiki in a local [Quartz](https://github.com/jackyzha0/quartz) site. At present, every step except the model can run locally, and Git records each revision.

[Architecture](#architecture) · [Atlas demo](#atlas-demo) · [Evaluation](#evaluation) · [Next steps](#next-steps) · [Setup](docs/setup.md)

## Architecture

![Private documents remain outside Git and the local Quartz site. Conversion is local and masks e-mails only in part. The agent maintains linked wiki pages and searches sources with qmd when needed.](docs/assets/wiki-architecture.svg)

Masking is partial: names in PDF and Office files, and some in e-mails, reach the model, and converted sources and wiki pages may still contain personal data.

The [wiki schema](AGENTS.md) instructs the agent to [summarise each source](scripts/templates/page-source.md), update related pages and flag conflicting claims for human review.

To answer a question, the agent reads the [wiki index](wiki/index.md) and relevant pages first. If evidence is missing, it searches the converted sources with qmd and can [propose a wiki update](docs/example/traces/reponse-seule.md).

### Compared with conventional RAG

| | Conventional RAG | This project |
|---|---|---|
| **Synthesis** | At each question, from retrieved passages | Once, at ingestion, in wiki pages |
| **What persists** | An index of passages | Linked pages recording relations between documents, dates and conflicting claims |
| **What people read** | The answer and the retrieved passages | The pages themselves, which they can review and correct |
| **Main cost** | Per question | Upfront ingestion and upkeep |

**Limits.** A summary may omit an exception or become outdated, hence the citation required for each fact. The approach is also bounded by corpus size: each document adds a page to write and review, and a line to the index the agent reads before every question. Karpathy reports that the pattern works at around a hundred sources; this project has run it on two short fictional documents only, so the size at which it [stops being practical](docs/served-rag.md) is unknown. Whether it improves answers or helps readers [has not been measured](#next-steps).

### What the adaptation adds

- **Local conversion.** A [conversion script](scripts/convert.sh) turns PDF, Office files and e-mails into Markdown on the machine. It relies on [Docling](https://github.com/docling-project/docling), with OCR for scanned pages.
- **Privacy safeguards.** Source files stay outside Git. People are referred to by initials; a [local directory](scripts/annuaire.py), never committed, links these to names. [Git hooks](scripts/hooks/) refuse commits containing e-mail addresses, phone numbers or known full names. The model is the one step that may run elsewhere: with a hosted model, the documents the agent reads leave the machine, so choose the [provider](docs/setup.md#data-protection) accordingly. A local model could take over this step in future, which this project has not tested.
- **Checked citations.** Each fact in the wiki cites its converted source. A [lint script](scripts/lint-wiki.sh) reports broken links, citations to missing sources and pages without incoming links; it does not verify the claims themselves.
- **Local search.** [qmd](https://github.com/tobi/qmd) builds a local index of the wiki and the sources, in two separate collections. It stores keywords and embeddings, so a search can match exact terms or passages with a similar meaning. The index is a single local file, with no vector database server, and search uses a small local embedding model.
- **Local reading.** [Quartz](docs/example/web-interface.md) serves the wiki as a local site with links between pages. A [demo interface](docs/atlas-search/README.md) adds source previews on citations and a network view of the pages. Reading requires no model; a capable LLM is needed only to write the wiki and to answer questions.

## Atlas demo

The [local demo](docs/atlas-search/README.md) uses two fictional documents in French and nine wiki pages. Its temporary search index covers ten source sections. The interface displays passages without generating answers.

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

This repository is a prototype. The first checks use a small fictional corpus, Atlas, and show that the workflow runs end to end.

**Agent answers.** In [one run in French](docs/example/README.md#results), the first three answers matched the [answer key](docs/example/questions.md), using citations from the wiki alone. For the fourth question, the agent searched with `grep`, read both documents and reported that neither specified a daily penalty.

**Source retrieval.** A [separate qmd test](docs/atlas-search/README.md#original-questions) used French and English versions of the three answerable questions. In both languages, Hybrid and Semantic returned all required sections within the first three results. For one English question, the relevant section ranked first but the preview omitted the answer.

**[Limitations](docs/example/README.md#limits).** Four questions, one run, and the same model wrote the documents and the questions. These results show feasibility. Accuracy, time savings and resource use remain to be measured.

## Next steps

1. **A larger test set.** Build it from selected extracts of the EU AI Act and seal it before ingestion, so that questions and answers stay independent of the agent.
2. **A reader study.** The [proposed pilot](.scratch/ai-act-ux/spec.md) would assess whether linked wiki summaries help readers reach correct conclusions and cite the supporting passages, with the same search results and document viewer with and without the wiki.
3. **Agent answers.** A [separate comparison](docs/served-rag.md#evaluate-the-current-workflow-first) would test whether starting from the wiki improves them.

## Setup

Follow the [setup guide](docs/setup.md) to create a private knowledge base and review the [data protection guidance](docs/setup.md#data-protection) before ingestion.

Run `tests/run.sh atlas` to check the published example offline. The [test guide](docs/setup.md#tests) describes the full suite and the checks that use real models.

## Authorship

Guillaume Gustin designed the architecture and decides which changes to merge. AI agents wrote the code under his supervision. Other agents reviewed most changes, and automated tests run in CI.
