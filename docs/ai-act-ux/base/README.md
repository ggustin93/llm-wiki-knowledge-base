# AI Act wiki

Nineteen linked pages about six units of the EU AI Act, by role, by topic and by article, with a [glossary](GLOSSARY.md). Start at the [index](wiki/index.md) or read them in the [demo](../../atlas-search/README.md#show-the-ai-act-pilot), where each citation opens the passage it names:

```sh
python3 -I docs/atlas-search/serve.py --ai-act
```

- **Written by a language model.** Claude Opus 5.6 wrote the pages on 30 December 2026. Three agents of the same model family checked them against the legal text, then a model of another family, GPT Astra 6.3, on 31 December. **No human has reviewed them.** [The record](../ingestion.md) gives the steps, the errors found and the known limits.
- **Not legal advice.** The pages condense the text and can misstate it. They cover Articles 3, 6, 16, 26 and 27 and Annex III of the consolidated version of 27 July 2026, and nothing else.
- **Source text.** [The extract](../README.md) gives its origin, its version and its limits. Only the text published in the Official Journal is authentic. [Its reuse terms](../README.md#reuse) differ from the licence of this repository.

The conversions that the citations name, `raw/md/…`, are not here: Git ignores `raw/`. [convertir.py](../convertir.py) rebuilds them from the extract. `tests/run.sh ai_act_ux_base` does so in a temporary folder, then runs the linter and the citation checker on these pages.
