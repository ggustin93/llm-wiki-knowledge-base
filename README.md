# Private knowledge base

An LLM agent compiles a set of private documents into a version-controlled Markdown wiki in which every fact cites the document it comes from. The source documents stay out of git, and search and the web interface run on the local machine.

![A source page in the local web interface](docs/assets/web-interface.png)

*Mock-up of a source page, invented content: each fact names its source page; people appear as initials. The graph view is optional, off by default.*

## Problem

Project knowledge sits in documents that cannot be published: reports, minutes, contracts, e-mails. A language model can answer questions about them, but two requirements are hard to meet together: a reader must be able to trace each statement to its source, and the documents must not spread further than necessary.

Retrieval-augmented generation (RAG) retrieves passages at question time and lets the model compose an answer from them. It can cite those passages, but each answer is composed anew: nothing durable is written that a person could review before the question is asked.

## Approach

This repository is a reusable template for the [LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f) pattern described by Andrej Karpathy. The agent reads each source once, at ingestion, and writes a synthesis page. A person reviews and corrects the pages, and git versions them. A script checks links, citations and page structure, and git hooks refuse commits that contain listed forms of personal data. A local hybrid search index covers the wiki and the converted sources, so a figure or a clause that no page took up can still be found.

**Data boundary.** Source documents and their conversions are git-ignored and stay on the machine, as do the search index and the web interface. Two things leave it: the wiki, which is pushed to the git remote, and the content the agent reads, which goes to the provider of its model. Each base names the permitted providers in `PROJECT.md`; that is a rule given to the agent, with no technical enforcement.

The agent rules ([`AGENTS.md`](AGENTS.md)) and the scripts' messages are in French, the working language of the project the tooling was built for. Each base sets its own drafting language in `PROJECT.md`.

## How it works

```mermaid
flowchart TB
    U(["You add<br/>your documents"])

    subgraph raw["On the machine, outside git"]
        direction LR
        O["<b>raw/originals/</b><br/>source documents,<br/>never modified"]
        M["<b>raw/md/</b><br/>Markdown<br/>conversions"]
        O -->|"convert.sh"| M
    end

    subgraph git["Versioned in git"]
        direction LR
        W["<b>wiki/</b><br/>cited pages"]
        L{{"<b>lint-wiki.sh</b><br/>checks the wiki"}}
        W --> L
        L -->|"the agent corrects"| W
    end

    S["<b>Quartz</b><br/>local site,<br/>localhost:8080"]
    Q[("<b>qmd</b><br/>local index of<br/>wiki/ and raw/md/")]
    V(["You read<br/>and verify"])
    A(["The agent answers<br/>questions"])

    U --> raw
    raw ~~~ S
    raw -->|"the agent reads, writes and cites"| git
    raw -.-> Q
    git --> S --> V
    git -.-> Q
    Q --> A

    classDef human fill:#0969da,stroke:#0969da,color:#ffffff
    classDef agent fill:#8250df,stroke:#8250df,color:#ffffff
    classDef src fill:#fff8c5,stroke:#9a6700,color:#1f2328
    classDef wiki fill:#dafbe1,stroke:#1a7f37,color:#1f2328
    classDef tool fill:#f6f8fa,stroke:#6e7781,color:#1f2328
    class U,V human
    class A agent
    class O,M src
    class W,L wiki
    class Q,S tool
    style raw fill:transparent,stroke:#bf8700,stroke-width:1.5px,stroke-dasharray:5 4
    style git fill:transparent,stroke:#2da44e,stroke-width:1.5px
```

Blue marks what the person does, purple what the agent does. The dashed frame never enters git; the green frame is versioned.

## Relation to RAG

