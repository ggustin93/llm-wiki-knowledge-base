# Preparing the wiki: record

How the wiki over the [frozen extract](README.md) was prepared on 30 December 2026, for ticket 04 of the pilot. It is a record of work done, not a result: nothing here shows that the wiki helps a reader more than direct search. **No human has reviewed the pages.** A language model wrote them, and three other agents, running a model of the same family, checked them.

The wiki and its glossary are published in [base/](base/README.md). They were written in a separate base, outside this repository, with its own local Git repository. The commands below create such a base, here in `~/orca/data/ai-act-base`.

## Versions

| Item | Version |
| --- | --- |
| Text | EUR-Lex consolidation of 27 July 2026, CELEX 02024R1689-20260727, English |
| `extrait.json` | SHA-256 `dfd4cae07be33779a869c489bfbfea91f49245d5d964867be07aea815ad5e7bd`, the one recorded in the seal |
| Writer | Claude Opus 5.6 (`claude-opus-5-6`), one agent, no sub-agent |
| Reviewers | two new Opus agents, then a third for the corrections, launched by the coordinator |
| Search index | qmd 2.9.0, embedding model embeddinggemma-300M-Q8_0 |
| Python | 3.14.7. The conversion check also passes with 3.9.6 |

The writer had no access to the test set. The coordinating agent checked the seal just before the ingestion, and the writer did not repeat the check because the folder was locked.

## Steps

Clock times of the session, read from the machine. They include the agent's thinking time, and the steps were not isolated from one another.

| Step | Start | End |
| --- | --- | --- |
| Read the procedure, the extract and the neighbouring tools | 14:51 | 14:53 |
| Create the base with `scripts/new-kb.sh` | 14:53 | 14:53 |
| Write the tests, the conversion and the citation checker, then convert | 14:53 | 14:55 |
| Fill in the context of the base | 14:55 | 14:57 |
| Write the pages and the glossary | 14:57 | 15:00 |
| Reread against the text and correct | 15:00 | 15:01 |
| Index and embed | 15:01 | 15:01 |
| Write this record, cite four area headings, reindex, simplify the code and run the test suites | 15:01 | 15:09 |
| Independent review by two agents, in parallel | between 15:10 and 15:13 | |
| Process the findings, reread every page, correct, reindex | 15:13 | 15:17 |

The pages were drafted with a shorthand for citations, such as `{26(5)}`, which a throwaway script expanded into full links. The checker below does not use that script. The same throwaway script checked that text between “ ” in the drafts appears in a passage cited in the same paragraph. That check is not kept in the repository.

The reread compared each passage containing a restriction (“unless”, “except”, “without prejudice”, “solely”…) with the sentences that cite it. It led to 17 edits, several of them restoring a condition or a qualifier that had been shortened away. The writer did this reread. The review below shows that it was not enough.

## Review

Two agents that had not written the pages checked all of them against the extract: one took the role and topic pages, the other the source pages, the index, the scope page, the log and the glossary. They run a model of the same family as the writer, so all three may share a reading error. No human took part.

| Severity | Findings | Corrected | Rejected |
| --- | ---: | ---: | ---: |
| Critical: misstates the law | 3 | 3 | 0 |
| Important: misleading or incomplete | 21 | 21 | 0 |
| Minor: wording | 18 | 18 | 0 |
| **Total** | **42** | **42** | **0** |

The writer reopened the passage for each finding and agreed with all of them. That no finding was rejected may also reflect the shared model family. Some proposed wordings were not used as they stood. One settled the scope of “This obligation” in Article 26(5), which the text leaves open. Another dropped “Union law” from the exception on logs in Article 26(6).

Almost all the findings had the same cause: a short summary had lost a trigger, a qualifier, an addressee or part of a deadline. The three critical ones were loose summary sentences, contradicted by the correct rule elsewhere in the wiki. The writer then reread every page for the same fault and made about 45 further edits. A third agent then compared the 195 changed passages with the extract: no critical error, two important findings and seven minor ones, both important ones the loss of the word “high-risk”. All nine were corrected, with one more case of the same fault. These last edits have not been checked again.

On 31 December 2026, a model of another family, GPT Astra 6.3, read the eighteen pages and the glossary against the extract, without the earlier findings. It reported 14: 3 it rated critical, 10 important and 1 minor. The writer checked each against its passage, corrected 13 and rejected 1, a proposal to state what the extract leaves unsaid about assessments based solely on profiling. Of the three rated critical, one presented a duty as an option and two had lost “high-risk”. A second family thus found, after three checks by the first, points that the first had read past. These corrections have not been checked again.

Only these totals are published. The list of findings is not in this repository, so the counts cannot be recomputed from it.

**What the automatic checks had not seen.** Before the review, the lint and the citation checker passed, every passage was cited and no factual paragraph was reported without a citation. None of the 42 findings came from them. A citation can point to the right passage under a sentence that misreports it. One critical sentence had no citation at all: the checker skips a sentence that ends with a colon, because it takes it for the introduction to a list.

## What was produced

