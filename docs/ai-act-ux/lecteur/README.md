# Reader (journeys A and B)

Search and read the [frozen extract](../README.md) of the AI Act, with no generated answers. Journey A has the legal text only. Journey B adds the pages of a [wiki](../ingestion.md), linked to the passages they cite. The reader displays passages exactly as they appear in [extrait.json](../extrait.json). Its interface is in British English, like the extract; command-line messages are in French.

With Python 3.9 or later and [qmd](https://github.com/tobi/qmd) (tried with version 2.9.0), from the repository root:

```sh
python3 -I docs/ai-act-ux/lecteur/serve.py                                               # journey A
python3 -I docs/ai-act-ux/lecteur/serve.py --port 8790 --base ~/orca/data/ai-act-base    # journey B
```

Open <http://127.0.0.1:8789> (`--port` changes the port, `--extrait` reads another file in the same format). On first use, qmd may download its embedding model. Ctrl+C stops the server and deletes the index.

## What the reader does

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

## Tests

`tests/run.sh ai_act_ux_lecteur` checks both journeys over HTTP with a stand-in for qmd and an invented wiki, without network or browser. Real search and the keyboard journey are checked separately, on the running server.
