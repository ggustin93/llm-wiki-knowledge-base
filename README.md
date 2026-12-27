# Private knowledge base

A template for compiling private documents into a version-controlled Markdown wiki. An LLM agent runs the conversion scripts, writes a summary page for each document and answers questions. The [agent rules](AGENTS.md) (in French) require each factual claim to cite its source document. A person reviews and corrects the pages, and Git records each change.

Asked *“When did the delivery date change?”*, the agent is instructed to read the wiki first, to search the converted documents when the wiki does not answer, and to cite what it used. The answer can then be checked against the sources.

**Before setup**, decide which model providers may process the documents. With a hosted model, everything the agent reads, during ingestion and when answering, is sent to the provider, even though search and the website run locally.

![Atlas project page showing that the committee set delivery for 31 August 2026 and rejected Beta’s request for 15 September 2026](docs/assets/web-interface.png)

*[Screenshot](docs/example/web-interface.md) of the Atlas project page in the local web interface. Citations in grey are inactive because the site does not publish the source documents.*

The [Atlas example](docs/example/README.md) records one run on two fictional documents, from conversion to five answers. The traces show how the agent distinguished a requested extension from the approved deadline and when it consulted the sources. A single run cannot establish answer accuracy.

## Usage

Start in a clone of this template, on macOS or Linux, with a configured Git identity. An agent that can read the repository, edit Markdown and run the scripts is required.

```sh
scripts/new-kb.sh ../my-kb my-kb
cd ../my-kb
```

Edit `PROJECT.md` to set the project context, confidentiality rules, permitted providers and wiki language. Agent instructions and script messages are in French. The page template, from which the linter reads its required section headings, and the review checklist also assume a French wiki: adapt them for another language.

