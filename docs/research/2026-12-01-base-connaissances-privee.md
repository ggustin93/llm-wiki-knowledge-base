# Base de connaissances privée sur des documents SharePoint (FR/NL) : LLM Wiki, RAG local ou les deux

> Recherche du 2026-12-01. Les métadonnées GitHub (étoiles, dernier push, dernière release, licence) viennent de `gh repo view <repo> --json stargazerCount,pushedAt,licenseInfo` et `gh release list -R <repo> -L 1`, lancés le 2026-12-01. Ce qui n'a pas pu être vérifié est marqué **(non vérifié)**.

---

## 0. Contexte et contraintes

- Le corpus est un SharePoint de documents de projet non sensibles (docx, pdf, pptx, xlsx) en français et en néerlandais. L'accès principal se fera par Claude Code et Obsidian.
- **CLI for Microsoft 365 :** depuis la v9, `m365 login` exige une app registration Entra **propre au tenant** (appId + tenant). Il n'y a plus d'app par défaut, et `m365 setup` sert à la créer ([login](https://pnp.github.io/cli-microsoft365/cmd/login/), [Connecting to M365](https://pnp.github.io/cli-microsoft365/user-guide/connecting-microsoft-365/), [v9 upgrade](https://pnp.github.io/cli-microsoft365/v9-upgrade-guidance/)). Sans l'aval d'un admin du tenant client, cette voie est bloquée.
- **Voie la plus légère pour récupérer les fichiers :** le bouton « Synchroniser » ou « Ajouter un raccourci à Mes fichiers » de la bibliothèque SharePoint, via l'app OneDrive sur macOS. Aucune app registration n'est nécessaire, mais l'organisation doit autoriser la synchro des sites ([Sync SharePoint and Teams files](https://support.microsoft.com/en-us/sharepoint/sync/sync-sharepoint-and-teams-files-with-your-computer), [Sync files with OneDrive on macOS](https://support.microsoft.com/en-au/office/sync-files-with-onedrive-on-macos-d11b9f29-00bb-4172-be39-997da46f913f)). Avec Files On-Demand, il faudra peut-être forcer « Toujours conserver sur cet appareil » avant de convertir **(non vérifié)**. À défaut, un téléchargement manuel du dossier suffit.
- **Souveraineté et Claude Code :** avec le pattern LLM Wiki, c'est Claude Code qui lit les sources, donc l'API Anthropic. Pour des documents non sensibles, c'est acceptable. Si le client exige un traitement 100 % UE, il faut un agent branché sur un LLM UE ou local. Mistral publie un agent CLI, [mistralai/mistral-vibe](https://github.com/mistralai/mistral-vibe) (5,5k étoiles, v3.1.5 du 2026-11-24, licence non renseignée par l'API GitHub **(non vérifié)**). Les options de résidence des données d'Anthropic n'ont pas été vérifiées.

---

## 1. Famille « LLM Wiki » (pattern Karpathy)

### 1.1 Le pattern de Karpathy (gist)
Source : https://gist.github.com/karpathy/442a6bf555914893e9891c11519de94f (créé le 2026-04-04).

- **Trois couches.** `raw/` contient les sources : elles sont immuables et le LLM ne fait que les lire. `wiki/` contient des pages Markdown générées par le LLM (résumés, entités, concepts, overview) : « the LLM owns this layer entirely ». Le **schéma** est un fichier `CLAUDE.md` ou `AGENTS.md` qui fixe les conventions et les workflows, et que l'humain et le LLM font évoluer ensemble.
- **Trois opérations.**
  - *Ingest* : une source peut toucher 10 à 15 pages, et l'index et le log sont mis à jour à chaque fois.
  - *Query* : le LLM répond avec citations, et une bonne réponse peut être reclassée comme page du wiki.
  - *Lint* : le LLM cherche les contradictions, les pages orphelines et les liens manquants.
- **`index.md` et `log.md`.** `index.md` est le catalogue que le LLM lit en premier. `log.md` est un journal en ajout seul, avec des préfixes du type `## [date] ingest | Titre` qu'on peut filtrer avec grep.
- **Outils cités.** Obsidian sert d'« IDE » (graph view, Dataview, Marp). Le wiki est un simple dépôt git. **qmd** est cité comme moteur de recherche local (BM25 + vecteurs + rerank, CLI et MCP).
- **Échelle.** Selon le gist, l'approche par index « works surprisingly well at moderate scale (~100 sources, ~hundreds of pages) » et « avoids the need for embedding-based RAG infrastructure ». Au-delà, on ajoute un vrai moteur de recherche comme qmd.

Comme c'est une méthode, on peut la réutiliser sur n'importe quel projet avec un `CLAUDE.md` et deux dossiers, sans rien installer.

### 1.2 nashsu/llm_wiki (application de bureau)
- **Ce que c'est.** Une application Tauri v2 (backend Rust, front React 19) qui implémente le pattern de Karpathy avec beaucoup d'ajouts ([README](https://github.com/nashsu/llm_wiki)) :
  - un ingest en deux passes LLM (analyse, puis génération), avec un cache SHA256 qui saute les fichiers inchangés ;
  - un graphe de connaissances (Louvain, « insights ») et un mode « Read Sources Only » ;
  - un parsing multi-format (PDF, Office, EPUB…) avec MinerU en option ;
  - une recherche vectorielle **optionnelle** via **LanceDB**, avec n'importe quel endpoint `/v1/embeddings` compatible OpenAI ;
  - une **API HTTP locale `127.0.0.1:19828` et un serveur MCP** livré avec l'app ;
  - un wiki compatible Obsidian, avec génération d'un dossier `.obsidian/`.
- **Maturité.** 22 018 étoiles, dernier push le 2026-10-21, release v0.6.13 du 2026-10-22.
- **Licence.** GPL-3.0. GitHub affiche « NOASSERTION », mais le fichier `LICENSE` est bien la « GNU GENERAL PUBLIC LICENSE Version 3 » ([LICENSE](https://github.com/nashsu/llm_wiki/blob/main/LICENSE)).
- **LLM.** OpenAI, Anthropic, Google, **Ollama** ou fournisseur « Custom » (README, section Tech Stack). Mistral passerait par « Custom » s'il est compatible OpenAI **(non testé)**.
- **FR/NL.** La « Language-aware generation » ne liste que l'**anglais et le chinois** (README). La génération en français n'est pas garantie, et le néerlandais encore moins **(non vérifié)**.
- **Poids.** Un binaire natif (macOS, Windows, Linux) sans Docker. C'est pourtant une application complète, à configurer avec ses propres clés LLM.
- **Skill compagnon [nashsu/llm_wiki_skill](https://github.com/nashsu/llm_wiki_skill).** 156 étoiles, dernier push le 2026-05-19, pas de licence déclarée. Il ne contient que de la documentation (SKILL.md, api-reference.md, examples.md) : il apprend à Claude Code à interroger l'API locale avec `curl` (recherche hybride, lecture, graphe, rescan). Il suppose que l'app tourne et qu'un token est configuré (README du skill).

### 1.3 Autres implémentations (recherche GitHub « llm wiki », triée par étoiles)
| Dépôt | Type | Étoiles / dernier push | Licence | Remarques |
|---|---|---|---|---|
| [AgriciDaniel/claude-obsidian](https://github.com/AgriciDaniel/claude-obsidian) | Kit Claude Code + Obsidian (15 skills, 3 agents) | 16 872 / 2026-10-25 | MIT | « Based on Karpathy's LLM Wiki pattern ». Utilise une boîte `inbox/` et garde les originaux (README). |
| [SamurAIGPT/llm-wiki-agent](https://github.com/SamurAIGPT/llm-wiki-agent) | Skill/config d'agent (Claude Code, Codex, Gemini CLI) | 3 741 / 2026-11-30 | MIT | Structure `raw/` → `wiki/{sources,entities,concepts,syntheses}` + `graph.json`/`graph.html` (README). |
| [Astro-Han/karpathy-llm-wiki](https://github.com/Astro-Han/karpathy-llm-wiki) | **Un seul skill** au format Agent Skills | 2 842 / 2026-07-23 | MIT | Ingest, Query et Lint, avec citations. Installation : `npx add-skill Astro-Han/karpathy-llm-wiki`. Le README dit le skill utilisé en production (94 articles, 99 sources). C'est le plus proche du gist et le plus facile à lire pour apprendre. |
| [lucasastorian/llmwiki](https://github.com/lucasastorian/llmwiki) | Application web + MCP vers Claude | 1 805 / 2026-11-10 | Apache-2.0 | « Upload documents, connect your Claude account via MCP » (description du dépôt). |
| [atomicstrata/llm-wiki-compiler](https://github.com/atomicstrata/llm-wiki-compiler) | « Knowledge compiler » | 2 292 / 2026-11-28 | MIT | Non évalué en détail. |
| [kytmanov/obsidian-llm-wiki-local](https://github.com/kytmanov/obsidian-llm-wiki-local) | 100 % local avec Ollama | 856 / 2026-05-26 | MIT | Utile si la souveraineté stricte prime (description du dépôt). |
| [inkeep/open-knowledge](https://github.com/inkeep/open-knowledge) | IDE Markdown + LLM wiki | 4 944 / 2026-12-01 | GPL-3.0 | Non évalué en détail. |

La recherche « llm-wiki claude code skill » ne remonte presque que des petits dépôts. Les vrais skills Claude Code sont surtout ceux du tableau ci-dessus.

---

## 2. Famille RAG privé ou local, auto-hébergeable

### 2.1 Plateformes RAG avec interface de chat
**Open WebUI** ([open-webui/open-webui](https://github.com/open-webui/open-webui))
- **Ce que c'est.** Une interface de chat auto-hébergée, « built to run entirely offline », avec Ollama et toute API compatible OpenAI ([README](https://github.com/open-webui/open-webui)). Elle s'installe avec `pip install open-webui` ou Docker, et une image `:slim` délègue les embeddings et l'extraction à des services externes.
- **Maturité.** 159 937 étoiles, v0.13.5 du 2026-11-25.
- **Licence.** Ce n'est **pas une licence OSI pure** : c'est une BSD-3 avec une clause 4 qui interdit de retirer la marque « Open WebUI » au-delà de 50 utilisateurs sur 30 jours glissants, sauf licence entreprise ([LICENSE](https://github.com/open-webui/open-webui/blob/main/LICENSE)).
- **RAG.** L'embedding par défaut est `all-MiniLM-L6-v2`, un modèle anglais. L'extraction par défaut se fait avec pypdf. Les moteurs `tika`, `docling`, `mistral_ocr`, `document_intelligence`, `datalab_marker` et `mineru` sont configurables ([RAG](https://docs.openwebui.com/features/chat-conversations/rag/), [env](https://docs.openwebui.com/reference/env-configuration/), [Mistral OCR](https://docs.openwebui.com/features/chat-conversations/rag/document-extraction/mistral-ocr/)).
- **SharePoint.** Il s'agit d'un **sélecteur de fichiers** OneDrive/SharePoint, pas d'un connecteur de synchro. Il demande une app registration Entra (`ONEDRIVE_CLIENT_ID_BUSINESS`, `ONEDRIVE_SHAREPOINT_TENANT_ID`) ([doc](https://docs.openwebui.com/tutorials/integrations/onedrive-sharepoint/)). L'outil [oikb](https://docs.openwebui.com/ecosystem/knowledge-base-sync/) peut aussi synchroniser des dossiers vers des Knowledge Bases.
- **MCP.** Open WebUI est client MCP ([doc MCP](https://docs.openwebui.com/features/extensibility/mcp/)). Il n'a pas été vérifié qu'il expose ses Knowledge Bases comme serveur MCP pour Claude Code.

**AnythingLLM** ([Mintplex-Labs/anything-llm](https://github.com/Mintplex-Labs/anything-llm))
- **Ce que c'est.** Une application de bureau (Mac, Windows, Linux) ou un conteneur Docker, avec LanceDB par défaut et une compatibilité MCP côté client.
- **Fournisseurs.** Ollama, LocalAI et **Mistral** sont disponibles, à la fois pour le LLM et pour l'embedding ([README](https://github.com/Mintplex-Labs/anything-llm)).
- **Maturité et licence.** MIT, 68 813 étoiles, v1.20.0 du 2026-11-17.
- **Embedder natif.** C'est `all-MiniLM-L6-v2`, un modèle anglais. Pour du FR/NL, il faut le remplacer ([models README](https://github.com/Mintplex-Labs/anything-llm/blob/master/server/storage/models/README.md)).
- **Télémétrie.** Elle est active par défaut et se coupe avec `DISABLE_TELEMETRY` ([README](https://github.com/Mintplex-Labs/anything-llm#telemetry--privacy)).
- **Connecteurs.** Confluence, DrupalWiki, ObsidianVault, PaperlessNgx, dépôts Git, sites web et YouTube. Il n'y a **pas de connecteur SharePoint** (dossier [collector/utils/extensions](https://github.com/Mintplex-Labs/anything-llm/tree/master/collector/utils/extensions)).

**Onyx (ex-Danswer)** ([onyx-dot-app/onyx](https://github.com/onyx-dot-app/onyx))
- **Ce que c'est.** Une plateforme de recherche et de chat d'entreprise avec plus de 50 connecteurs, dont **SharePoint**, OneDrive, Teams et Outlook ([dossier connectors](https://github.com/onyx-dot-app/onyx/tree/main/backend/onyx/connectors)). Elle existe en déploiement air-gappable, et l'embedding comme le LLM peuvent tourner en local (Ollama, LiteLLM, vLLM) ([README](https://github.com/onyx-dot-app/onyx)).
- **MCP.** Onyx a un **serveur MCP** : « Point Claude Code… at Onyx » (README).
- **Maturité et licence.** 33 608 étoiles, v5.1.4 du 2026-11-30. La Community Edition est sous MIT ; l'Enterprise Edition a des fonctions en plus (README).
- **Poids.** La version standard demande au minimum 4 vCPU, 10 Go de RAM et 32 Go de disque, et de préférence 8 vCPU et 16 Go ([resourcing](https://docs.onyx.app/deployment/getting_started/resourcing)). La version « Lite » prend moins de 1 Go mais **n'indexe pas** de documents (README).
- **SharePoint.** Le connecteur passe aussi par une **app registration Entra avec consentement admin**, par secret ou par certificat. La synchro des permissions n'existe qu'en Cloud et en EE. Laisser la liste des sites vide ne marche que pour les instances SharePoint en anglais, espagnol ou allemand ([client-secret](https://docs.onyx.app/admins/connectors/official/sharepoint/client-secret), [certificate](https://docs.onyx.app/admins/connectors/official/sharepoint/certificate), [setup](https://docs.onyx.app/admins/connectors/official/sharepoint/sharepoint)). Il faudra donc lister les sites explicitement si le tenant est en FR ou NL **(déduction)**.

**RAGFlow** ([infiniflow/ragflow](https://github.com/infiniflow/ragflow))
- **Ce que c'est.** Un moteur RAG avec parsing « DeepDoc » (layout, OCR, tables) qui tourne sur CPU dans la v1.0 ([README](https://github.com/infiniflow/ragflow)).
- **Maturité et licence.** Apache-2.0, 94 986 étoiles, release stable v1.0.0 du 2026-11-06.
- **Poids.** Docker Compose avec MySQL, MinIO, NATS, Kvrocks et Elasticsearch ou Infinity. La configuration recommandée est 4 CPU, 16 Go de RAM et 50 Go de disque. Le README indique « macOS is not currently supported » pour les images (README).
- C'est le plus lourd des candidats.

**Kotaemon** ([Cinnamon/kotaemon](https://github.com/Cinnamon/kotaemon))
- **Ce que c'est.** Une interface Gradio de chat documentaire, avec RAG hybride et rerank, et GraphRAG en exemple. Elle fonctionne avec Ollama ou llama-cpp. Il faut l'image `full` (Unstructured) pour lire les docx ([README](https://github.com/Cinnamon/kotaemon)).
- **Maturité et licence.** Apache-2.0, 25 946 étoiles. Le **dernier push date du 2026-07-14** et la dernière release (v0.12.0) du 2026-05-31 : le projet ralentit.

**Khoj** ([khoj-ai/khoj](https://github.com/khoj-ai/khoj))
- **Ce que c'est.** Un « second cerveau » auto-hébergeable qui lit PDF, Markdown et Word, et s'utilise depuis Obsidian, Emacs ou le web ([README](https://github.com/khoj-ai/khoj)).
- **Maturité et licence.** AGPL-3.0, 38 308 étoiles. Le **dernier push date du 2026-08-02** et la dernière release est une bêta (2.0.0-beta.28 du 2026-03-26). Le développement ralentit.

### 2.2 RAG par graphe
**LightRAG** ([HKUDS/LightRAG](https://github.com/HKUDS/LightRAG)) : MIT, 40 974 étoiles, v1.5.8 du 2026-11-23. Le détail est en section 4(b).

### 2.3 Recherche locale légère pour Markdown, utilisable depuis Claude Code
**qmd** ([tobi/qmd](https://github.com/tobi/qmd))
- **Ce que c'est.** Un moteur de recherche « all local » qui combine BM25 (SQLite FTS5), recherche vectorielle, expansion de requête et rerank, avec fusion des résultats par RRF ([README](https://github.com/tobi/qmd)).
- **Maturité et licence.** MIT, 31 756 étoiles, v2.9.0 du 2026-11-18.
- **Installation.** `npm install -g @tobilu/qmd`. Il faut Node ≥ 22 (ou Bun) et le SQLite de Homebrew sur macOS.
- **Modèles.** Trois modèles GGUF sont téléchargés depuis HuggingFace au premier usage, pour environ 2 Go au total : embeddinggemma-300M (~300 Mo), qwen3-reranker-0.6b (~640 Mo) et un modèle d'expansion de 1,7B (~1,1 Go). Ils tournent sur CPU ou Metal via node-llama-cpp (README, section Requirements).
- **Intégration Claude Code.** Un plugin officiel s'installe avec `claude plugin marketplace add tobi/qmd` puis `claude plugin install qmd@qmd`. Le serveur MCP expose `query`, `get`, `multi_get`, `status` et `metadata`, et la CLI a des sorties `--json` et `--files` (README).
- **FR/NL.** L'embedding par défaut est « English-optimized ». Pour du multilingue, on passe à **Qwen3-Embedding-0.6B** (119 langues) avec `QMD_EMBED_MODEL=…`, puis on relance `qmd embed -f` (README). Le BM25 utilise le tokenizer `porter unicode61` ([src/store.ts](https://github.com/tobi/qmd/blob/main/src/store.ts)). Unicode61 retire les accents, mais porter ne fait que du stemming anglais ([sqlite FTS5](https://sqlite.org/fts5.html)). En pratique, le lexical fonctionne en FR/NL sans lemmatisation **(déduction)**.

**ripgrep** ([BurntSushi/ripgrep](https://github.com/BurntSushi/ripgrep))
- Licence Unlicense/MIT. 70 594 étoiles, release 16.0.0 du 2026-11-22.
- L'outil Grep de Claude Code est déjà adossé à rg (vérifié localement : `rg` est un alias vers le binaire Claude Code).
- Il n'y a rien à installer. C'est le rung zéro.

**SQLite FTS5**
- Fourni par la stdlib (sqlite3). Les tokenizers disponibles sont unicode61, ascii, porter et trigram. Unicode61 retire les diacritiques par défaut, et porter est « designed for use with English language terms only » ([doc](https://sqlite.org/fts5.html)).
- Pour une recherche lexicale maison, c'est inutile si qmd est adopté.

**Obsidian côté agent**
- La **CLI officielle d'Obsidian** est sortie avec la v1.12 (publique le 2026-02-27). Elle s'active dans Réglages → Général, et l'app doit tourner ([changelog 1.12.4](https://obsidian.md/changelog/2026-02-27-desktop-v1.12.4/), [obsidian.md/cli](https://obsidian.md/cli)).
- [cyanheads/obsidian-mcp-server](https://github.com/cyanheads/obsidian-mcp-server) : 722 étoiles, v3.9.0 du 2026-11-11.
- [MarkusPfundstein/mcp-obsidian](https://github.com/MarkusPfundstein/mcp-obsidian) : 4 558 étoiles, dernier push le 2026-08-31, aucune release. Il passe par le plugin Local REST API.
- Ces serveurs ne servent à rien si Claude Code lit déjà le vault comme un dossier, ce qui est le cas ici.

**basic-memory** ([basicmachines-co/basic-memory](https://github.com/basicmachines-co/basic-memory))
- AGPL-3.0, 4 793 étoiles, v1.0.0 du 2026-10-29.
- Des fichiers Markdown locaux avec recherche sémantique, rerank en option et un serveur MCP natif ([README](https://github.com/basicmachines-co/basic-memory)).
- Il est orienté « mémoire de conversation », plutôt que vers un corpus documentaire.

---

## 3. Conversion des documents (docx, pdf, pptx, xlsx → Markdown)

| Outil | Formats | Poids | Tables et PDF | FR/NL | Maturité / licence |
|---|---|---|---|---|---|
| **pandoc** (déjà installé, 3.8.3) | docx, **pptx et xlsx en entrée depuis 3.8.3**, odt, html… **Il ne lit pas le PDF** (vérifié localement avec `pandoc --list-input-formats`) | Un seul binaire, aucune dépendance | Très bon pour les tableaux docx. Avec xlsx, chaque feuille devient une section avec un tableau ([releases](https://pandoc.org/releases.html)). La **3.14** améliore nettement le lecteur pptx : runs de texte, groupes de formes, équations, notes du présentateur ([releases](https://github.com/jgm/pandoc/releases)). Il vaut donc mieux passer à la 3.14. | Aucune contrainte de langue, puisqu'il travaille sur le XML structuré | GPL-2.0+, 47 154 étoiles, 3.14 du 2026-11-12 |
| **markitdown** (Microsoft) | PDF, docx, pptx, xlsx, xls, Outlook, audio… | Python ≥ 3.10, extras à la carte. Pour le PDF, `pdfminer.six` + `pdfplumber`, sans ML ([pyproject](https://github.com/microsoft/markitdown/blob/main/packages/markitdown/pyproject.toml)) | Le PDF est extrait par pdfminer/pdfplumber, sans modèle de layout : les tableaux PDF complexes risquent d'être aplatis **(déduction, non mesuré)**. L'OCR passe par le plugin `markitdown-ocr` avec un LLM vision, ou par Azure Document Intelligence (cloud MS). Le README précise que la sortie est faite pour les LLM, pas pour une conversion haute fidélité ([README](https://github.com/microsoft/markitdown)). | Le PDF texte n'a pas de contrainte de langue ; l'OCR dépend du LLM vision | MIT, 199 215 étoiles, 0.1.9 du 2026-10-21. Un serveur `markitdown-mcp` existe ([packages](https://github.com/microsoft/markitdown/tree/main/packages)). |
| **docling** (IBM / LF AI) | PDF, DOCX, PPTX, XLSX, HTML, EPUB, images, EML/MSG… ([README](https://github.com/docling-project/docling)) | **PyTorch** et des modèles locaux. Fonctionne sur CPU, avec un index « CPU-only » sous Linux. Sur Mac Intel, il faut épingler torch 2.2.2 ([installation](https://docling-project.github.io/docling/getting_started/installation/)). La taille installée n'est pas publiée **(non vérifié, plusieurs centaines de Mo au minimum)**. | Le meilleur des trois sur les PDF : « page layout, reading order, table structure », formules, graphiques convertis en tables, OCR des scans, VLM GraniteDocling en option (README) | OCR : RapidOCR toujours inclus, EasyOCR et Tesseract en option ([installation](https://docling-project.github.io/docling/getting_started/installation/)). EasyOCR et Tesseract ont des modèles FR et NL **(non vérifié ici)**. | MIT, 71 256 étoiles, v2.155.0 du 2026-11-30 (release très fréquente). Il exécute tout en local, y compris en « air-gapped ». Un serveur MCP officiel existe : [docling-mcp](https://github.com/docling-project/docling-mcp), 806 étoiles, v3.5.1 du 2026-11-23. |

Aucun benchmark comparatif indépendant n'a été vérifié pour ce rapport. Le classement « docling > markitdown pour les tableaux PDF » repose sur les architectures décrites dans les README : modèle de structure de table d'un côté, extraction texte pdfminer de l'autre.

Il existe aussi une option cloud UE, **Mistral OCR** : `/v1/ocr`, OCR 4.1, avec une version auto-hébergeable selon l'annonce ([OCR 4](https://mistral.ai/news/ocr-4/), [model card](https://docs.mistral.ai/models/model-cards/ocr-4-0)). L'endpoint documenté est global. Les endpoints régionaux UE existent ([inference](https://mistral.ai/cloud/inference/)), mais leur disponibilité pour l'OCR **n'est pas vérifiée**.

---

## 4. Compromis wiki + RAG (hybrides)

L'idée est de garder le wiki Markdown lisible comme **source de vérité**, et d'y ajouter un index de recherche pour retrouver une « aiguille » : un chiffre ou une clause dans un document brut que le wiki n'a pas résumé.

### (a) Wiki comme source de vérité + qmd sur `wiki/` et `raw/`
- qmd existe et il est maintenu (v2.9.0 du 2026-11-18, MIT). Karpathy le cite lui-même dans le gist comme l'étape suivante.
- **Ce qu'il faut.** Node ≥ 22, `brew install sqlite`, environ 2 Go de modèles GGUF téléchargés une fois. Tout tourne sur CPU ou Metal, sans serveur ni Docker ([README](https://github.com/tobi/qmd)).
- **Mise en place.** Deux collections, `qmd collection add raw --name sources` et `qmd collection add wiki --name wiki`, plus un `qmd context add` par collection pour dire au LLM ce qu'est chaque arbre. Ensuite `qmd embed`, en réglant `QMD_EMBED_MODEL` sur Qwen3-Embedding pour le FR/NL.
- **Côté Claude Code.** Le plugin officiel ou le MCP donne accès à `query` (lex, vec, hyde, puis RRF et rerank), `get` et `multi_get`. Les pages du wiki sont trouvées en priorité, et les chunks bruts restent accessibles par BM25 et par vecteurs.
- **Souveraineté.** L'indexation et la recherche sont 100 % locales. Aucun appel LLM n'a lieu à l'indexation, à part l'embedding, lui aussi local. Seule la synthèse finale passe par Claude Code.
- **Limite.** C'est de la recherche, pas de la synthèse : la réponse reste construite par Claude Code à partir des extraits.

### (b) LightRAG sur le wiki et/ou les sources
- **Poids.** Les extras sont `pip install "lightrag-hku[api]"`, puis on lance `lightrag-server` (API, WebUI et routes compatibles Ollama). Le stockage par défaut est en fichiers locaux (JsonKV, NanoVectorDB, NetworkX). Le README le dit **« not suitable for production »** : tout le corpus tient en RAM. En production, il recommande PostgreSQL ([README](https://github.com/HKUDS/LightRAG)).
- **Appels LLM à l'indexation.** L'extraction entités-relations demande **un appel LLM par chunk** : « entity extraction — one LLM call per text chunk », « Entity-relation extraction runs on every text chunk » (README). Le coût d'indexation est donc proportionnel au corpus, à refaire pour chaque nouveau document.
- **Modèle local.** Le README cite **Qwen3-30B-A3B-Instruct** comme « reasonable minimum » en local. LightRAG exige des LLM plus capables qu'un RAG classique, parce qu'il doit extraire entités et relations puis répondre dans des contextes longs et bruités (README). Sur un Mac de développeur, c'est jouable mais lent **(non mesuré)**.
- **Fournisseurs.** Les bindings disponibles sont `openai` (tout endpoint compatible), `ollama`, `azure_openai`, `bedrock` et `gemini` ([env.example](https://github.com/HKUDS/LightRAG/blob/main/env.example)). Mistral passerait par le binding `openai` avec `LLM_BINDING_HOST` **(non testé)**. Ollama est donc pleinement souverain, au prix de la puissance de calcul.
- **Langue.** `SUMMARY_LANGUAGE` fixe la langue des noms d'entités et des résumés, `English` par défaut (env.example). Pour un corpus FR/NL, on choisit une langue pivot, sinon on obtient des entités en double FR et NL **(déduction)**.
- **MCP.** Il n'y a **pas de serveur MCP officiel** : le dépôt n'en contient pas. Il existe des serveurs communautaires comme [shemhamforash23/lightrag-mcp](https://github.com/shemhamforash23/lightrag-mcp) (128 étoiles, dernier push le 2026-06-08, sans licence déclarée). L'API REST et les routes compatibles Ollama peuvent aussi servir.
- **Lisibilité.** Le graphe est un graphe d'entités stocké en NetworkX ou dans une base, visible dans la WebUI. Ce n'est **pas** de la prose curée. Il **duplique** le travail d'extraction du wiki (entités et concepts) sans produire de pages qu'on peut relire et corriger dans Obsidian **(analyse)**.
- **Sécurité.** Le serveur écoute par défaut sur `0.0.0.0` **sans authentification** : il faut mettre `HOST=127.0.0.1` ou `LIGHTRAG_API_KEY` (README).
- **Verdict.** Sur une centaine de documents de projet qu'un wiki va de toute façon synthétiser, LightRAG coûte cher, à la fois en appels LLM et en machine. Il apporte peu par rapport à « wiki + qmd ». Il prend son sens quand le corpus est trop gros pour être « wikifié » à la main par l'agent et que les questions sont relationnelles, du type « quels acteurs sont liés à quels lots ».

### (c) Projets qui combinent déjà les deux
- **nashsu/llm_wiki.** Wiki Karpathy + LanceDB en option (embeddings compatibles OpenAI, donc Ollama possible) + recherche hybride exposée par MCP et HTTP, interrogeable depuis Claude Code avec llm_wiki_skill ([README](https://github.com/nashsu/llm_wiki)). C'est l'hybride le plus intégré, mais il impose son application, sa génération (anglais ou chinois annoncés) et sa propre boucle LLM à la place de Claude Code.
- **basic-memory.** Markdown + recherche sémantique et hybride + serveur MCP, en AGPL ([README](https://github.com/basicmachines-co/basic-memory)). Il est orienté mémoire, pas ingestion documentaire.
- **swarmclawai/swarmvault.** Il se présente comme « LLM Wiki… knowledge graph builder, RAG knowledge base » (MIT, 741 étoiles, dernier push le 2026-06-30, [dépôt](https://github.com/swarmclawai/swarmvault)). Non évalué en détail.

### Conclusion de cette section
L'hybride le plus léger qui retrouve encore une aiguille dans les documents bruts est **un wiki Karpathy maintenu par Claude Code + qmd indexant `wiki/` et `raw/`** (les Markdown convertis), avec l'embedding Qwen3 multilingue. Il ne demande ni serveur, ni Docker, ni appel LLM à l'indexation, et il est déjà intégré à Claude Code par plugin ou MCP. LightRAG n'apporte un vrai plus que pour des questions relationnelles sur un gros corpus, et son coût d'indexation est proportionnel au nombre de chunks.

---

## 5. Tableau comparatif

| Outil | Rôle | Poids | Maturité (2026-12-01) | Licence | Souveraineté (local / Ollama / Mistral) | Claude Code / MCP | FR/NL | SharePoint |
|---|---|---|---|---|---|---|---|---|
| Pattern Karpathy (gist) | Méthode | Aucun | Gist du 2026-04-04 | — | Dépend de l'agent (Claude Code = Anthropic) | Natif : CLAUDE.md + fichiers | Le wiki est écrit dans la langue choisie | — |
| Astro-Han/karpathy-llm-wiki | Skill | 1 skill | 2,8k / 2026-07-23 | MIT | Idem | Skill Claude Code | Libre | — |
| nashsu/llm_wiki | App de bureau wiki + vecteurs | Binaire Tauri | 22k / v0.6.13 du 2026-10-22 | GPL-3.0 | Ollama, Custom, OpenAI, Anthropic | MCP + API HTTP + skill | Génération annoncée EN/ZH seulement | Non |
| qmd | Recherche hybride locale | Node + ~2 Go de modèles, CPU/Metal | 31,8k / v2.9.0 du 2026-11-18 | MIT | 100 % local | Plugin + MCP + CLI JSON | Via Qwen3-Embedding ; BM25 sans stemming FR/NL | Non |
| ripgrep | Recherche lexicale | Déjà présent | 70,6k / 16.0.0 du 2026-11-22 | MIT/Unlicense | Local | Grep intégré | Littéral | Non |
| pandoc | Conversion Office | 1 binaire (installé) | 47k / 3.14 du 2026-11-12 | GPL-2.0+ | Local | CLI | Neutre | Non |
| markitdown | Conversion multi-format | Python léger (extras) | 199k / 0.1.9 du 2026-10-21 | MIT | Local (OCR via LLM ou Azure en option) | CLI + markitdown-mcp | Neutre (PDF texte) | Non |
| docling | Conversion PDF haute fidélité | Python + PyTorch, CPU OK | 71k / v2.155.0 du 2026-11-30 | MIT | Local, air-gapped | CLI + docling-mcp | OCR RapidOCR/EasyOCR/Tesseract | Non |
| LightRAG | RAG par graphe | pip + serveur ; LLM ≥ 30B en local | 41k / v1.5.8 du 2026-11-23 | MIT | Ollama ou compatible OpenAI | Pas de MCP officiel | `SUMMARY_LANGUAGE` | Non |
| Onyx CE | Recherche et chat d'entreprise | Docker, 10–16 Go de RAM | 33,6k / v5.1.4 du 2026-11-30 | MIT (CE) | Air-gappable, Ollama, LiteLLM, vLLM | **Serveur MCP** | Embedding au choix | **Oui** (app Entra + consentement admin) |
| Open WebUI | Chat + KB | pip ou Docker | 160k / v0.13.5 du 2026-11-25 | BSD-3 + clause de marque | Offline, Ollama | Client MCP | Embedding par défaut anglais | Sélecteur de fichiers (app Entra) |
| AnythingLLM | Chat + RAG | App de bureau ou Docker | 68,8k / v1.20.0 du 2026-11-17 | MIT | Ollama, Mistral ; télémétrie à couper | Client MCP | Embedder natif anglais | Non |
| RAGFlow | Moteur RAG + parsing | Docker, 16 Go de RAM, 50 Go | 95k / v1.0.0 du 2026-11-06 | Apache-2.0 | Local | Non vérifié | Non vérifié | Non vérifié |
| Kotaemon | Chat documentaire | Docker (lite ou full) | 25,9k / push du 2026-07-14 | Apache-2.0 | Ollama | Non vérifié | — | Non |
| Khoj | Second cerveau | Serveur | 38,3k / bêta du 2026-03 | AGPL-3.0 | Local ou cloud | Non vérifié | — | Non |

---

## 6. Recommandation

### Configuration la plus légère qui marche (rien à installer à part qmd, voire rien du tout)
1. **Récupérer.** Synchroniser la bibliothèque SharePoint avec l'app OneDrive, ou la télécharger, vers `raw/originals/`. On ne touche pas à `m365` tant que le tenant n'a pas d'app registration.
2. **Convertir vers `raw/md/`.**
   - docx, pptx et xlsx : **pandoc**, déjà installé. Passer à la 3.14 pour un meilleur lecteur pptx. Par exemple `pandoc in.docx -t gfm --extract-media=raw/media -o raw/md/in.md`.
   - PDF : **markitdown** sans installation permanente (`uvx --from 'markitdown[pdf]' markitdown in.pdf -o out.md`) **(commande non testée)**.
   - Si un PDF est scanné ou a des tableaux qui sortent illisibles, ce fichier seul passe par **docling** (`uvx docling in.pdf --to md`, **non testé**).
   - On garde le nom d'origine et un frontmatter `source:` qui pointe vers le fichier SharePoint.
3. **Wiki.** Appliquer le pattern de Karpathy dans le vault Obsidian :
   - un `CLAUDE.md` qui sert de schéma : langue de rédaction FR, termes NL gardés entre parenthèses, une page `glossaire-fr-nl.md`, des citations `[[raw/md/…]]` ;
   - `wiki/index.md` et `wiki/log.md` ;
   - les commandes Ingest, Query et Lint.
   Pour démarrer vite, on s'inspire du skill [Astro-Han/karpathy-llm-wiki](https://github.com/Astro-Han/karpathy-llm-wiki). Écrire son propre `CLAUDE.md` reste le meilleur moyen d'apprendre une approche réutilisable.
4. **Chercher.** À moins d'une centaine de sources, `index.md` et le Grep intégré (ripgrep) suffisent, comme le dit le gist. Dès que Claude Code rate des faits présents dans `raw/`, on ajoute **qmd** (plugin Claude Code) sur `wiki/` et `raw/md/`, avec `QMD_EMBED_MODEL` réglé sur Qwen3-Embedding-0.6B.

C'est la configuration la plus légère, entièrement open source, qui fonctionne hors ligne en dehors de Claude Code. Les fichiers Markdown sont lisibles et versionnables avec git.

### Quand passer à un RAG plus lourd
- **D'autres personnes que le développeur** (l'équipe du client) doivent interroger la base dans une interface web, avec des comptes et des droits.
- On veut une **synchro SharePoint continue** qui respecte les permissions, plutôt qu'un export ponctuel.
- Le corpus dépasse ce qu'un agent peut wikifier à la main : de l'ordre de milliers de documents **(seuil indicatif)**.
- Le client exige que **le LLM lui-même** soit souverain, en local ou sur un hébergement UE.

### L'option pour passer à l'étape suivante
- **Onyx Community Edition (MIT), auto-hébergé chez un hébergeur UE.** Il a un connecteur SharePoint natif, qui demande une app Entra avec consentement admin et une liste de sites explicite si le tenant est en FR ou NL. Il accepte un LLM et un embedding locaux (Ollama, vLLM, LiteLLM, ou Mistral via LiteLLM, **non testé**). Il expose un **serveur MCP** pour continuer à l'interroger depuis Claude Code. Il faut compter 4–8 vCPU et 10–16 Go de RAM.
- **Alternative plus simple sans connecteur.** Open WebUI avec Docling et Ollama, mais attention à la clause de marque au-delà de 50 utilisateurs.
- **Si le besoin porte sur des questions relationnelles** dans un très gros corpus, LightRAG avec PostgreSQL et un LLM d'extraction au moins de la taille de Qwen3-30B-A3B. Il n'a pas de MCP officiel.
