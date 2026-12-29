# A shared question-answering service

The shared service is a design proposal. The [current template](../README.md) supports a single local operator. The [Atlas interface](atlas-search/README.md) runs locally on two fictional documents and returns excerpts. It has no shared accounts, document permissions or answer generation.

A shared service may be justified when several people need to query the same documents, when access rights differ, when sources change faster than reviewers can update the wiki, or when the corpus exceeds what an agent can summarise and a person can review.

## Evaluate the current workflow first

The [Atlas retrieval check](atlas-search/README.md#retrieval-results) illustrates why the evaluation should distinguish three outcomes. Did the right section appear in the results? Could the reader see the supporting passage in the preview? Did the agent give a supported answer or abstain? Atlas retrieved the section containing box 7 in both languages, but only the French query exposed the answer in the preview. It also returned sections for a penalty the documents never specified. The comparison below remains to be run.

Ask people who have not read the wiki to write about 50 questions per source language from the original documents. Cover several document types and include cross-language queries. Fix the number of unanswerable questions in advance. Record the expected source and passage for each answerable question.

- **Retrieval.** Count a result as relevant only if it contains the expected passage. Count wiki pages that merely cite its location separately and record whether the agent read the source passage before answering. Report recall@k, with k fixed in advance, and mean reciprocal rank (MRR, zero when nothing relevant is retrieved), for the wiki, the converted documents and both together. Evaluate separately the path the agent actually follows, which starts from the wiki index.
- **Answers.** Score correctness and citation support separately from retrieval. Count unsupported answers and unnecessary refusals separately. Ask two reviewers, blind to the configuration, to rate a shared subset. Report their agreement, for example with Cohen’s kappa.
- **Comparison.** Run each configuration on the same questions. Estimate confidence intervals for differences with a [paired bootstrap](https://docs.scipy.org/doc/scipy/reference/generated/scipy.stats.bootstrap.html). Resample question IDs, keeping each question’s translations and results across configurations together. Specify the primary metric in advance, keep a held-out set for final evaluation and record the model, tool versions and index date.

Treat this as a pilot. For a single configuration, 40 correct answers out of 50 independent questions give a 95% Wilson interval of roughly 67% to 89%. The precision of a paired comparison also depends on how often the methods disagree. Report the counts of questions on which only one method succeeded, in each direction.

## Options to test

| Need | Possible change |
|---|---|
| Readers need access without running an agent | Add an authenticated API or chat interface over the two qmd collections. The endpoints of qmd’s HTTP server are unauthenticated: place the service in front of it and restrict each query to the intended collections. |
| Citations need more precise locations | Split documents by section using Docling’s JSON output where available. Keep source paths and languages. Use page markers for PDF and PPTX conversions and section or sheet references for other formats. |
| Answers miss context across documents | Retrieve reviewed wiki pages first, then look for supporting passages in the sources. |
| Documents or permissions change frequently | Synchronise updates and deletions. Enforce document permissions during retrieval and deny access by default. |
| Questions depend on relationships across many documents | Compare a graph index such as [LightRAG](https://github.com/HKUDS/LightRAG) with the existing search on those questions. |

## Before sharing access

A served index holds the converted documents. Conversion masks some names in emails and preserves names in other formats. Generated answers pass neither the wiki review nor the Git hooks.

Decide which material each reader may see, including summaries that combine several sources. Before sharing, either mask personal data in every format before indexing, or serve only pages that a person has checked. Review by sampling does not meet the second condition.

Document the purpose, legal basis, hosting choices and retention limits for query logs. Test that access restrictions and deletions apply to passages, vectors and derived pages.
