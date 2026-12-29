# Search Atlas in a terminal

These examples use [qmd](https://github.com/tobi/qmd) from the repository root. Each creates a temporary index, separate from your usual collections. The first embedding run may download a model.

## Semantic search across languages

On the wiki, vector search ranked the [delivery schedule](../example/wiki/concepts/remises.md) first. The last command prints line 16 to verify the date. The terminal command and the [demo’s Semantic mode](README.md#how-the-modes-retrieve-sections) use a single `vec:` query to skip query expansion and `--no-rerank` to disable model reranking.

![Terminal showing no keyword matches, a vector match for the delivery schedule and line 16 with its citation](../assets/atlas-semantic-search.png)

*qmd 2.9.0 with EmbeddingGemma 300M (Q8_0). The ranking score of `1.00` gives no estimate of answer accuracy.*

```sh
(
  set -e
  tmp=$(mktemp -d)
  export QMD_CONFIG_DIR="$tmp/config" INDEX_PATH="$tmp/atlas.sqlite"
  qmd collection add docs/example/wiki --name atlas-wiki
  qmd embed

  question="Which delivery deadline was approved?"
  qmd search "$question" -c atlas-wiki
  qmd query "vec: $question" -c atlas-wiki --no-rerank -n 1 --files
  qmd get qmd://atlas-wiki/concepts/remises.md:16 -l 1
)
```

## Keyword search in the sources

The wiki omits a detail about reading direction. In the [browser demo](README.md#matching-words-in-context), searching for *sens de lecture* ranks [section 3 of the report](../example/conversions/atlas/atlas-rapport-t1-2026.md) first in all three modes. The excerpt highlights the matching words and points to a note on the folder flap.

Search the wiki, then the converted documents. This example needs no embeddings.

```sh
(
  set -e
  tmp=$(mktemp -d)
  export QMD_CONFIG_DIR="$tmp/config" INDEX_PATH="$tmp/atlas.sqlite"
  qmd collection add docs/example/wiki --name atlas-wiki
  qmd collection add docs/example/conversions --name atlas-sources

  qmd search '"sens de lecture"' -c atlas-wiki
  qmd search '"sens de lecture"' -c atlas-sources --files
  qmd get qmd://atlas-sources/atlas/atlas-rapport-t1-2026.md | grep -F 'sens de lecture'
)
```

The wiki returns no matches. The source search finds one document. The last command prints the matching paragraph on line 39.

> Une annotation sur le rabat indique le sens de lecture lorsque les feuilles ont été rangées tête-bêche.
