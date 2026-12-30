# From documents to a navigable knowledge base

[![CI](https://github.com/ggustin93/llm-wiki-knowledge-base/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ggustin93/llm-wiki-knowledge-base/actions/workflows/ci.yml)
[![Python 3.9+](https://img.shields.io/badge/Python-3.9%2B-3776AB)](docs/setup.md#setup)
[![Tested on macOS and Ubuntu](https://img.shields.io/badge/tested_on-macOS_%7C_Ubuntu-526579)](.github/workflows/ci.yml)
[![Apache 2.0 licence](https://img.shields.io/badge/license-Apache_2.0-405b78)](LICENSE)

This project turns a private document collection into a wiki that people can browse and agents can query. It adapts Andrej Karpathy’s [LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f) pattern: an agent uses a large language model (LLM) to write linked Markdown pages, one per project, organisation, concept or source, where every fact must cite its source. Synthesis takes place once, at ingestion; a question then starts from these pages and falls back on a [qmd](https://github.com/tobi/qmd) search of the sources only when needed (retrieval-augmented generation, RAG). People read the wiki in a local [Quartz](https://github.com/jackyzha0/quartz) site. At present, every step except the model can run locally, and Git records each revision.

[Architecture](#architecture) · [AI Act demo](#ai-act-demo) · [Atlas](#atlas-a-small-bilingual-example) · [Evaluation](#evaluation) · [Next steps](#next-steps) · [Setup](docs/setup.md)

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

**Limits.** A summary may omit an exception or become outdated, hence the citation required for each fact. The approach is also bounded by corpus size: each document adds a page to write and review, and a line to the index the agent reads before every question. Karpathy reports that the pattern works at around a hundred sources; this project has run it only on two short fictional documents and on a 6,400-word extract of the EU AI Act, so the size at which it [stops being practical](docs/served-rag.md) is unknown. Whether it improves answers or helps readers [has not been measured](#next-steps).

### What the adaptation adds

- **Local conversion.** A [conversion script](scripts/convert.sh) turns PDF, Office files and e-mails into Markdown on the machine. It relies on [Docling](https://github.com/docling-project/docling), with OCR for scanned pages.
- **Privacy safeguards.** Source files stay outside Git. People are referred to by initials; a [local directory](scripts/annuaire.py), never committed, links these to names. [Git hooks](scripts/hooks/) refuse commits containing e-mail addresses, phone numbers or known full names. The model is the one step that may run elsewhere: with a hosted model, the documents the agent reads leave the machine, so choose the [provider](docs/setup.md#data-protection) accordingly. A local model could take over this step in future, which this project has not tested.
- **Checked citations.** Each fact in the wiki cites its converted source. A [lint script](scripts/lint-wiki.sh) reports broken links, citations to missing sources and pages without incoming links; it does not verify the claims themselves.
- **Local search.** [qmd](https://github.com/tobi/qmd) builds a local index of the wiki and the sources, in two separate collections. It stores keywords and embeddings, so a search can match exact terms or passages with a similar meaning. The index is a single local file, with no vector database server, and search uses a small local embedding model.
- **Local reading.** [Quartz](docs/example/web-interface.md) serves the wiki as a local site with links between pages. A [demo interface](docs/atlas-search/README.md) adds source previews on citations and a network view of the pages. Reading requires no model; a capable LLM is needed only to write the wiki and to answer questions.

## AI Act demo

The [demo](docs/atlas-search/README.md) applies the approach to an extract of the EU AI Act: Articles 3, 6, 16, 26 and 27, and Annex III. An agent wrote [19 linked pages](docs/ai-act-ux/base/README.md) by role, topic and article. You can read what a deployer must do, open the exact paragraph behind each statement, and go from a paragraph back to the pages that cite it.

With Python 3.9+ and qmd installed, run this command from the repository root. The first run may download the embedding model.

```sh
python3 -I docs/atlas-search/serve.py --ai-act
```

![The Deployer page of the wiki, with a preview of the paragraph behind one of its citations](docs/assets/ai-act-deployer.png)

**The pages are not legal advice.** A language model wrote them and no human has reviewed them. They cover part of a [consolidated version dated 27 July 2026](https://eur-lex.europa.eu/eli/reg/2024/1689/2026-07-27/eng), and only the Official Journal is authentic.

In [Search](http://127.0.0.1:8787/#search), try **“How long must logs be kept?”**. The first result is Article 26(6), with its six-month minimum and its exceptions. *Cited in* lists the wiki pages that rely on it. The interface displays passages and never generates an answer.

![Article 26(6) opened from the search results, with links to the wiki pages that cite it](docs/assets/ai-act-passage.png)

### Atlas, a small bilingual example

Without `--ai-act`, the same command opens Atlas: two fictional documents in French, nine wiki pages, and questions in French or English. It shows [each step of a run](docs/example/README.md), from the original files to the answers, and [compares keyword, semantic and hybrid search](docs/atlas-search/README.md#retrieval-results).

## Evaluation

This repository is a prototype. The checks below show that writing, linking, citation checks and retrieval work on two small text corpora, and where they fail. Neither corpus went through PDF conversion or OCR.

| Check | Result | What it does not show |
|---|---|---|
| [Agent answers](docs/example/README.md#results), Atlas | 4 of 4 correct, one of them stating that the documents give no answer | A success rate: one run, and the same model wrote the documents and the questions |
| [Source retrieval](docs/atlas-search/README.md#original-questions), Atlas | All required sections in the first three results, for 3 of 3 questions in French and in English, with hybrid and semantic search. Keyword search found none | Performance at scale: the index holds ten sections |
| [Citation targets](docs/ai-act-ux/ingestion.md), AI Act | 686 citations, all pointing to the passage they name | That the passage supports the sentence |
| [Review by other agents](docs/ai-act-ux/ingestion.md#review), AI Act | 42 findings, 3 of them critical, in pages that had passed every automatic check | That none remain: the reviewers run a model of the same family as the writer |

**A valid citation does not make a summary faithful.** Almost all of the 42 findings came from a short sentence that had lost a condition, an addressee or part of a deadline. They were corrected, but the final pages still need a human reviewer. Accuracy, time saved, and any advantage over direct search or RAG have not been measured.

## Next steps

1. **A human check of the claims.** Draw 100 statements at random from the AI Act pages. Two reviewers, at least one of them human, judge whether the cited passage supports each one.
2. **A reader study.** The [pilot](.scratch/ai-act-ux/spec.md) compares [two versions of a reader](docs/ai-act-ux/lecteur/README.md), with and without the wiki, over the same search. The tools are ready and twelve tasks were sealed before ingestion. A person must verify the answer key before anyone takes part.
3. **Agent answers.** A [separate comparison](docs/served-rag.md#evaluate-the-current-workflow-first) would test whether starting from the wiki improves them.

## Setup

Follow the [setup guide](docs/setup.md) to create a private knowledge base and review the [data protection guidance](docs/setup.md#data-protection) before ingestion.

Run `tests/run.sh atlas` to check the Atlas example offline. The [test guide](docs/setup.md#tests) describes the full suite and the checks that use real models.

## Authorship

Guillaume Gustin designed the architecture and decides which changes to merge. AI agents wrote the code under his supervision. Other agents reviewed most changes, and automated tests run in CI.
