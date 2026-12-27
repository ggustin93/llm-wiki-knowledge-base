# A shared question-answering service

This is a design proposal: none of it is built. The [current template](../README.md) supports a single local operator. A shared service may be justified when several people need to query the same documents, when access rights differ, when sources change faster than reviewers can update the wiki, or when the corpus exceeds what an agent can summarise and a person can review.

## Evaluate the current workflow first

Write about 50 questions per source language, including some that the documents cannot answer and some asked in a language other than that of the source. Fix the number of unanswerable questions in advance. Questions are written from the original documents, across document types, by people who have not read the wiki: otherwise they favour its vocabulary and its choices. Record the expected source and location for each answerable question.

- **Retrieval.** Count a result as relevant only if it contains the expected passage. Count wiki pages that merely cite its location separately and record whether the agent read the source passage before answering. Report recall@k, with k fixed in advance, and mean reciprocal rank (MRR, zero when nothing relevant is retrieved), for the wiki, the converted documents and both together. Evaluate separately the path the agent actually follows, which starts from the wiki index.
- **Answers.** Score answer correctness and citation support separately from retrieval, so that retrieval errors and generation errors can be told apart. Report both the answers given to unanswerable questions and the refusals of answerable ones. Two reviewers, blind to the configuration, rate a shared subset; report their agreement, for example with Cohen’s kappa.
- **Comparison.** Run every configuration on the same questions and report paired differences with intervals (McNemar’s test or a paired bootstrap). Name the primary metric beforehand, keep a held-out set if configurations are tuned, and record the model, the tool versions and the index date.

Treat this as a pilot. At n = 50, an observed proportion of 0.8 has a 95% Wilson interval of roughly 0.67 to 0.89, so small differences between configurations cannot be distinguished. Report counts and intervals, and use the results to decide which changes are worth testing.

## Options to test

| Need | Possible change |
|---|---|
| Readers need access without running an agent | Add an authenticated API or chat interface over the two qmd collections. The endpoints of qmd’s HTTP server are unauthenticated: place the service in front of it and restrict each query to the intended collections. |
| Citations need more precise locations | Split documents by section, from Docling’s JSON output where available, and retain source paths and languages. Page markers exist only in PDF and PPTX conversions; other formats need section or sheet references. |
| Answers miss context across documents | Retrieve reviewed wiki pages first, then look for supporting passages in the sources. |
| Documents or permissions change frequently | Synchronise updates and deletions. Enforce document permissions during retrieval and deny access by default. |
| Questions depend on relationships across many documents | Compare a graph index such as [LightRAG](https://github.com/HKUDS/LightRAG) with the existing search on those questions. |

## Before sharing access

A served index holds the converted documents. Names are masked only in emails, and only partially; other formats are indexed as converted. Generated answers pass neither the wiki review nor the Git hooks.

Decide which material each reader may see, including summaries that combine several sources. Before sharing, either mask personal data in every format before indexing, or serve only pages that a person has checked. Review by sampling does not meet the second condition.

Document the purpose, legal basis, hosting choices and retention limits for query logs. Test that access restrictions and deletions apply to passages, vectors and derived pages.
