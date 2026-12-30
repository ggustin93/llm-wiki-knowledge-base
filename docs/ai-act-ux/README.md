# AI Act: frozen extract for the pilot

Six units of the [English EUR-Lex consolidation of 27 July 2026](https://eur-lex.europa.eu/eli/reg/2024/1689/2026-07-27/eng) of Regulation (EU) 2024/1689: Articles 3, 6, 16, 26 and 27, and Annex III. The extract, the test set and the reader's interface are in English. Command names, field names, command-line messages and the labels of the test-set files are in French, as in the rest of the repository's tools.

- [extrait.md](extrait.md) is for reading: one list item per passage, nested as in the text.
- [extrait.json](extrait.json) feeds the [reader](lecteur/README.md): identifiers, parents, texts, cross-references and positions in the archive.
- The [Atlas interface](../atlas-search/README.md#show-the-ai-act-pilot) shows the extract and the wiki in three views: search, wiki and network. Run `python3 -I docs/atlas-search/serve.py --ai-act` from the repository root. It is a demonstration, not part of the comparison between journeys A and B.
- [manifeste.json](manifeste.json) identifies the archive: URL, CELEX 02024R1689-20260727, collection date, language, file name and SHA-256.

## Scope and limits

**Absence from the extract says nothing about the rest of the law.** The recitals, the other articles and annexes, the amending acts and the other acts cited are not included. Nor are the notes at the top of the page. The extract does not say when an obligation starts to apply. It is a consolidated version, for documentation only: only the text published in the Official Journal is authentic.

Both journeys of the [reader](lecteur/README.md) display the version (consolidation of 27 July 2026) and these limits: A has the legal text only, B adds the wiki below.

The text is that of the archive, errors included (“carried out by provider”, Article 27(2)). The only changes are that HTML layout whitespace is reduced to a single space and spacing around numbers is removed. Non-breaking spaces remain.

The reader also supports [timed sessions with invented tasks](lecteur/README.md#timed-sessions). It records task outcomes and effort locally and exports answers for blind marking. This is a functional check. No reader study or comparison of performance has taken place. Human verification of the answer key is still required before any session with readers.

A first wiki was written from this extract. Its pages are in [base/](base/README.md), and [ingestion.md](ingestion.md) records how they were written, with their limits. No human has reviewed them.

## Reuse

The legal text is © European Union. The [EUR-Lex legal notice](https://eur-lex.europa.eu/content/legal-notice/legal-notice.html) places consolidated texts under the [Creative Commons Attribution 4.0 licence](https://creativecommons.org/licenses/by/4.0/), which requires credit and an indication of changes. Here, six units were selected and split into passages, with the spacing changes described above. The Apache licence of this repository does not cover that text.

## Identifiers

| Identifier | Passage |
| --- | --- |
| `art_3.pt_14a` | Article 3, point (14a) |
| `art_6.par_3` | Article 6(3), first subparagraph |
| `art_6.par_3.al_2.pt_a` | Article 6(3), second subparagraph, point (a) |
| `art_16.al_1` | Article 16, introductory wording |
| `anx_III.pt_5.pt_b` | Annex III, point 5(b) |

They follow the numbering of the English text and do not depend on reading order. Inserted provisions are numbered differently in other languages: point (14a) is point 14 bis) in French. Another consolidated version requires the correspondence to be checked again. In `extrait.json`, `modification: "M1"` marks the passages that EUR-Lex flags with ▼M1.

## Cross-references

Each recognised cross-reference has a status:

- `interne`: the target is in the extract;
- `hors_extrait`: another article, annex, chapter or section, or another act. `extrait.md` marks these with ⟦ ⟧. A target in another act has no identifier (`cible: null`, `acte`);
- `non_resolu`: the target should be in the extract and is not, or the form is not recognised or only partly read. The check fails. This version has none.

Not listed: references of a text to itself (“this Article”), general mentions (“Union law”, “Union harmonisation legislation”) and the Commission decision of 24 January 2024, cited without a number in Article 3, point (47). “Section 2” in Article 16 means Section 2 of Chapter III, under the identifier `sct_2`.

## Finding a passage in the source

The `lien` field of each unit opens the article or annex on EUR-Lex. The `octets` fields give the start and the (exclusive) end of the HTML element in the archive. For example, to read a passage at its source:

```sh
python3 -I - art_6.par_3.al_2.pt_a <<'PY'
import json, sys
from pathlib import Path
extrait = json.loads(Path("docs/ai-act-ux/extrait.json").read_text(encoding="utf-8"))
archive = Path("~/orca/data/ai-act-ux/02024R1689-20260727.en.html").expanduser().read_bytes()
for unite in extrait["unites"]:
    for p in unite["passages"]:
        if p["id"] == sys.argv[1]:
            print(archive[slice(*p["octets"])].decode())
PY
```

## Reproducing the extract offline

The full HTML archive stays outside the repository, by default in `~/orca/data/ai-act-ux/`, or in the folder given by `AI_ACT_UX_DIR`. From the repository root, with Python 3.9 or later:

```sh
python3 -I docs/ai-act-ux/extraire.py              # rewrites extrait.json and extrait.md
python3 -I docs/ai-act-ux/extraire.py --verifier   # checks without writing
```

The [extractor](extraire.py) refuses an archive whose SHA-256 differs from the manifest. It also refuses a missing unit and any difference between the text of a unit in the archive and the sequence of its passages. `--verifier` reports a missing unit, a duplicate identifier and an unresolved cross-reference. When the archive is present, it also names each passage that is missing or differs from a new extraction.

The archive comes from Cellar, the document service of the Publications Office of the European Union, because EUR-Lex answers automated requests with an anti-bot check. On another machine, copy the archive or download it again:

```sh
curl --fail --location --create-dirs \
  --header 'Accept: application/xhtml+xml' --header 'Accept-Language: eng' \
  --output ~/orca/data/ai-act-ux/02024R1689-20260727.en.html \
  http://publications.europa.eu/resource/celex/02024R1689-20260727
```

Two downloads on 30 December 2026 gave the same hash as the manifest. If a later one differs, the extractor refuses it: copy the archive instead.

## Sealing the test set

The twelve tasks and their answer key stay outside the repository, the knowledge bases and the indexes: by default in `jeu-de-test/` under the data folder above (`AI_ACT_UX_DIR`), or in the folder given as an argument or by `AI_ACT_UX_JEU`. Their format is described alongside that folder, in `FORMAT.md`. [sceller.py](sceller.py) never displays their content, only task identifiers, counts and hashes. From the repository root:

```sh
python3 -I docs/ai-act-ux/sceller.py controler   # checks the structure, writes nothing
python3 -I docs/ai-act-ux/sceller.py sceller     # seals, once only, after verification
python3 -I docs/ai-act-ux/sceller.py verifier    # fails if a sealed file has changed
```

`controler` requires `taches.md`, `corrige.md` and `exemples-dev.md`: twelve tasks with the same identifiers in the same order, three per category and not grouped, the three `insuffisante` tasks undecidable and the other nine decidable, accepted passages present in `extrait.json`, and five examples whose identifiers and questions differ from those of the tasks.

Before sealing, `verification.md` in the test set folder records the review of the passages and the three undecidable cases. It needs a date line, a status line (`Statut : humain` if a person verified the twelve tasks, `Statut : LLM` if only models did), the hashes of `taches.md` and `corrige.md` as reviewed (`controler` prints both lines, to be copied) and one line per verified task, each alone on its line; the rest of the file is free (reviewers, ambiguities resolved). With invented hashes and identifiers:

```
Date : 2027-01-15
Statut : LLM
SHA-256 taches.md : 0000000000000000000000000000000000000000000000000000000000000000
SHA-256 corrige.md : 1111111111111111111111111111111111111111111111111111111111111111

- T-AAAA
- T-BBBB
…
```

`sceller` refuses a set that is non-compliant, unverified or edited since verification (it names the file), then writes `scellement.json`, to be committed: date and time (UTC), SHA-256 of `taches.md`, `corrige.md`, `manifeste.json`, `extrait.json` and `verification.md`, the status and the task identifiers. It never overwrites a seal. `verifier` names each modified or missing file, then checks that the status in the seal is the one in `verification.md` and that the development examples, which are not sealed, still differ from the twelve tasks. After an edit, repeat the verification and copy the new hash.

**The current seal has the status `LLM`: no person has verified the answer key.** `verifier --exiger-humain` fails until one has, and must pass before any session with readers. The tool records a declaration; it cannot prove it.

All three commands refuse a test set folder located in a Git repository, under the `wiki/` or `raw/` of a knowledge base, or overlapping a declared qmd collection (global configurations and `.qmd/` in parent folders).
