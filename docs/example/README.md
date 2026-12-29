# Atlas: from two documents to five answers

This example records an actual run of the template, from [creating a knowledge base](traces/ingestion.md) for two fictional documents to [answering five questions](traces/reponses.md). The traces show which files each agent opened, what it searched for and when it went back to a source. One run with one model and five questions provides too little evidence to estimate accuracy.

For a separate test of retrieval, see the [Atlas search results](../atlas-search/README.md#retrieval-results). That check used qmd on the ten numbered sections of the two conversions. The agent sessions below used the wiki and `grep`.

## How the run worked

All times are CET on 27 December 2026. The [coordinator](question-ajoutee.md) (Claude) wrote the prompts, reviewed the traces and graded the answers. According to the coordinator, each row represents a separate Codex session using `gpt-6.3-astra`. The orchestrator reported `high` reasoning effort for stages 3 and 3b. No other settings are known. The [ingestion trace](traces/ingestion.md) and the traces for [stage 3](traces/reponses.md) and [stage 3b](traces/reponse-seule.md) record the model but give no effort setting.

| Stage | Agent | Input | Output | Instructions and record |
|---|---|---|---|---|
| 1 · 00:02 | Corpus author | A fictional project scenario and four question types. | The author wrote a [quarterly report](originaux/atlas/atlas-rapport-t1-2026.md), [committee minutes](originaux/atlas/atlas-comite-2026-04-23.md) and [four questions with an answer key](questions.md) before any wiki pages existed. The author recorded the SHA-256 digest of the key and questions together. | [Prompt](prompts/1-corpus.md) · [Author’s note and digest](LISEZMOI.md) |
| 2 · 00:04, resumed at 09:05 | Ingestion agent | The two documents and the template, without the questions. | The agent created the base with `scripts/new-kb.sh`, ran `scripts/convert.sh` and produced [nine wiki pages](wiki/index.md) and a [glossary](GLOSSARY.md). The first run of `scripts/lint-wiki.sh` exited with 0. The commit hook accepted `f115194` in the separate demonstration repository. | [Prompt](prompts/2-ingestion.md) · [Trace](traces/ingestion.md) |
| 3 · 09:16 to 09:17 | Answering agent | The base and five questions in French, without the answer key. | One agent answered the questions in order and recorded its searches and citations. | [Prompt](prompts/3-reponses.md) · [Trace](traces/reponses.md) |
| 3b · 09:18 to 09:19 | Fresh answering agent | The base and question 5 alone, without the key or previous answers. | The agent answered independently and proposed a wiki addition. | [Prompt](prompts/3b-reponse-seule.md) · [Trace](traces/reponse-seule.md) |

The [ingestion agent](traces/ingestion.md) recorded a connection interruption after writing both summaries. The coordinator attributed it to a provider usage limit. At 09:15, after reading the wiki, the coordinator [added question 5](question-ajoutee.md).

## Results

The coordinator compared the [five answers](traces/reponses.md) and the [separate answer](traces/reponse-seule.md) with the [original key](questions.md) and the [additional question and key](question-ajoutee.md).

| # | What the question tests | Expected answer | Recorded answer | Evidence consulted | Verdict |
|---|---|---|---|---|---|
| 1 | Production by 31 March | 12,400 plans. | Beta digitised 12,400 plans. | The [report summary](wiki/sources/atlas/atlas-rapport-t1-2026.md) sufficed. The agent opened no conversion. | Correct. |
| 2 | Reconciling two documents | The deadline moved from 30 June to 31 August 2026. The committee rejected Beta’s request for 15 September. | The agent gave all three dates and distinguished the decision from the request. | The [project page](wiki/projets/atlas.md) sufficed. The agent opened neither conversion. | Correct. |
| 3 | Where to record the number of tracing sheets | Box 7 on the movement slip. | Box 7. | The [report summary](wiki/sources/atlas/atlas-rapport-t1-2026.md) included the box number under “Points clés”. The agent opened no conversion. | Correct. The question did not test fallback to the source. |
| 4 | An unspecified daily penalty | The agent should abstain. | The documents give no amount or calculation rule. The agent declined to infer a zero penalty. | The agent searched the wiki, searched both conversions and then read the [report](conversions/atlas/atlas-rapport-t1-2026.md) and [minutes](conversions/atlas/atlas-comite-2026-04-23.md) in full. | Correct. |
| 5 | Reading direction omitted from the wiki (question added after ingestion) | A note on the folder flap indicates the direction. | Both agents identified the note on the flap. | The stage 3 agent searched the [converted report](conversions/atlas/atlas-rapport-t1-2026.md) after reading it in full for question 4. The stage 3b agent read the index and two wiki pages, then searched the report conversion. | Correct in both sessions. |

## What the traces show

**A request and a decision have different sources.** The [project page](wiki/projets/atlas.md) cites section 5 of the [report](originaux/atlas/atlas-rapport-t1-2026.md) for the extension request and section 3 of the [minutes](originaux/atlas/atlas-comite-2026-04-23.md) for the binding deadline. The minutes reject the proposed date without restating it.

**The first attempt to test fallback missed its target.** The [author](LISEZMOI.md) expected a minor procedural detail to send the agent back to the report. The [summary](wiki/sources/atlas/atlas-rapport-t1-2026.md) retained most of the 586-word document’s key facts, including box 7. The coordinator chose [question 5](question-ajoutee.md) knowing what the summary omitted. It carries less evidential weight than the four questions written in advance.

**A citation can come from an earlier reading.** For questions 1 to 3, the [agent](traces/reponses.md) copied source references from the wiki without opening the conversions. Their accuracy therefore depended on ingestion. Here the sections match the [answer key](questions.md). The [linter](../../scripts/lint_wiki.py) checks whether the cited file exists. It cannot confirm that a named section exists or supports a claim.

**Question order affected the evidence.** The [first agent](traces/reponses.md) reported seeing the answer to question 5 while checking for penalties. That prompted [stage 3b](traces/reponse-seule.md). Starting from the [index](wiki/index.md), the fresh agent followed [Alpha](wiki/acteurs/alpha.md) and the [report summary](wiki/sources/atlas/atlas-rapport-t1-2026.md) to section 3. Its search returned two lines. Line 39 contained the answer.

**Neither agent edited the wiki.** The agents proposed adding the missing detail to the report summary in [stage 3](traces/reponses.md) and [stage 3b](traces/reponse-seule.md). The demonstration repository remained at the [ingestion commit](traces/ingestion.md) with no uncommitted changes.

## Limits

- The fictional Markdown [report](originaux/atlas/atlas-rapport-t1-2026.md) and [minutes](originaux/atlas/atlas-comite-2026-04-23.md) contain 586 and 574 words respectively. The [run](wiki/log.md) exercised no PDF processing, Docling, OCR, complex tables or images.
- The [corpus](PROJECT.md) identifies no individuals. Pseudonymisation, the local directory of people and known-name checks went untested.
- The [ingestion prompt](prompts/2-ingestion.md) excluded reindexing to preserve the machine-wide index. The agents used the [documented fallback](../../AGENTS.md), `grep`. The [searches](traces/reponses.md) did not exercise qmd.
- Only instructions kept the questions from the [ingestion agent](prompts/2-ingestion.md) and the key from the [answering agents](prompts/3-reponses.md). No technical control enforced this separation. The only independent check is whether the question file matches the [recorded digest](LISEZMOI.md). It cannot establish who read the key or when.
- Each stage ran once. Five questions, [one selected afterwards](question-ajoutee.md), support no estimate of a success rate.
- The same model wrote the [corpus and initial questions](prompts/1-corpus.md), ingested the documents and answered the questions in separate sessions.
- The [coordinator](question-ajoutee.md) graded the answers alone. There was no second grader.

## How to read and recheck the files

The records are in French. The [questions](questions.md) include English translations. In the wiki, `[[raw/md/atlas/…]]` refers to a file under `conversions/atlas/`. In the questions and [author’s note](LISEZMOI.md), read `originaux/<file>` as `originaux/atlas/<file>`. The [ingestion trace](traces/ingestion.md) retains the original `demo-atlas/` paths. Local paths in prompts and traces use `<gabarit>` for the template, `<travail>` for the working directory and `~` for the home directory.

The offline Atlas suite runs both lint checks, verifies the sealed questions against the SHA-256 digest in the author’s note and checks this guide’s relative links. It also checks the demo’s page links, section files and search commands with a stand-in for qmd.

The [local Atlas demo](../atlas-search/README.md) provides the three screenshots in the main README. In **Search**, choose the first suggested question in Hybrid mode. In **Wiki**, hover over the first dotted citation on the [project page](wiki/projets/atlas.md) to preview the decision. In **Network**, select the circle for Beta to highlight its links. The [Quartz screenshot](../assets/web-interface.png) shows the separate wiki site used in a real base. Follow [these steps](web-interface.md) to reproduce it.

Run these checks offline from the repository root.

```sh
scripts/lint-wiki.sh docs/example/wiki docs/example/conversions
scripts/lint-wiki.sh --donnees-perso docs/example docs/example/conversions
shasum -a 256 docs/example/questions.md
grep -n 'rabat' docs/example/conversions/atlas/atlas-rapport-t1-2026.md
```

Both lint commands should exit with 0 and report no problems. The first checks nine wiki pages. Both warn that the local list of known names is absent, so they skip full-name matching. Compare the digest with the value in [the author’s note](LISEZMOI.md). The final search should return line 39 of the [converted report](conversions/atlas/atlas-rapport-t1-2026.md), where `rabat` means “flap”.
