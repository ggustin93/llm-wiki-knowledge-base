# Private knowledge base

Build a Markdown wiki from private documents. An LLM agent writes summaries and answers questions. The [writing rules](AGENTS.md) require a source for each factual claim. You can review the pages, correct them and track changes in Git.

For example, ask *“When did the delivery date change?”* The agent starts with the wiki. If the answer is missing, it searches the converted documents and cites the relevant passages. You can check the dates against the originals and correct the page for the next reader.

**Before setup**, decide which model providers may process your documents. With a hosted model, document content can leave your machine even when search and the website run locally.

![Mock-up of a source page with citations and initials in the local web interface](docs/assets/web-interface.png)

*Illustrative content. The graph view is off by default.*

## Usage

Start in a clone of this template on macOS or Linux with a configured Git identity. You’ll need an agent that can read the repository, edit Markdown and run the scripts.

```sh
scripts/new-kb.sh ../my-kb my-kb
cd ../my-kb
```

Edit `PROJECT.md` to set the project context, wiki language, confidentiality rules and permitted providers. Agent instructions and script messages are in French.

Run `scripts/setup.sh` inside `my-kb`. It installs Git hooks, checks prerequisites and sets up [qmd](https://github.com/tobi/qmd) for search and [Quartz](https://github.com/jackyzha0/quartz) for browsing. You need Python 3.9+, uv, Node 22 (minimum 22.22) and a version of pandoc that reads PPTX.

1. Copy your documents into `raw/originals/`.
2. Ask the agent to ingest them following [`AGENTS.md`](AGENTS.md). It runs `scripts/convert.sh`, writes cited pages and flags contradictions for review.
3. Run `scripts/site.sh` and open [the local wiki](http://localhost:8080). Check the citations against the converted documents in `raw/md/`. Links to these files intentionally stay inactive on the site.
4. Run `scripts/lint-wiki.sh` after corrections. Review the changes before committing or pushing.

## How it works

The template follows Andrej Karpathy’s [LLM Wiki](https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f) pattern. The agent summarises each source and links related organisations, concepts and projects.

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

[Docling](https://github.com/docling-project/docling) converts PDF, DOCX, PPTX and XLSX files and downloads about 2 GB on first use. The scripts also handle ODT, EML, BPMN and ZIP files. The converter decides whether to use OCR once per PDF. If a PDF mixes text and scans, check the scanned pages for missing text.

## Relation to RAG

This workflow uses retrieval-augmented generation (RAG). The agent writes summaries during ingestion and generates an answer for each question. Both stages use the model. The summaries stay in Git for future questions and review.

qmd indexes the wiki and the converted sources separately. By default, `qmd query` combines keyword and vector search and reranks the results locally. We haven’t measured retrieval quality, answer accuracy or the number of sources a reviewer can maintain. Multilingual search remains untested.

See the [proposal for a shared question-answering service](docs/served-rag.md) and the French research notes on [retrieval approaches](docs/research/2026-12-01-base-connaissances-privee.md) and [document conversion](docs/research/2026-12-01-conversion-documents.md).

## Data protection

- **Storage.** Git ignores `raw/`, including originals, conversions and the owner-only file that maps initials to names. A push shares the wiki and other tracked files with the remote.
- **Model access.** `PROJECT.md` tells the agent which providers it may use. The scripts do not enforce that choice. Check existing qmd settings for remote model endpoints before indexing private documents.
- **Personal data.** The wiki normally uses initials, role or team, and organisation. People may still be identifiable. Email conversion masks recognised header names, addresses and numbers. Other names can remain in the text, and other formats retain personal data.
- **Git checks.** Hooks reject files under `raw/` and block copies of the name directory and local lists by filename. Outside `tests/`, they also check for known names, email addresses, phone numbers, Belgian IBANs and national register numbers. By default, `pre-push` checks changed files in every commit the remote lacks. A later correction leaves the original in Git history.

Client-side hooks can be bypassed. Review what you share. Compliance has not been assessed.

## Limitations

- **Citations.** `scripts/lint-wiki.sh` checks links, page structure and whether referenced sources exist. It cannot verify that every claim has a citation, that a passage supports the claim or that a page is current. The [review checklist](scripts/templates/grille-relecture.md) describes how to sample pages and verify facts.
- **Web content.** The site listens on `127.0.0.1`. It publishes only Markdown pages from `wiki/`: no other file is copied into the site. Keep the plugins for `.canvas`, `.base` and `.excalidraw` disabled in the [Quartz configuration](quartz.config.yaml).
- **HTML and diagrams.** The linter flags common active HTML. The [site filters](scripts/quartz/sanitize-html.js) allow a short list of bare tags, show other markup as code and remove active elements from rendered pages. Review untrusted content, especially diagrams. This project has not audited the browser’s diagram renderer.

## Tests

Run `tests/run.sh` for the offline suites. The runner uses temporary fixtures and stand-ins for Docling, Quartz and qmd. It exits with status 1 if any suite fails.

```sh
tests/run.sh hooks lint_wiki   # selected suites
tests/run.sh --docling         # include real document conversion
tests/run.sh --quartz          # install Quartz and build a test site
tests/linux.sh                 # offline suites in Ubuntu 24.04 via Docker
```

[CI](.github/workflows/ci.yml) runs the offline suites on macOS and Ubuntu 24.04. Weekly and manual runs also test real Docling and Quartz on Ubuntu. Windows through WSL remains untested.
