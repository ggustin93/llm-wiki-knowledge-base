# From documents to a navigable knowledge base

[![CI](https://github.com/ggustin93/llm-wiki-knowledge-base/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/ggustin93/llm-wiki-knowledge-base/actions/workflows/ci.yml)
[![Python 3.9+](https://img.shields.io/badge/Python-3.9%2B-3776AB)](docs/setup.md#setup)
[![Tested on macOS and Ubuntu](https://img.shields.io/badge/tested_on-macOS_%7C_Ubuntu-526579)](.github/workflows/ci.yml)
[![Apache 2.0 licence](https://img.shields.io/badge/license-Apache_2.0-405b78)](LICENSE)

This project turns a private document collection into a wiki that people can browse and agents can query. It adapts Andrej Karpathy’s [LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f) pattern. An agent uses a large language model (LLM) at ingestion to write linked pages about projects, organisations, concepts and sources. Each fact must cite its source.

People read the wiki in a local [Quartz](https://github.com/jackyzha0/quartz) site. To answer a question, the agent starts with the wiki and uses [qmd](https://github.com/tobi/qmd) to search the underlying sources when needed (retrieval-augmented generation, RAG).

[Architecture](#architecture) · [AI Act demo](#ai-act-demo) · [Atlas](#atlas-a-small-bilingual-example) · [Evaluation](#evaluation) · [Next steps](#next-steps) · [Setup](docs/setup.md)

## Architecture

![Docling converts PDF and Office files, Crawl4AI converts web pages and a local parser reads e-mails. All three produce Markdown for the agent to summarise. The agent consults the wiki before searching sources with qmd. Reviewers check edits in Quartz.](docs/assets/wiki-architecture.svg)

The [conversion script](scripts/convert.sh) prepares Markdown locally. Originals stay outside Git and the local Quartz site.

- **Documents.** [Docling](https://github.com/docling-project/docling) converts PDF and Office files, with OCR for scanned pages. A separate parser reads e-mails.
- **Web pages.** [Crawl4AI](https://github.com/unclecode/crawl4ai) converts saved HTML or pages from a list of public URLs. Put HTML files in `raw/originals/` or list one URL per line in `raw/urls.txt`, then run `scripts/convert.sh`. The [web importer](docs/setup.md#web-pages) keeps a dated record and an HTML snapshot for each URL. It follows no links. JavaScript rendering is optional.

A local privacy filter such as [Presidio](https://github.com/data-privacy-stack/presidio) or OpenAI’s [Privacy Filter](https://github.com/openai/privacy-filter) can mask personal data before the model reads the sources. This step is [optional](docs/setup.md#data-protection). The template itself masks only the names, addresses and phone numbers it recognises in e-mails. Web pages receive no automatic masking.

The [wiki schema](AGENTS.md) instructs the agent to [summarise each source](scripts/templates/page-source.md), update related pages and flag conflicting claims for human review.

To answer a question, the agent reads the [wiki index](wiki/index.md) and relevant pages first. If evidence is missing, it searches the converted sources with qmd and can [propose a wiki update](docs/example/traces/reponse-seule.md).

qmd indexes each passage in two ways. A keyword index finds exact terms, such as a date or a reference number. An embedding, a vector computed by a small local model, places passages of similar meaning close together: a semantic search can then find a passage that shares no word with the question, or that is written in another language. Hybrid search, which the agent uses by default, combines both rankings.

### Compared with conventional RAG

| | Conventional RAG | This project |
|---|---|---|
| **Synthesis** | At each question, from retrieved passages | At ingestion, in wiki pages, then when a source or a page changes |
| **What persists** | An index of passages | Linked pages recording relations between documents, dates and conflicting claims |
| **What people read** | The answer and the retrieved passages | The pages themselves, which they can review and correct |
| **Main cost** | Per question | Upfront ingestion and upkeep |

**Limits.** A summary may omit an exception or become outdated, hence the citation required for each fact. The approach is also bounded by corpus size: each document adds a page to write and review, and a line to the index the agent reads before every question. Karpathy reports that the pattern works at around a hundred sources; this project has run it only on two short fictional documents and on a 6,400-word extract of the EU AI Act, so the size at which it [stops being practical](docs/served-rag.md) is unknown.

### What the adaptation adds

- **Privacy safeguards.** People are referred to by initials; a [local directory](scripts/annuaire.py), never committed, links these to names. [Git hooks](scripts/hooks/) refuse commits containing e-mail addresses, phone numbers or known full names. The model is the one step that may run elsewhere: with a hosted model, the documents the agent reads leave the machine, so choose the [provider](docs/setup.md#data-protection) accordingly. A local model could take over this step in future, which this project has not tested.
- **Checked citations.** Each fact in the wiki must cite its converted source. A [lint script](scripts/lint-wiki.sh) reports broken links, citations to missing sources and pages without incoming links; it does not verify the claims themselves.
- **Local search.** [qmd](https://github.com/tobi/qmd) keeps the wiki and the sources in two separate collections of a single local index file. It needs no vector database server, and it computes the embeddings on the machine.
- **Local reading.** [Quartz](docs/example/web-interface.md) serves the wiki as a local site with links between pages. A [demo interface](docs/atlas-search/README.md) adds source previews on citations and a network view of the pages. Reading requires no model; a capable LLM is needed only to write the wiki and to answer questions.

## AI Act demo

The [demo](docs/atlas-search/README.md) applies the approach to an extract of the EU AI Act: Articles 3, 6, 16, 26 and 27, and Annex III. An agent wrote [19 linked pages](docs/ai-act-ux/base/README.md) by role, topic and article. You can read how the wiki summarises the duties of a deployer, open the exact paragraph behind each statement, and go from a paragraph back to the pages that cite it.

**The pages are not legal advice.** A language model wrote them and no human has reviewed them. They cover part of a [consolidated version dated 27 July 2026](https://eur-lex.europa.eu/eli/reg/2024/1689/2026-07-27/eng), and only the Official Journal is authentic.

For this demo, a [dedicated extractor](docs/ai-act-ux/extraire.py) reads an [HTML archive from Cellar](docs/ai-act-ux/README.md#reproducing-the-extract-offline), the EU Publications Office’s repository. It derives passage identifiers from the legal numbering and records the hierarchy, cross-references and byte range of each passage in the archive. The [Markdown conversion](docs/ai-act-ux/convertir.py) keeps these identifiers so readers can follow a citation to the exact paragraph.

<details>
<summary>Why does this demo use a dedicated extractor?</summary>

A local check compared four conversions of the [full HTML archive](docs/ai-act-ux/manifeste.json) with the [extract](docs/ai-act-ux/extrait.json). After normalising whitespace, all 179 passage texts appeared in order in the Markdown from [Crawl4AI](https://github.com/unclecode/crawl4ai) 0.9.7, [MarkItDown](https://github.com/microsoft/markitdown) 0.1.10 and [Trafilatura](https://github.com/adbar/trafilatura) 2.4.0 (with `favor_recall=True`). The original text fields (`orig`) in [Docling](https://docling-project.github.io/docling/usage/supported_formats/) 2.155.0 also matched all 179. Its Markdown matched 103 of 179, rising to 179 when curly and straight single quotes were treated alike.

This check covered text alone. In Docling’s JSON, [Article 6(1)](docs/ai-act-ux/extrait.md#article-6-classification-rules-for-high-risk-ai-systems) and point (a) both sit directly under the document body. The dedicated extractor places point (a) under paragraph 1, flags its reference to Annex I as outside the extract and records its [location in the HTML](docs/ai-act-ux/README.md#finding-a-passage-in-the-source).

</details>

With Python 3.9+ and qmd installed, run this command from the repository root. The first run may download the embedding model.

```sh
python3 -I docs/atlas-search/serve.py --ai-act
```

![The Deployer page of the wiki, with a preview of the paragraph behind one of its citations](docs/assets/ai-act-deployer.png)

In [Search](http://127.0.0.1:8787/#search), try **“How long must logs be kept?”**. The first result is Article 26(6), with its six-month minimum and its exceptions. *Cited in* lists the wiki pages that rely on it. The interface displays passages and never generates an answer.

![Article 26(6) opened from the search results, with links to the wiki pages that cite it](docs/assets/ai-act-passage.png)

**Network** shows how the pages link to one another. Selecting a page, here Deployer, highlights the roles, topics and article summaries it links to.

![The page network, with Deployer selected and its links to twelve other pages highlighted](docs/assets/ai-act-network.png)

### Atlas, a small bilingual example

Without `--ai-act`, the same command opens Atlas: two fictional documents in French, nine wiki pages, and questions in French or English. It shows [each step of a run](docs/example/README.md), from the original files to the answers, and [compares keyword, semantic and hybrid search](docs/atlas-search/README.md#retrieval-results).

## Evaluation

The prototype has been checked on two small text corpora: Atlas, two fictional documents, and the AI Act extract of 6,400 words. Each result is given with the step that would extend it. Neither corpus went through PDF conversion or OCR.

| Measure | Result | Next step |
|---|---|---|
| [Agent answers](docs/example/README.md#results), Atlas | **4 of 4 correct**, including one that rightly reports that the documents give no answer | More runs, on questions written by a third party |
| [Source retrieval](docs/atlas-search/README.md#original-questions), Atlas | **6 of 6 queries** return every required section in the first three results, in hybrid and in semantic search: three questions, each in French and in English. Keyword search alone found none for these full questions | A larger index: this one holds ten sections |
| [Citation targets](docs/ai-act-ux/ingestion.md), AI Act | **689 of 689 citations** open the passage they name. Of the 179 passages of the extract, 144 are cited outside the article summaries | A human sample, to judge whether each passage supports its sentence |
| [Review by other agents](docs/ai-act-ux/ingestion.md#review), AI Act | **Three rounds: 65 corrections asked, 64 applied.** Two agents of the writer’s model family read every page against the legal text and asked for 42, 3 of them critical. A third rechecked the 195 passages changed and asked for nine, none critical. A model of another family then read every page and asked for 14, 3 of which it rated critical: 13 were applied and one was rejected | A person, on a random sample of statements |
| [Sealed test set](docs/ai-act-ux/README.md#sealing-the-test-set), AI Act | **12 tasks with their answer key**, in four categories, three of them deliberately undecidable. A model of another family wrote them. They were sealed with a SHA-256 hash before the wiki was written, and its writer never saw them | A person verifies the answer key, then the reader study can start |

**Each check catches what the previous one cannot.** The automatic checks establish that every citation opens the right passage. The reviews by agents then found errors of meaning, which those checks cannot see, and a model of another family found points that the writer’s own family had read past. Almost all were of one kind: a short sentence that had lost a condition, an addressee or a qualifier such as “high-risk”. A fault this regular can be targeted in the instructions of the writer and of the reviewer. No person has read the pages yet. Faithfulness to the law, time saved for a reader and any advantage over direct search or RAG remain to be measured, and the reader study has its instruments ready.

## Next steps

1. **A human check of the claims.** Draw 100 statements at random from the AI Act pages. Two reviewers, at least one of them human, judge whether the cited passage supports each one.
2. **A reader study.** The [pilot](.scratch/ai-act-ux/spec.md) compares [two versions of a reader](docs/ai-act-ux/lecteur/README.md), with and without the wiki, over the same search. The tools are ready and twelve tasks were sealed before ingestion. A person must verify the answer key before anyone takes part.
3. **Agent answers.** A [separate comparison](docs/served-rag.md#evaluate-the-current-workflow-first) would test whether starting from the wiki improves them.
4. **A guided way to add sources.** Adding documents currently takes a script and an agent session. A local interface would let people add files or public web pages, search them straight away, and approve what a model may read before any text leaves the machine.
5. **Detection of personal data.** Compare [Presidio](https://github.com/data-privacy-stack/presidio) and [Privacy Filter](https://github.com/openai/privacy-filter) on fictional documents in French and Dutch, counting what each one misses and what it masks by mistake, before adding either to the pipeline.

## Setup

Follow the [setup guide](docs/setup.md) to create a private knowledge base and review the [data protection guidance](docs/setup.md#data-protection) before ingestion.

Run `tests/run.sh atlas` to check the Atlas example offline. The [test guide](docs/setup.md#tests) describes the full suite and the checks that use real models.

## Authorship

Guillaume Gustin designed the architecture and decides which changes to merge. AI agents wrote the code under his supervision. Other agents reviewed most changes, and automated tests run in CI.
