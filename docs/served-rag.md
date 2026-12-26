# A shared question-answering service

This is a design proposal. The [current template](../README.md) supports a local operator. A shared service may be useful when several people need to query the same documents, access rights differ or sources change faster than reviewers can update the wiki.

## Evaluate the current workflow first

Start with about 50 human-written questions per source language, including some the documents cannot answer. Record the expected source and location for each answerable question. Compare retrieval from the wiki, the converted documents and both together.

Measure recall at a fixed number of results and the rank of the first relevant result. Have reviewers check the answers, citations and cases where the agent should have declined to answer. Use these results to decide which changes are worth testing.

## Options to test

| Need | Possible change |
|---|---|
| Readers need access without running an agent | Add an authenticated API or chat interface over the two qmd collections. |
| Citations need more precise locations | Split documents by section and retain source paths, languages and page markers from the conversions and Docling JSON where available. |
| Answers miss context across documents | Retrieve reviewed wiki pages first, then look for supporting passages in the sources. |
| Documents or permissions change frequently | Synchronise updates and deletions. Enforce document permissions during retrieval and deny access by default. |
| Questions depend on relationships across many documents | Compare a graph index such as [LightRAG](https://github.com/HKUDS/LightRAG) with the existing search on those questions. |

## Before sharing access

Converted documents can contain personal data. Generated answers bypass the wiki review process and Git hooks. Decide which material each reader may see, including summaries that combine several sources. Consider serving only reviewed pages or masking sensitive content before indexing.

Document the purpose, legal basis, hosting choices and retention limits for query logs. Test that access restrictions and deletions apply to passages, vectors and derived pages.