| Pages | Number | Citations |
| --- | ---: | ---: |
| Sources, one per unit | 6 | 307 |
| Roles: provider, deployer, other operators, authorities | 4 | 109 |
| Topics: classification, exceptions, Annex III areas, fundamental rights impact assessment, monitoring and incidents, biometric systems | 6 | 206 |
| Scope and limits | 1 | 67 |
| Index and log | 2 | 0 |
| **Total** | **19** | **689** |

These counts describe the corrected version. The wiki has about 14,200 words without the citation links, frontmatter included. `GLOSSARY.md` quotes 32 definitions and adds three short entries. Each of the 179 passages is cited by at least one page, 144 of them by a page other than a source page. The other 35 are all in Article 3: its opening words and definitions that no role or topic page uses. This is coverage, not quality: being cited does not mean being well summarised.

## Commands

From the repository root:

```sh
mkdir -p ~/orca/data
scripts/new-kb.sh ~/orca/data/ai-act-base ai-act
python3 -I docs/ai-act-ux/convertir.py ~/orca/data/ai-act-base              # writes raw/md/, then checks it
python3 -I docs/ai-act-ux/convertir.py ~/orca/data/ai-act-base --verifier   # checks only
python3 -I docs/ai-act-ux/citations.py ~/orca/data/ai-act-base
~/orca/data/ai-act-base/scripts/lint-wiki.sh
```

- [convertir.py](convertir.py) writes one Markdown file per unit. The check reads the files back and compares each passage with `extrait.json`: identifier, parent, text and out-of-extract references. It also reports any other change to the files.
- [citations.py](citations.py) fails when a citation targets an unknown passage or the wrong file, or when its label names another provision. It lists, without failing, the passages no page cites and the paragraphs without a citation. Like the lint, it refuses symbolic links and masks page paths that contain personal data. It cannot tell whether a sentence is faithful to the passage it cites.
- `lint-wiki.sh` fails on the new base until its pages are written. It also reads the expected section titles in `scripts/templates/page-source.md`, in French: translate them there for a wiki in English, as [the test](../../tests/ai_act_ux_base_test.sh) does.

`tests/run.sh ai_act_ux_base` applies the conversion, the linter and the citation checker to the published pages, in a temporary folder. It also fails when a passage is no longer cited or a paragraph has no citation.

The search index is separate from the machine's global index. From the base:

```sh
export INDEX_PATH="$PWD/.qmd/index.sqlite" QMD_CONFIG_DIR="$PWD/.qmd"
qmd collection add "$PWD/wiki" --name ai-act-wiki
qmd collection add "$PWD/raw/md" --name ai-act-sources
qmd embed
```

`scripts/setup.sh` was not run: it would have registered the base in the global index and prepared a Quartz site.

## Resources

| Measure | Value |
| --- | --- |
| Embeddings | 91 chunks from 25 documents in about 14 seconds, then 5 and 68 chunks again after corrections, plus one trial query. The index now holds 99 chunks |
| Writer, first pass | 284,338 tokens, about 19 minutes |
| Reviewers | 123,760 and 137,421 tokens, about 2.5 minutes each, in parallel |
| Writer, corrections after the review | about 4 minutes by the clock, tokens unknown |
| Third reviewer | 171,748 tokens, about 2 minutes |
| Writer, last corrections | 82,669 tokens, about 1.5 minutes |
| Reviewer of another family | 92,308 tokens |
| Number of model calls, tokens per step | unknown |
| Human review time | none so far |
| Energy | not measured |

The launching tool reported the token figures. Whether they include cached tokens is unknown.

**Common to both journeys:** the extract, its cross-references, the sealed test set, the reader and its index of passages. **Specific to the wiki:** the base, the conversion, the pages, the glossary, the citation check, the index above and the review. Journey B uses the reader's search, so this index serves only the upkeep of the base.

## Points for the reviewer

The text leaves these points open. The pages say so and settle none of them. The full list, with citations, is in `wiki/extract-and-limits.md`:

- Article 6(3): whether one of the four conditions is enough, or whether the absence of a significant risk must also be shown.
- Article 6(3), second subparagraph, point (c): what “without proper human review” qualifies.
- Article 6(5): the date of 2 February 2026 is past, and the extract does not say whether the guidelines exist.
- Article 3, point (14), and Article 6(1b): two slightly different wordings on danger to health and safety.
- Article 26(1): the function of “pursuant to paragraphs 3 and 6”.
- Article 26(5): the scope of “This obligation” in the last sentence, and of the rule for financial institutions.
- Article 26(10): when the 48 hours start.
- Article 27(1): ‘bodies governed by public law’ and ‘private entities providing public services’ are not defined in the extract.
- Annex III, point 5(d): the grammar of the part on patient triage.
- Article 3, point (3): whether placing on the market is required of a person who develops a system.

## Known limits

- The same family of models may have written the wiki, its first three reviews and the answer key, and could share a reading error. The review by another family found 14 further points, and nothing shows that it found them all.
- The writer probably knew the Act from training. The pages were written from the extract, but an unsupported addition can only be found by rereading.
- Most pages condense the text, sometimes strongly in the source pages. The passage remains the reference.
- The linter's page types stay in French (`acteur`, `concept`), as the tooling requires.
- Another consolidated version would require a new extract, a new conversion and a full reread.
