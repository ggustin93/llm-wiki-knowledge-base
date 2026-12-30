# Reader (journeys A and B)

Search and read the [frozen extract](../README.md) of the AI Act, with no generated answers. Journey A has the legal text only. Journey B adds the pages of a [wiki](../ingestion.md), linked to the passages they cite. The reader displays passages exactly as they appear in [extrait.json](../extrait.json). Its interface is in British English, like the extract; command-line messages are in French.

With Python 3.9 or later and [qmd](https://github.com/tobi/qmd) (tried with version 2.9.0), from the repository root:

```sh
python3 -I docs/ai-act-ux/lecteur/serve.py                                               # journey A
python3 -I docs/ai-act-ux/lecteur/serve.py --port 8790 --base ~/orca/data/ai-act-base    # journey B
```

Open <http://127.0.0.1:8789> (`--port` changes the port, `--extrait` reads another file in the same format). On first use, qmd may download its embedding model. Ctrl+C stops the server and deletes the index.

## What the reader does

These navigation instructions apply outside timed sessions.

- **Read.** Each unit is displayed in full. An opened passage is highlighted among its neighbours. The version and the limits, taken from the extract, appear at the top of each page.
- **Follow a cross-reference.** Cross-references are listed below the text, which stays intact. Those that lead outside the extract are marked “(outside the extract)” and are not links. An internal reference without a target would be marked “(unresolved reference)”; this version has none.
- **Open a provision by its number.** “article 6(3)”, “Art. 6(3)(a)”, “article 6 paragraph 3”, “second subparagraph of Article 6(3)” or “Annex III point 5(b)” give a direct link above the results, whose order does not change. [Fixed rules](references.py) recognise the reference. A provision that is not in the extract, or belongs to another act (“Article 6 GDPR”, “Article 6(1) and (2) of the GDPR”), is marked “(outside the extract)”; a number that does not exist in a unit that is present is marked “(not found in the extract)”. Lists (“articles 6 and 26”) and a paragraph cited without its article are not recognised.
- **Keep a link.** `/art_6#art_6.par_3` always opens Article 6(3). The ¶ sign gives the address of each passage.
- **Go back.** The search and the rank of the opened result are carried in the address (`?q=…&r=3`). “Back to results” returns the same list and places the focus on that result, even after several cross-references. The browser's Back button keeps the list and the scroll position, but may place the focus on the results heading.

The [server](serve.py) builds the pages, without JavaScript: links, focus and back navigation are the browser's own.

## Journey B

`--base` names a knowledge base. Its `wiki/roles/` and `wiki/topics/` pages, the syntheses, are read once at startup: restart the server after an edit. Everything in journey A stays the same, including the search, its results and their order.

- **From a synthesis to the text.** Each citation opens the passage it names.
- **From the text to the syntheses.** Below a passage, each synthesis that cites it is listed once. The link leads to its first citation of that passage, highlighted and focused, at a stable address such as `/roles/deployer#c-art_26.par_5`. An opened passage that no synthesis cites says so. A citation of a whole article or annex is listed under its heading, never under a paragraph.
- **Go back.** The search and the rank follow through the syntheses too.
- **Origin.** Each synthesis says that a language model wrote it, that no human has reviewed it and that the legal text prevails. This notice is fixed text: change it if the pages are reviewed.

Other wiki pages: `extract-and-limits.md` opens like a synthesis, because every synthesis relies on it, but it is not listed under passages. A link to a page of `wiki/sources/` opens the article or annex itself, because the reader shows its full text. Any other link target, or a citation that does not resolve, is shown as text marked “(not in the reader)”.

Without `--base`, no wiki is read and the pages contain no trace of a synthesis.

Wiki pages are treated as data. The reader formats only the Markdown they use: headings, paragraphs, flat lists, `>` notes, bold and `[[links]]`. Anything else, including HTML, appears as plain text. The server refuses to start if a page or folder it would read is a symbolic link, or if a page has no `# ` title. It does not check that a citation's label matches its target: run [citations.py](../citations.py) for that.

## Search

At startup, qmd indexes one file per passage, containing only its text, in a temporary folder. `INDEX_PATH` and `QMD_CONFIG_DIR` point to it, and the machine's other `QMD_` variables are ignored. Neither the global index nor `raw/` is read, and the syntheses of journey B are not indexed.

Search is hybrid: one `lex:` line and one `vec:` line, with no model-based expansion or reranking. It returns the ten nearest passages, in qmd's order. A repeated query keeps its ranking until the server stops.

**No similarity threshold.** A vector search always returns neighbours, even for “apple pie recipe”, and the results page says so. A threshold would hide them, but no value separates useful passages from the rest. It was measured on 30 December 2026 with 41 English development queries and EmbeddingGemma 300M (Q8_0):

| Queries | Highest similarity, off-topic | First relevant passage, on-topic |
| --- | --- | --- |
| First set: 17 on-topic, 9 off-topic | 0.10 to 0.15 | 0.35 to 0.68 |
| Harder set: 8 short or vague on-topic, 7 everyday or administrative off-topic | 0.12 to 0.32 | 0.20 to 0.37 |

In the harder set, “train my dog” reaches 0.32, while the first relevant passage for “boss watching employees” is at 0.24. “No passage found” appears only when the query contains no words or qmd returns nothing.

## Timed sessions

For functional checks with invented tasks only. Before involving readers, the answer key needs human verification, `sceller.py verifier --exiger-humain` must pass and the protocol and consent arrangements must be in place. The reader does not enforce these steps.

From the repository root, create a local folder outside Git, knowledge bases, synced folders and indexes. Use a fresh folder for each batch. This example uses a fictitious task file in the [question format](../sceller.py). Include only the scenario and question, with the French labels shown here. Each identifier starts with `T-` followed by four letters or digits.

```sh
d=$(mktemp -d "$HOME/reader.XXXXXXXX")
l=docs/ai-act-ux/lecteur
cat > "$d/tasks.md" <<'EOF'
## T-DEMO
Scénario : A colleague is checking the numbering in the extract.
Question : Which paragraph follows Article 6(2)?
## T-TEST
Scénario : A copy of the extract has lost its page numbers.
Question : Can you tell which printed page contains Article 6(3)?
EOF

# A
python3 -I "$l/serve.py" --session "$d/traces" --taches "$d/tasks.md" --ids T-DEMO --delai 180
# B, after stopping A. Set BASE to the path of a prepared trial base.
python3 -I "$l/serve.py" --session "$d/traces" --taches "$d/tasks.md" --ids T-TEST --delai 180 --base "$BASE"
```

Open the address printed by the server in a private browser window. Use one window and one reader at a time. Each launch starts one session with an empty query cache. To run several tasks in order, use e.g. `--ids T-DEMO T-TEST`. The time limit in seconds is an example.

- Choose **Start task**. **Task** takes you to the form. Press Enter in the search box to search. You can keep writing as you check passages. Use **Back to results** to return to the list.
- The server receives your draft when you search, open a passage or synthesis, or return to results. It stays in memory for this task only. Reloading restores the last draft sent. Changes since then can be lost. A crash can lose the current draft.
- Give a conclusion, a confidence level and one passage per line. Copy the full label shown beside ¶ (e.g. `Article 6(3)`) or its identifier (`art_6.par_3`). Whole units and URLs are refused. The reader checks that passages exist, removes duplicates and sorts the identifiers. It does not judge the answer. If the reader rejects your answer, follow the error link to correct the field. The timer keeps running.
- For **Insufficient information**, explain what is missing and give your confidence. References are optional. **Abandon task** discards the draft. Close the private window and stop the server with Ctrl+C after the session.

### What the trace measures

A monotonic clock runs from acceptance of **Start task** to receipt and handling of a valid submission. Each accepted POST redirects to a GET page (HTTP 303). The clock includes the initial redirect. The server cannot measure browser rendering. The server checks deadlines even when the browser closes. At or beyond the limit it records the limit as elapsed time and discards late answers. Return to the start page to see the outcome. Ctrl+C ends an unfinished task as an abandonment. The trace never includes a draft.

Each completed task updates a private `session-….json` file. `issue` is `remise`, `abstention`, `abandon` or `depassement`. The trace includes elapsed seconds and declared confidence (low, medium or high). Zero means none observed. JSON `null` means unavailable.

- `preparation` covers the temporary index, elapsed seconds and qmd calls. Model batches and token counts are unknown. `mise_a_jour` is unavailable. The reader does not measure work done elsewhere, such as writing or revising pages.
- Each task has its own `consultation`. A submitted search counts even on a cache hit. A change from the previous search after collapsing whitespace counts as a reformulation. Repeating the same action from the same page reuses its result. Reloading, going Back and returning to results add no searches.
- `passages` counts explicit openings of a passage. Scrolling and reading neighbouring text are invisible. `retours_sources` counts openings of the text from a wiki page, or from search after a previous opening of the text. A direct cross-reference within the text adds no return.
- Each qmd query launched requests one vector encoding. `appels_modeles` counts these requests plus generation calls (zero). A failed launch adds no encoding. A launched query can fail. The number of completed inferences is unknown. `erreurs_qmd` tracks failures. Cache hits and punctuation alone require no encoding.

### Blind marking and deletion

After stopping **all** sessions, export the whole batch once. Share only `notation.json` with markers through a restricted channel. It contains submitted answers and abstentions in random order, each with a task identifier, conclusion and normalised references. Markers use the row number starting at one. Keep `correspondance.json` private. It links each row to the session, journey and task. Abandonments and time-outs stay in the traces. Free text can still reveal identity or journey, for instance if a reader mentions a synthesis. Check it before sharing.

The tool prepares both files before publishing either. If publishing the second fails, it removes the first so you can retry. A sudden process or power loss between the two renames can still leave a single file. Check that the command succeeded and both files exist before sharing.

```sh
python3 -I "$l/sessions.py" exporter "$d/traces"
# After marking, within 30 days of collection
python3 -I "$l/sessions.py" effacer "$d/traces"
```

Use a dedicated local directory (0700, files 0600). The tools refuse a Git repository. The trace uses a random session identifier. There is no identity field or query log. Queries are held in memory and passed to the local qmd process. The session uses POST forms with random tokens and temporary page addresses. Close the private window to clear browser data. Keep traces and exports for at most 30 days from collection. Deletion is manual. The command reports how many traces, exports and temporary files (`.session-*.tmp`) it removed, even if there were no traces. It leaves unrecognised files in place and exits with an error giving their count. Check these files privately. Older `tmp…` files may contain answers. Delete any copies separately.

## Tests

`tests/run.sh ai_act_ux_lecteur` checks both journeys over HTTP with a stand-in for qmd and an invented wiki, without network or browser. `tests/run.sh ai_act_ux_sessions` checks redirects, form order, draft retention, validation, the four outcomes, counts, access restrictions, export recovery and deletion with invented tasks. `SANS_HTTP=1 tests/run.sh ai_act_ux_sessions` skips the listening server and exercises the HTTP handler in memory. Real search and the keyboard journey are checked separately, on the running server.