Question answering here is already retrieval-augmented. The agent reads the wiki, then queries the local index over the converted sources ([qmd](https://github.com/tobi/qmd): BM25 and vector search, fused and reranked by local models), and answers with citations. The difference from a conventional RAG pipeline lies in when the synthesis is made and in what is kept.

| | This repository | Chunk-based RAG | Graph RAG ([LightRAG](https://github.com/HKUDS/LightRAG)) |
|---|---|---|---|
| Synthesis | Once, at ingestion | At each question | Entities and relations at indexing, the answer at each question |
| What persists | Cited Markdown pages, in git | Chunks and embeddings | A graph of entities |
| Review | Pages are read and corrected before any question | Each answer, after the fact | The graph, in a web interface |
| Model cost | Writing and reviewing each page; the search index needs local embeddings only | Embeddings at indexing, one generation per question | One model call per chunk at indexing, for each new document |
| Typical error | Faulty summary, stale page | Relevant passage not retrieved | Entity or relation wrongly extracted |
| Suited to | A corpus an agent can write up page by page | A large or fast-changing corpus | A large corpus, questions about relations between entities |

Where the model runs is a separate decision: each design works with a hosted, an EU-hosted or a local model.

### Extending to a served RAG pipeline

Three needs justify it: people other than the operator must query the base through an interface with accounts and access rights; the corpus outgrows what an agent can write and a person can review (thousands of documents, an indicative order of magnitude); or the sources change continuously and must be synchronised.

The extension reuses what the repository already produces, one step per need:

| Step | Adds | Reuses | Justified when |
|---|---|---|---|
| 1. Evaluation set | About 50 human-written questions with their expected source and page, in each source language, some without an answer. Recall@k and MRR on the existing search, then human-judged answers and citations. | The existing index | Before anything is built |
| 2. Answer service | An API or chat interface over the two existing collections | qmd's MCP and HTTP endpoints | Users who do not run an agent need answers |
| 3. Structure-aware chunks | Chunks cut along the document structure, each with its source path, page and language | docling's JSON output, page marks, `source:` frontmatter | Answers must cite a page |
| 4. Wiki as first retrieval tier | Reviewed pages retrieved before raw passages | Wiki pages and their citations | Synthesis questions fail on raw chunks |
| 5. Access control and synchronisation | Per-document rights enforced in the retrieval filter, default deny; incremental updates | — | Users hold different rights |
| 6. Graph index | Extraction of entities and relations | — | Relational questions on a corpus too large to compile |

A served index changes the data-protection position. It holds the converted sources, in which names are masked in e-mails only, and its answers pass neither the reviewed wiki nor the git hooks. Step 2 therefore requires, first, a defined purpose and legal basis, masking of every format before indexing (or an index of the wiki alone), a tested deletion path from a source to its chunks and vectors, retention limits on query logs, and model hosting that fits the organisation's data-protection framework.

None of this is built. No retrieval or answer accuracy has been measured on this repository: the comparison rests on the tools' documentation, surveyed in two research notes (in French) on the [approaches](docs/research/2026-12-01-base-connaissances-privee.md) and on [document conversion](docs/research/2026-12-01-conversion-documents.md).

## Data protection

The tooling reduces the exposure of personal data. It does not establish compliance, which has not been assessed.

- **Pseudonymised, not anonymised.** The wiki designates people by initials, role or team, and organisation. The directory that maps initials to full names is a local, untracked file readable by its owner only. The wiki still holds personal data.
- **What the agent reads reaches the model provider.** E-mail conversion replaces header names with initials and masks addresses and numbers; other formats are read as they are.
- **Git hooks refuse listed patterns.** `pre-commit` and `pre-push` reject tracked files that contain an e-mail address, a phone number, a Belgian IBAN or national register number, or a full name from a local list of known names. `pre-push` reads every commit the remote does not have yet, according to the remote's own references read at push time, so a value corrected by a later commit still blocks the push. They also reject the directory file and the local lists, recognised by their names, and any file under `raw/`. Hooks run on the client and can be bypassed: they support review and do not replace it.
- **Local services.** The search index and the web interface run on the machine; the site listens on `127.0.0.1` only.

## Limitations

- **A citation shows that the source exists, not that the fact is in it.** The automated check covers links, the index and the presence of sources. A citation links to the converted file and names the page, which no check verifies; accuracy is reviewed by a person, from the citations.
- **Nothing is measured.** Neither retrieval nor answer accuracy has been evaluated. The embedding model is qmd's default, and multilingual retrieval is untested.
- **Page HTML is filtered, not trusted.** The lint refuses the usual active markup (`<script>`, `<iframe>`, `on…=` attributes, `javascript:` addresses) when a page is written; it is a deny-list. The local site (`scripts/quartz/sanitize-html.js`) keeps only bare tags from a short list (`<br>`, `<details>`, `<kbd>`…) out of the HTML written in a page and shows the rest as code, then removes active elements and non-web addresses from the rendered page. Of the wiki folder, the site reads Markdown pages and `.png` images only: any other file, which the lint does not read, is ignored instead of being copied into the site, and the Quartz plugins that would build a page from a `.canvas`, `.base` or `.excalidraw` file are disabled. Diagrams are drawn in the browser by the renderer Quartz ships, which this template does not audit. Review pages written from documents you do not trust.
- **A page can go stale.** The check does not see that a source changed after its page was last updated.
- **Bounded scale.** The pattern's author estimates that the index alone holds up to about a hundred sources; local search extends this, by a margin that has not been measured.
- **Scanned PDFs.** Character recognition is applied to a PDF as a whole, not page by page; files that yield little text are reported.
- **Platforms.** The tooling is tested on macOS and Ubuntu 24.04. Conversion with docling has been run on macOS only; Windows through WSL is untried.

## Usage

Prerequisites: macOS or Linux, and a configured git identity. `scripts/setup.sh` checks the rest (Python 3.9 or later, uv, Node 22, pandoc) and prints the install command for whatever is missing.

```sh
scripts/new-kb.sh <folder> <name>   # create an empty base with the same tooling
$EDITOR <folder>/PROJECT.md         # context, languages, confidentiality, permitted providers
scripts/setup.sh                    # in the new base: local search and web interface
```

| Step | Who | How |
|---|---|---|
| Add | You | Copy the sources into `raw/originals/`. |
| Ingest | The agent | `scripts/convert.sh` converts `docx`, `pptx`, `xlsx` and `pdf` (with [docling](https://github.com/docling-project/docling)), `odt`, `eml`, `bpmn` and `zip` archives. The agent reads the conversions, writes cited pages and reports what needs a human decision. |
| Read | You | `scripts/site.sh`, then http://localhost:8080. |
| Verify | You and the agent | Review facts from their citations. `scripts/lint-wiki.sh` checks links, orphan pages, the index, frontmatter, sources, sections, active HTML and personal data, and exits with 0 when the wiki is sound. |

The full procedure, including batch ingestion and the repository layout, is in [`AGENTS.md`](AGENTS.md).

## Tests

Each suite runs alone and builds its fixtures in a temporary folder. The default run is offline: it replaces docling, Quartz and qmd with stand-ins and takes a few minutes.

```sh
tests/run.sh             # every suite; exits with 1 if one fails
tests/run.sh hooks lint_wiki   # only the suites named
tests/run.sh --docling   # also converts real files with docling (about 2 GB to download the first time)
tests/run.sh --quartz    # also installs the real Quartz and builds a test site
tests/linux.sh           # the offline run in an Ubuntu 24.04 container; requires Docker
```

## References

- [LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f), the pattern described by Andrej Karpathy.
- [qmd](https://github.com/tobi/qmd), local hybrid search.
- [docling](https://github.com/docling-project/docling), document conversion.
- [Quartz](https://github.com/jackyzha0/quartz), the web interface.