Run `scripts/setup.sh` inside `my-kb`. It installs the Git hooks, checks the prerequisites, and sets up [qmd](https://github.com/tobi/qmd) for search and [Quartz](https://github.com/jackyzha0/quartz) for browsing. The prerequisites are Python 3.9 or later, uv, Node 22 (22.22 or later) and a version of pandoc that reads PPTX; on macOS, Homebrew and its `sqlite` package as well. The script installs qmd globally if it is absent, then updates and embeds every qmd collection on the machine: check qmd for remote embedding or reranking endpoints beforehand.

1. Copy the documents into `raw/originals/`.
2. Ask the agent to ingest them following [`AGENTS.md`](AGENTS.md). It runs `scripts/convert.sh`, writes cited pages, and is instructed to report contradictions rather than resolve them.
3. Run `scripts/site.sh` and open [the local wiki](http://localhost:8080). Check citations against the converted documents in `raw/md/`, and important figures, dates and tables against the originals: a conversion error is not visible in the conversion itself. On the site, links to `raw/md/` are intentionally inactive.
4. After corrections, run `scripts/lint-wiki.sh`, then `qmd update && qmd embed` to refresh the search index. Review the changes before committing or pushing.

## How it works

The template follows Andrej Karpathy’s [LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f) pattern. At ingestion, the agent writes one summary page per source and maintains pages for the actors, concepts and projects that the sources mention.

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
    git -->|"read first"| A
    Q -->|"if the wiki lacks the answer"| A
    V -.->|"corrections"| git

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

[Docling](https://github.com/docling-project/docling) converts PDF, DOCX, PPTX and XLSX files and downloads about 2 GB on first use. The scripts also handle ODT, EML, BPMN, Markdown, plain-text, JPEG and PNG files and ZIP archives; files in other formats are listed in `raw/md/inventaire.txt`. Three limits apply:

- OCR is decided once per PDF, from its average text per page. Scanned pages in a mixed PDF can remain without text, unreported.
- If Docling fails on an Office file, pandoc takes over, and page markers and image metadata are lost.
- Email attachments are not extracted.

## Relation to RAG

Question answering is a form of retrieval-augmented generation (RAG) directed by the agent: it reads the wiki index and the relevant pages, searches the converted sources when these do not answer, and generates an answer with citations. Ingestion is a separate, earlier step in which the model writes the summaries. The summaries persist in Git, where they can be reviewed beforehand. An answer persists only if it is added to the wiki.

qmd indexes the wiki and the converted sources as two collections. By default, `qmd query` expands the query with a local model, runs BM25 and vector search, merges the rankings by reciprocal rank fusion and reranks the candidates with a local model (qmd 2.9; the version is not pinned). qmd downloads its own models, about 2 GB according to its documentation, which describes the default embedding model as English-optimised; keyword stemming also targets English. A multilingual model can be set with `QMD_EMBED_MODEL`. Retrieval in other languages is untested.

No comparison with other retrieval designs has been run. See the [proposal for a shared question-answering service](docs/served-rag.md) and the two French notes based on desk research without benchmarks. The note on [retrieval approaches](docs/research/2026-12-01-base-connaissances-privee.md) recommended MarkItDown for PDFs. The note on [document conversion](docs/research/2026-12-01-conversion-documents.md) led to the choice of Docling because it supports local OCR, reconstructs tables and exports figures with page references and captions.

## Data protection

- **Storage.** Git ignores `raw/`: the originals, the conversions and the owner-only file that maps initials to names. A push shares the wiki and the other tracked files with the remote. The qmd index, stored by default in `~/.cache/qmd/`, holds the full text of the wiki and of the conversions. It is shared by all bases on the machine and is not removed with the repository.
- **Model access.** `PROJECT.md` tells the agent which providers it may use. No script enforces that choice.
- **Personal data.** The wiki is pseudonymised, not anonymised: the agent rules ask for initials, role or team, and organisation, and a local file maps initials to names. Email conversion masks the names recognised in headers, and address and number patterns. Other names, including those in quoted messages and signatures, can remain. Other formats are converted as they are.
- **Git checks.** Hooks reject files under `raw/` and, by filename, copies of the name directory and of the local lists. Outside `tests/`, they search text files for listed names and for common written forms of email addresses, phone numbers, Belgian IBANs and national register numbers; images are not read. By default, `pre-push` checks the changed files of every commit the remote lacks, so a value corrected in a later commit still blocks the push.

Client-side hooks can be bypassed: they support review and do not replace it. Compliance with data-protection law has not been assessed.

## Limitations

- **Nothing is measured.** No evaluation has been run of retrieval quality, answer accuracy and abstention, fidelity of summaries, correctness of citations, detection of contradictions, conversion and OCR errors, recall of personal-data masking, or the number of sources a reviewer can maintain.
- **Citations.** `scripts/lint-wiki.sh` checks links, the index, frontmatter, page sections and that cited files exist. It does not check page or slide locators, that every claim is cited, that the cited passage supports the claim, or that a page is current.
- **Review by sampling.** For batch ingestion, the [review checklist](scripts/templates/grille-relecture.md) (in French) has a coordinating agent check at least five randomly drawn summary pages per batch, on five facts each, before a person validates the batch. Pages outside the sample remain unverified: if 10% of a large batch were faulty, a five-page draw would contain none of them about 59% of the time.
- **Agent behaviour.** Citing sources, reporting contradictions and treating documents as data rather than instructions are rules given to the model. No script enforces them. Restrict the agent’s tools and network access when ingesting untrusted documents.
- **Web content.** The site listens on `127.0.0.1` and publishes only Markdown pages from `wiki/`: no other file is copied into it. Keep the plugins for `.canvas`, `.base` and `.excalidraw` disabled in the [Quartz configuration](quartz.config.yaml).
- **HTML and diagrams.** The linter flags common active HTML. The [site filters](scripts/quartz/sanitize-html.js) allow a short list of bare tags, show other markup as code and remove active elements. They block remote media, show a notice in the page and preserve local image paths and external links. A Content Security Policy at the start of each page’s `<head>` blocks off-site resource loads, including images requested by diagrams. Live reload uses a loopback WebSocket. Review pages written from untrusted documents.

## Tests

Run `tests/run.sh` for the offline suites. They use temporary fixtures and stand-ins for Docling, Quartz and qmd, and the runner exits with status 1 if a suite fails. The suites test the scripts: none calls a language model, so ingestion, summaries and answers are not tested.

```sh
tests/run.sh hooks lint_wiki   # selected suites
tests/run.sh --docling         # include real document conversion
tests/run.sh --quartz          # install Quartz and build a test site
tests/linux.sh                 # offline suites in Ubuntu 24.04 via Docker
```

[CI](.github/workflows/ci.yml) runs the offline suites on macOS and Ubuntu 24.04. Weekly and manual runs also exercise real Docling and Quartz on Ubuntu. Windows through WSL is untested.

## Authorship

Guillaume Gustin designed the concept and the architecture, building on Andrej Karpathy’s LLM Wiki pattern. Specialised AI agents wrote the code under his direction. Other agents reviewed most changes, and automated tests run in CI. He decides what is merged.
