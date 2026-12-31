# Working with a private knowledge base

[Project overview](../README.md) · [Architecture](#architecture) · [Setup](#setup) · [Document conversion](#document-conversion) · [Web pages](#web-pages) · [Data protection](#data-protection) · [Tests](#tests)

## Setup

Start in a clone on macOS or Linux with a configured Git identity and an agent that can read files, edit Markdown and run scripts. Install Python 3.9+, uv, Node 22 (22.22 or later in the 22.x series) and pandoc with PPTX input support. macOS also requires Homebrew and its `sqlite` package.

```sh
scripts/new-kb.sh ../my-kb my-kb
cd ../my-kb
```

**Before setup**, set the context, confidentiality rules, permitted providers and wiki language in `PROJECT.md`. A hosted model receives the content the agent sends it during ingestion and questioning, even when search and browsing run locally. Review [data protection](#data-protection) before adding documents.

The instructions and script messages are in French. For another wiki language, adapt the [page template](../scripts/templates/page-source.md) and [review checklist](../scripts/templates/grille-relecture.md). The linter reads mandatory headings from the template.

1. Run `scripts/setup.sh`. It checks prerequisites, installs Git hooks, prepares [Quartz](https://github.com/jackyzha0/quartz) and installs qmd globally if missing. It runs `qmd update` and `qmd embed` across **all collections on the machine**. Check any remote embedding or reranking endpoints first.
2. Copy documents into `raw/originals/` or [list public web pages](#web-pages). Ask the agent to ingest them following `AGENTS.md`.
3. Run `scripts/site.sh` and open [the local wiki](http://localhost:8080). The [Quartz site](assets/web-interface.png) keeps source documents off the site. Follow citations in `raw/md/` on disk and verify important figures, dates and tables against the originals.
4. After corrections, run `scripts/lint-wiki.sh` and refresh the index with `qmd update && qmd embed`. Review the changes before committing or pushing.

### Document conversion

[Docling](https://github.com/docling-project/docling) converts PDF, DOCX, PPTX and XLSX files. Allow about 2 GB for its first download and about 2 GB for qmd models. The scripts also handle ODT, EML, BPMN, Markdown, plain text, JPEG, PNG and ZIP archives. Check `raw/md/inventaire.txt` for skipped files and conversion warnings.

| Input | What to check |
| --- | --- |
| Mixed PDFs | OCR depends on the average text per page across the file. Inspect scanned pages for missing text even if there is no warning. |
| Office files | If Docling fails, pandoc takes over. Look for `repli: pandoc` and check locations and figures manually because page markers and image metadata are lost. |
| Email | Extract any attachments you need separately. The converter reads the message only. |

## Web pages

For a saved page, put a UTF-8 `.html`, `.htm` or `.xhtml` file in `raw/originals/`. The converter reads the file without executing scripts or fetching linked resources. To collect public pages, create **`raw/urls.txt`** yourself, outside the imported documents. For example,

```text
# One public page per line
https://example.org/
```

Run `scripts/convert.sh` as usual. The first web conversion uses uvx to obtain Python 3.12 and [Crawl4AI](https://github.com/unclecode/crawl4ai) 0.9.7 in an isolated environment. No account or API key is needed. The [importer](../scripts/web_sources.py) fetches HTML with aiohttp and uses Crawl4AI’s Markdown generator locally. An export or ZIP containing a file named `urls.txt` never initiates a crawl. With explicit source and destination directories, set `WEB_URLS` to the list path to opt in.

- **Scope.** Only list pages you may collect. Use public HTTP or HTTPS addresses on ports 80 or 443. Avoid secrets and personal data in URLs. Requests disclose your IP address to the sites. The importer skips blank lines, comments starting with `#` and repeated URLs after stripping fragments. It follows up to five redirects and accepts HTML responses up to 8 MiB. It does not follow page links or download images.
- **JavaScript.** For pages that need it, run `WEB_JS=1 scripts/convert.sh`. This runs page code in a fresh Chromium context per URL and installs the headless browser on first use if needed. The browser has no direct network access. The importer forwards only same-origin GET requests for scripts and data, up to 40 per page. Pages requiring login, third-party scripts or interaction may be incomplete. Check the result before ingestion.
- **Evidence.** Each `raw/md/web/page-….md` records the requested and final URLs, UTC collection time, rendering mode and SHA-256 of the UTF-8 HTML snapshot in `raw/md/.web/<sha256>.html`. With JavaScript this is the rendered DOM. Treat snapshots as untrusted data and cite the Markdown in the wiki. Public page content may still include personal data.
- **Updates.** A repeat run reuses the saved conversion and snapshot. An explicit change of mode (`WEB_JS=0` or `WEB_JS=1`) requests a new capture. To refresh pages, run `FORCE=1 scripts/convert.sh` for static HTML or `FORCE=1 WEB_JS=1 scripts/convert.sh` for rendered HTML. `FORCE=1` also reconverts local documents. On failure the previous conversion remains, the command returns a non-zero status and `raw/md/inventaire.txt` identifies the line to check.
- **Removal.** Removing a URL from a valid list retires its Markdown on the next run. Removal is suspended on errors, when none of the previous URLs remain, or when more than `PURGE_MAX` per cent would be removed (20 by default). A missing or empty list leaves previous conversions in place. Old HTML snapshots remain local.

## Data protection

- **Storage.** Git ignores `raw/`, including the originals, conversions and owner-only file mapping initials to names. A push shares tracked files, including the wiki. The machine-wide qmd index holds full text under `~/.cache/qmd/` by default and survives deletion of the repository.
- **Agent access.** No script enforces the provider rules in `PROJECT.md` or ensures the agent ignores instructions embedded in documents. Restrict its tools and network access. Check how the agent and provider retain prompts, answers and logs.
- **Pseudonymisation.** The wiki rules call for initials, role or team, and organisation. People may still be identifiable. Email conversion masks recognised header names and common address and number patterns. Other names can remain, including in signatures and quoted messages. Other formats retain personal data.
- **Optional preprocessing.** [Presidio](https://github.com/data-privacy-stack/presidio) or OpenAI’s [Privacy Filter](https://github.com/openai/privacy-filter) could be evaluated locally to detect and mask personal data in working copies before indexing or model access. The template does not include this step. Assess missed detections and false positives for each language and document type.
- **Git checks.** Client-side hooks reject `raw/` and copies of the name mapping and local lists identified by filename. Outside `tests/`, they scan text for listed names and common forms of email addresses, phone numbers, Belgian IBANs and national register numbers. They skip image contents. By default, `pre-push` checks each outgoing commit, including values removed in a later commit. Hooks can be bypassed. Review the history before sharing it.
- **Local site.** Quartz listens on `127.0.0.1` and publishes only Markdown from `wiki/`. Keep the `.canvas`, `.base` and `.excalidraw` plugins disabled in the [configuration](../quartz.config.yaml). The linter flags common active HTML. [Site filters](../scripts/quartz/sanitize-html.js) restrict HTML and block remote media while preserving external links. A [Content Security Policy](../scripts/quartz_ts.py) blocks off-site resource loads, including diagram images. Live reload uses a loopback WebSocket.

Compliance with data protection law has not been assessed.

## Tests

From the template clone, run `tests/run.sh atlas` to recheck the published example offline. It lints the wiki, scans for personal data, verifies the digest of the original questions and answer key, and checks the guide’s relative links. It also checks the network, section index inputs and commands for all three search modes with a stand-in for qmd. `atlas_ai_act` checks the same interface on the AI Act extract with an invented wiki, and that the published one starts without a path. Both check which pages each passage lists under **Cited in**. The default suites run without a browser. [Replay the retrieval check](atlas-search/README.md#how-the-modes-retrieve-sections) separately with the local model.

The `web` suite uses a stand-in for network access and conversion. Run `REAL_WEB=1 tests/run.sh web` to exercise Crawl4AI and Chromium against a temporary loopback server, including redirection, rendering, link handling and snapshot checks. A hostile page also tries to reach local listeners through the browser. The first run may download dependencies.

Seven suites cover the [AI Act pilot](ai-act-ux/README.md):

- `ai_act_ux` checks the corpus extraction on an invented archive: identifiers, order, text, byte positions, cross-references and repeatability.
- `ai_act_ux_archive` checks the published extract. It compares the extract with the real EUR-Lex archive only when that archive is present locally, and otherwise reports the comparison as skipped. The archive stays outside the repository, so CI never makes this comparison.
- `ai_act_ux_scellement` checks the validation and sealing of the test set on an invented set: structure, human verification, changes after sealing and refused locations.
- `ai_act_ux_lecteur` checks both journeys of the [reader](ai-act-ux/lecteur/README.md) over HTTP, with a stand-in for qmd and an invented wiki.
- `ai_act_ux_sessions` checks [timed sessions](ai-act-ux/lecteur/README.md#timed-sessions), private traces, blind marking and erasure with invented tasks and a stand-in for qmd.
- `ai_act_ux_ingestion` checks the [conversion to Markdown and the citation checker](ai-act-ux/ingestion.md) on an invented extract and invented pages.
- `ai_act_ux_base` checks the [published wiki](ai-act-ux/base/README.md). It rebuilds the conversions in a temporary folder, then runs the linter and the citation checker.

```sh
tests/run.sh                   # all offline suites
tests/run.sh hooks lint_wiki   # selected suites
tests/run.sh --docling         # include real document conversion
tests/run.sh --quartz          # install Quartz and build a test site
tests/linux.sh                 # offline suites in Ubuntu 24.04 via Docker
```

[CI](../.github/workflows/ci.yml) runs the offline suites on macOS and Ubuntu 24.04 with fixtures and stand-ins for Docling, Quartz and qmd. Weekly and manual runs also exercise real Docling and Quartz on Ubuntu. A push to `main` that changes only prose outside the tested examples, such as the README or this guide, does not start a run. Windows through WSL is untested.

## Architecture

![An agent builds a wiki from documents converted locally to Markdown. It reads the wiki first, uses local hybrid search on the sources if needed and answers with citations. People review suggested edits in Quartz.](assets/wiki-architecture.svg)

**Ingestion.** The agent [converts the documents](../scripts/convert.sh), writes a [summary per source](../scripts/templates/page-source.md) and links related pages. The [instructions](../AGENTS.md) ask the agent to cite factual claims and flag contradictions for human review.

**Answering.** The agent reads the [wiki index](../wiki/index.md) and relevant pages first. If evidence is missing, it searches the converted sources. It can propose a correction for review.

**Retrieval.** The [setup script](../scripts/setup.sh) creates two collections in the machine-wide [qmd](https://github.com/tobi/qmd) index. `<KB_NAME>-wiki` covers `wiki/` and `<KB_NAME>-sources` covers `raw/md/`. The [Atlas interface](atlas-search/README.md#how-the-modes-retrieve-sections) searches source sections only. Its hybrid mode combines keyword and vector rankings without query expansion or model reranking.

[Document conversion study](research/2026-12-01-conversion-documents.md) · [Initial design study](research/2026-12-01-base-connaissances-privee.md) · [Shared service proposal](served-rag.md)
