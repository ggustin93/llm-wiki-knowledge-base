# Atlas search, wiki and network

Search two fictional French documents, read the wiki and explore the links between pages. Switching views keeps your current wiki page, search terms, mode and results in the same browser tab.

## Try it locally

From the repository root with Python 3.9+ and [qmd](https://github.com/tobi/qmd) installed, run

```sh
python3 -I docs/atlas-search/serve.py
```

Open [Atlas](http://127.0.0.1:8787). The first run may download the embedding model. Use `--port 8788` if needed and open the address printed by the server. Ctrl+C stops the server and removes its temporary index. Downloaded models remain cached.

- **[Search](http://127.0.0.1:8787/#search)** starts in Hybrid mode. Choose **Which delivery deadline was approved?** and compare the committee’s decision with the supplier’s request. Select a result to read it in context. Under the passage, **Cited in** lists the wiki pages that cite it. Switching modes reruns the same query.
- **[Wiki](http://127.0.0.1:8787/#wiki)** opens the [project page](../assets/atlas-wiki.png). Follow a link to a related page or select a dotted citation to read the source. The [separate Quartz site](../example/web-interface.md) keeps private sources off the site.
- **[Network](http://127.0.0.1:8787/#network)** highlights the connections of the page you were reading. Select a circle to explore its neighbours. Select the name or its arrow to open the wiki page directly.

The [server](serve.py) binds to loopback and builds a separate qmd index from the ten numbered sections of the [two conversions](../example/conversions/atlas/). Each section becomes one search document. Front matter, document headers, wiki pages and the question files are outside this index. The demo never indexes the repository’s private `raw/` folder.

## Show the AI Act pilot

The same interface can show the [AI Act extract](../ai-act-ux/README.md) and the [wiki written from it](../ai-act-ux/base/README.md):

```sh
python3 -I docs/atlas-search/serve.py --ai-act
```

It uses the same port as Atlas unless `--port` gives another. To show the wiki of another base, add its path: `--ai-act path/to/base`.

- **Search** covers the 179 legal passages of the extract, never the wiki. Each result carries its designation, such as *Article 6(3), second subparagraph, point (a)*, and opens in its article. Hybrid and Semantic return the ten nearest passages, even when none answers. A provision typed by its number may not come first: open **Legal text** and choose the article instead.
- **Wiki** starts at the index of the base. A dotted citation opens the exact passage. Restart the server after editing a page.
- **Network** places the pages on an ellipse, in the order of the index. The [layout](corpora.py) is computed the same way each time. The index and the log stay out, as in Atlas.

One line under the header states, in every view, the version, that the extract is partial and that no human has reviewed the wiki. **Scope and limits** opens the rest. These statements are fixed text in [corpora.py](corpora.py): change them if the pages are reviewed. The server reads the published extract and the base's `wiki/`, never its `raw/`, and refuses a wiki that contains a symbolic link.

This demo is separate from the [reader](../ai-act-ux/lecteur/README.md), which compares reading with and without the wiki. The rest of this page is about Atlas, except the next section, which applies to both.

## From a passage to the wiki

Open a search result. **Cited in** lists each wiki page that cites this exact passage, once. A link opens the page at its first citation of the passage, highlighted with its sentence. The browser's Back button returns to the same results and reopens the passage. If no page cites the passage, nothing is shown.

The server [works out the citations](corpora.py) at startup. In the AI Act wiki, a citation names a passage by its identifier. In Atlas it names a section by its title. A citation of a whole document appears only when that document is opened from the document list or from such a citation, under **Whole document cited in**. It is never shown under a passage.

## Find a wiki page

Open **Browse pages** in Wiki (list icon on a small screen, ⌘K or Ctrl+K on a keyboard). Type *qualite* and press Enter. The [reader](wiki.js) opens *Contrôle qualité des plans*. In the breadcrumb **Index › Concepts › Contrôle qualité**, choose **Concepts** to see related titles or **Index** to return to the [annotated catalogue](http://127.0.0.1:8787/#wiki/index).

Hover over a wiki link or focus it with Tab to [preview](previews.js) the opening passage. A dotted citation shows the start of the cited section, or the first section for a whole document. Escape dismisses the preview. On touchscreens a tap opens the destination directly.

![Atlas project page with a preview of the committee decision](../assets/atlas-preview.png)

The browser receives titles and links at startup. It fetches each wiki page the first time you preview or open it. The list groups titles by category and displays 30 at a time. Filtering ignores accents and case. Use the arrow keys to move through results.

In a browser check with 10,000 synthetic titles added to the nine Atlas entries, **Show more pages** expanded the list from 30 to 60. Filtering found the last synthetic title. Opening two real pages and returning to the first requested two page bodies. This checked navigation only. The server still reads all nine published pages at startup and the Atlas graph has a fixed layout.

## Page network

![Beta selected in the network, with links to Atlas, Alpha, two concepts and two source summaries](../assets/atlas-network.png)

Try [Alpha](http://127.0.0.1:8787/#network/acteurs/alpha) and [Beta](http://127.0.0.1:8787/#network/acteurs/beta). Only Beta connects directly to the quality control page. Hover over the name or focus it with Tab to preview the page. The opening arrow ↗ stays visible on touchscreens and on the selected node.

The [network view](network.js) reads the wiki links and draws one line per pair, even when both pages link to each other. Atlas has 17 such pairs. The index and log link to every content page, so they stay in Wiki. Raw document citations open in the reader and do not create extra nodes. The short [labels and layout](corpora.py) are specific to these seven pages.

## Matching words in context

Try **controle qualite** in Keyword mode. The list highlights **Contrôle qualité** despite the different accents and capitalisation. Open a result to see the same highlights in the source.

![Atlas highlights words from the query in the French section title and excerpts](../assets/atlas-keywords.png)

In all three modes, the [interface](app.js) previews the paragraph or table row with the most distinct matching words. It compares whole words, skips common words such as “de” when other terms are present, and breaks ties in document order. If no words match, it shows the first paragraph. Highlighting does not change the order returned by qmd. A semantic match across languages may have no words to highlight.

## Retrieval results

On 29 December 2026, we tested five questions in two languages and seven development examples. Running each query in three modes gave 51 searches with qmd 2.9.0 and EmbeddingGemma 300M (Q8_0). We opened each result and checked its excerpt against the section.

**What counted as a hit?** All sections cited by the answer key had to appear in the first three results. The deadline question needs two sections. Finding the approved date alone would miss the original deadline and the requested extension.

**R** denotes the [quarterly report](../example/conversions/atlas/atlas-rapport-t1-2026.md) and **C** the [committee minutes](../example/conversions/atlas/atlas-comite-2026-04-23.md). The number identifies the section. Results run from first to last.

### Original questions

The [original questions and answer key](../example/questions.md) were written before wiki ingestion. The first three have answers. The fourth tests missing information.

Hybrid and Semantic returned the same sections in the same order for every full query. Keyword returned no results for any of them.

| Question | Required sections | Hybrid or Semantic, French | Hybrid or Semantic, English |
| --- | --- | --- | --- |
| 1. Plans digitised by 31 March | R1 | **R1**, C3, R5 | **R1**, C3, C5 |
| 2. Original, requested and approved dates | C3 and R5 | **C3**, **R5**, C1 | **C3**, **R5**, C1 |
| 3. Box number on the movement slip | R3 | R1, C4, **R3** | **R3**, R1, C4 |
| 4. Daily penalty for late delivery | No supporting passage | C3, R5, C4 | C3, R5, C4 |

**Section coverage and excerpts.** Both modes retrieved all required sections for the same three answerable questions in each language. The excerpts showed all the facts for 3/3 in French and 2/3 in English. For question 3, the French query showed box 7 in the third excerpt. The English query ranked R3 first but displayed paragraph one. The answer is in paragraph two.

**Missing evidence.** The daily penalty question returned the same three sections as the shorter deadline suggestion below in Hybrid and Semantic. None states a penalty. The available evidence leaves the amount unknown.

### Additional question and examples

The coordinator chose [question 5](../example/question-ajoutee.md) after seeing what the wiki omitted. In both languages, Hybrid and Semantic returned **R3**, C2, C1 and Keyword returned nothing. The French preview showed the note on the folder flap. The English query required opening R3. Search goes directly to the sources, so this check cannot establish when an agent would leave the wiki.

We chose these examples during development and excluded them from the coverage counts. Try **29 mai 2026** to see how the methods differ. Hybrid and Keyword surfaced the matching row in the handover table. Semantic returned three sections about other dates or amounts.

| Query | Hybrid | Semantic | Keyword |
| --- | --- | --- | --- |
| Which delivery deadline was approved? | C3, R5, C4 | C3, R5, C4 | None |
| How much has been spent? | R4, R1, C3 | R4, R1, C3 | None |
| How many plans were digitised? | R1, C3, C5 | R1, C3, C5 | None |
| sens de lecture | R3, R2, R5 | R3, R2, R5 | R3 |
| contrôle qualité | R2, R1, C2 | R2, C4, R1 | R2, C2, R1 |
| budget | R4, C3, C1 | R4, C3, C1 | R4, C3 |
| 29 mai 2026 | C4, C5, R5 | C5, R5, R4 | C4 |

### How the modes retrieve sections

**Hybrid** sends a structured `lex:` line followed by a `vec:` line to `qmd query --no-rerank`. qmd combines the two rankings. It is the default so readers can try a date or a question without choosing a method first.

**Semantic** sends only the `vec:` line. Both structured queries skip query expansion and model reranking.

**Keyword** passes the words of the query to `qmd search` after removing punctuation. All three modes return up to three sections without generating an answer. Hybrid and Semantic return the nearest sections even when none answers, and the results say so.

<details>
<summary>Replay the ten full queries against the running demo</summary>

Run this from the repository root with the server on its default port. It prints the ordered section identifiers for all three modes. Open the sections in the interface to inspect the previews and supporting text.

```sh
python3 -I - <<'PY'
import http.client
import json
import re
from pathlib import Path

for name in ("questions.md", "question-ajoutee.md"):
    text = (Path("docs/example") / name).read_text(encoding="utf-8")
    for lang, query in re.findall(r"^\*\*(FR|EN)\*\* [\u2014:] (.+)$", text, re.M):
        print(lang, query)
        for mode in ("hybrid", "semantic", "keyword"):
            conn = http.client.HTTPConnection("127.0.0.1", 8787, timeout=90)
            conn.request("POST", "/search", json.dumps({"query": query, "mode": mode}),
                         {"Content-Type": "application/json", "Origin": "http://127.0.0.1:8787"})
            response = conn.getresponse()
            if response.status != 200:
                raise RuntimeError(response.status)
            matches = json.load(response)
            conn.close()
            labels = [("R" if "rapport" in m else "C") + Path(m).stem.split("-")[-1]
                      for m in matches]
            print(mode, ", ".join(labels) or "None")
PY
```

</details>

## What this check can establish

The results describe a small, known corpus. The same model produced the documents and the original questions. The questions were public before this retrieval check, which was performed with access to the key. Full questions and short French terms place different demands on keyword search. These observations cannot establish a general advantage for any mode.

The [original agent run](../example/README.md) used the wiki and `grep`. The [terminal example](terminal.md#semantic-search-across-languages) indexes nine wiki pages. The retrieval check above searches source sections. The [proposed paired evaluation](../served-rag.md#evaluate-the-current-workflow-first) would test whether starting from a wiki improves answers.
