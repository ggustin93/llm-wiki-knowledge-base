# Conversion documents → Markdown + images utiles : docling ou mieux ?

> Recherche du 2026-12-01, réalisée par un agent de recherche (Perplexity, gh, Context7), sur les sources primaires citées en fin de document.
>
> Sources : dépôts officiels (lus via `gh api`), cartes de modèles Hugging Face, PyPI et READMEs de benchmarks. **[NV]** = non vérifié dans une source primaire. **[NT]** = commande tirée de la doc mais pas exécutée.
> Vérifié en local sur ce Mac (macOS 27.2.1) : `tesseract` et `pandoc` sont installés. `docling`, `marker` et `mineru` ne le sont pas.

## TL;DR

- **docling est le bon outil pour ce corpus**, surtout à cause des images. C'est le seul outil open source (MIT, poids Apache/MIT) qui, en local, fait les trois choses à la fois : (a) exporter les figures en PNG référencés depuis le Markdown, (b) garder leur page, leur bbox et leur légende dans le JSON, (c) **classer chaque image** en 26 classes (logo, icon, signature, stamp, qr_code, flow_chart, screenshot_from_computer, bar_chart…). Cela vaut aussi pour docx, pptx et xlsx.
- **PDF : remplacer markitdown par docling.** markitdown n'a pas d'OCR local (son plugin OCR passe par un LLM cloud), pas de reconstruction de tableaux et pas d'export d'images.
- **Office : docling partout, pandoc en solution de repli.** Aucun benchmark public ne compare docling et pandoc sur docx/pptx. Un A/B sur une dizaine de fichiers est donc nécessaire. docling a deux atouts concrets : les graphiques natifs pptx/xlsx sont reconstruits en tableaux et classés, et le format image + métadonnées est le même que pour les PDF.
- **Si docling bute sur des PDF difficiles** (tableaux très denses, scans dégradés), utiliser le VLM local *dans docling* (`granite_docling_v2_500m` ou `mineru2_pro`, en MLX sur Mac) plutôt que d'ajouter un deuxième outil. marker est plus rapide et mieux noté sur le benchmark de son éditeur, mais ses poids sont sous OpenRAIL-M modifiée, une licence non OSI et restreinte au-delà de 5 M$ de CA ou de financement.
- **Filtrer les images** avec le classifieur de docling, plus deux heuristiques très simples (taille minimale, même hash présent dans au moins 3 documents). L'agent n'arbitre que la classe `other`.

---

## 1. Comparatif

| Outil | Licence code / poids | Maturité (étoiles, dernière release) | Installation | Mac CPU/Metal | Tableaux PDF / scans | OCR FR/NL | Office natif | Images : export / position / légende / classification | Appel shell |
|---|---|---|---|---|---|---|---|---|---|
| **docling** | MIT / Apache-2.0 (layout Heron, granite-docling), MIT (classifieur) [1][2][3] | 71 256 ★, v2.155.0 du 2026-11-30 [1] | Moyenne (torch + modèles ; taille [NV]). Variante `docling-slim` modulaire [4] | Oui : `--device mps`, ocrmac (Apple Vision), VLM en MLX [5][6] | TableFormer (`--table-mode accurate`) ; OCR auto des zones bitmap ou `--ocr-mode full_page` [5] | ocrmac : fr-FR et nl-NL **vérifiés en local** ; tesseract `fra,nld` [7] | docx, pptx, xlsx, eml, odt… (`--from`) [5] | **Oui ×4** : `--image-export-mode referenced`, prov page+bbox dans le JSON, captions, `--enrich-picture-classes` (26 classes) [5][3] | `docling convert f --to md --to json …` |
| **markitdown** | MIT / – [8] | 199 223 ★, v0.1.9 du 2026-10-21 [8] | Légère | CPU, pas de modèle | Texte pdfminer [NV], pas de structure de tableau, **pas d'OCR local** (plugin `markitdown-ocr` = LLM Vision via client OpenAI) [8] | Non (local) | docx, pptx, xlsx | Pas d'export de fichiers. `--keep-data-uris` met le base64 inline. Les légendes d'images passent par des « web-hosted services » [8] | `markitdown f -o f.md` |
| **pandoc** 3.14 | GPL-2.0 (API GitHub ; « or later » [NV]) | 47 155 ★, 3.14 du 2026-11-12 [9] | Déjà installé | CPU | Pas de lecteur PDF en entrée [10] | – | docx, pptx, **xlsx** en entrée [10] | `--extract-media=DIR` extrait tous les médias (nom d'origine ou SHA1), pas de classification. Légendes Word gardées si stylées [NV]. Graphiques natifs probablement perdus [NV] [10] | `pandoc f -t gfm --extract-media=…` |
| **marker** | Apache-2.0 / **OpenRAIL-M modifiée** : gratuite pour la recherche, l'usage personnel et les structures < 5 M$ de financement ou de CA, licence commerciale au-delà [11] | 41 142 ★, v2.2.0 du 2026-11-12 [11] | Moyenne : torch, plus `llama-server` (brew llama.cpp) pour les modes VLM [11] | Mode `fast` CPU/MPS (Indra ONNX, environ 29 Mo de poids) [11] | Selon l'éditeur : 78,6 OmniParseBench en `fast` et 80,5 en `balanced`, contre 67,5 pour docling [11] | Surya multilingue [11] | Office converti en HTML puis en PDF (WeasyPrint), extra `marker-pdf[full]` [12] | Export d'images oui (blocs Figure/Picture, JSON avec bbox), **pas de classification** [11] | `marker_single f --mode fast --output_format markdown` [NT] |
| **MinerU** 4 | « MinerU Open Source License » = Apache-2.0 + licence commerciale au-delà de 100 M MAU ou 20 M$/mois + attribution pour les services en ligne. Poids MinerU2.5-Pro : Apache-2.0 [13][14] | 84 580 ★, 4.2.3 du 2026-11-16 [13] | Lourde : environ 0,8 Go (basic ONNX) à 2–3 Go (standard), 8–16 Go de RAM [13] | MPS/Metal ; tier `standard` recommandé sur Apple Silicon [13] | Très fort en tableaux (voir §4) | [NV] pour le néerlandais | docx, pptx, xlsx en tier `flash` (natif) [13] | Images en blocs, lecture par bloc `--format image`. Pas de classification logo/icone [13]. **Télémétrie activée par défaut** (sans contenu ; `MINERU_TELEMETRY_DISABLED=1`) [13] | `mineru parse f --json` [NT] |
| **PyMuPDF (ex-pymupdf4llm)** | **AGPL-3.0**. Le support Office (`pymupdf-office`) est **propriétaire** [15][16] | PyMuPDF 11 228 ★, v2.2 du 2026-11-25. Le dépôt pymupdf4llm n'est plus qu'un paquet vide : le code est intégré à PyMuPDF 2.x [15][17] | Légère (ONNX) | CPU rapide | Layout ML et tableaux ; OCR via RapidOCR ou Tesseract [15] | via Tesseract `fra+nld` | Seulement via `pymupdf-office` (commercial) [16] | Export d'images possible [NV pour les options], pas de classification | API Python |
| **olmOCR** | Apache-2.0 / Apache-2.0 [18] | 19 870 ★, v0.4.27 du 2026-03-12 (peu actif depuis) [18] | Lourde : VLM 7B, **GPU NVIDIA ≥ 12 Go** [18] | **Non** (ou serveur distant, donc hors souveraineté) | 82,4 olmOCR-bench [18] | oui (VLM) | Non | Non (texte seulement) | `olmocr ./ws --pdfs …` |
| **Unstructured** | Apache-2.0 [19] | 15 811 ★, 0.27.38 du 2026-11-24 [19] | Lourde : poppler, tesseract, modèles hi_res | CPU | Stratégie `hi_res` | Tesseract `languages=["fra","nld"]` [20] | docx, pptx, xlsx | `extract_image_block_types=["Image","Table"]` + `extract_image_block_output_dir` [20], pas de classification. Sortie en *éléments* ; `elements_to_md` existe [21] | API Python |
| *Mistral OCR* (option UE, cloud) | Propriétaire | OCR 4.1 annoncé [22] | – | – | Fort (89,5 OmniParseBench selon Datalab [11] ; 85,66 OmniDocBench v1.6 [23]) | oui | Non | Images en base64 (`include_image_base64`) + blocs avec bbox [22][NV] | API |

**Autres options 2026 repérées** (toutes GPU ou moins adaptées ici) : Chandra OCR 2 (Datalab, 4,5B, poids `openrail` [24], 90,1 OmniParseBench selon son éditeur [11]) et PaddleOCR-VL-1.6 (Apache-2.0, 96,34 OmniDocBench v1.6 [23]). Les deux visent le GPU. Le plus utile est que **docling sait piloter localement plusieurs de ces VLM via MLX** : `granite_docling_v2_500m/2b`, `mineru2_pro`, `nemotron_parse_v3_5` [6].

---

## 2. Ce que docling sait faire exactement pour les images (vérifié dans le code)

- **Export** : `--image-export-mode placeholder|embedded|referenced`. La valeur par défaut est `embedded`. `referenced` écrit des PNG référencés depuis le Markdown [5]. Avec un export d'images demandé, la CLI active `generate_picture_images=True` et `images_scale=2` [25].
- **Images PDF d'origine** : `--use-embedded-picture-images` reprend l'image intégrée au PDF au lieu d'un recadrage rendu, quand c'est possible [5].
- **Position et légende** : le JSON DoclingDocument garde chaque `PictureItem` avec sa provenance (page, bbox) et ses captions. Le Markdown suit l'ordre de lecture. L'option `caption_placement` existe côté sérialiseur [26].
- **Classification** : `--enrich-picture-classes` applique `DocumentFigureClassifier-v2.5`. C'est un EfficientNet-B0 sous licence MIT, avec 26 classes. Accuracy 0,907. Précision/rappel : logo 0,93/0,92, icon 0,84/0,83, flow_chart 0,76/0,82, screenshot_from_computer 0,86/0,72, pie_chart 0,97/0,94. La classe `other` est faible (0,42/0,38) [3].
- **S'applique aussi à docx/pptx/xlsx** : `SimplePipeline` (Office) hérite de `ConvertPipeline`, qui porte `do_picture_classification` et `do_picture_description` [27][28].
- **La classe apparaît dans le Markdown** : `MarkdownParams.include_picture_classification=True` par défaut [26]. Format exact à vérifier sur un fichier [NV].
- **Description d'images** (`--enrich-picture-description`) avec un VLM local (SmolVLM par défaut) ou une API. Elle accepte des filtres `classification_allow/deny`, `classification_min_confidence` et `picture_area_threshold` (5 % de la page par défaut) [29]. Inutile ici : Claude regardera lui-même les images.
- **Graphiques Office** : les backends docx, pptx et xlsx reconstruisent les graphiques natifs en tableau et les classent. Le rendu en image demande LibreOffice (`render_chart_images`) [30].

---

## 3. Réponses concrètes

### 3.1 Pipeline recommandé par format

Installation unique (non testée) [NT] :

```bash
# docling + moteur OCR Apple Vision ; uvx pour rester sans venv permanent
uvx --from 'docling[ocrmac]' docling --version
```

L'extra `ocrmac` existe [4]. Sur macOS, `--ocr-engine auto` choisit ocrmac s'il est installé [31].

| Format | Commande | Statut |
|---|---|---|
| **PDF texte** | `docling convert "$f" --to md --to json --image-export-mode referenced --enrich-picture-classes --table-mode accurate --ocr-engine ocrmac --ocr-lang fr-FR,nl-NL --output "$OUT"` | [NT], options vérifiées dans [5] |
| **PDF scanné** | idem, avec `--ocr-mode full_page` en plus (remplace `--force-ocr`, déprécié) | [NT] [5] |
| **PDF très difficile** | `docling convert "$f" --pipeline vlm --vlm-model granite_docling_v2_500m --to md --to json --image-export-mode referenced --output "$OUT"` (nécessite `mlx-vlm>=0.8.1` pour MLX [6]) | [NT], vitesse Mac [NV] |
| **docx / pptx / xlsx** | `docling convert "$f" --to md --to json --image-export-mode referenced --enrich-picture-classes --output "$OUT"` | [NT] |
| docx (repli) | `pandoc "$f" -t gfm --extract-media="$OUT/media/$(basename "$f" .docx)" -o "$OUT/$(basename "$f" .docx).md"` | commande actuelle, doc [10] |
| xlsx (repli) | `pandoc "$f" -t gfm -o "$OUT/x.md"` (lecteur xlsx présent dans pandoc [10]) | déjà en place |
| **eml** | `docling convert "$f" --to md` (format `email` accepté par `--from` [5]) | [NT] |
| **jpg/png** | copier tels quels dans les assets (Claude les lit directement) ; OCR seulement si c'est un scan de texte : `docling convert img.png --to md` | [NT] |
| **eps / ai** | `gs -q -dSAFER -dEPSCrop -sDEVICE=png16m -r150 -o out.png in.eps` ; la plupart des `.ai` sont des PDF compatibles, donc même commande [NV] | [NT] |
| **BPMN** | aucune conversion : c'est du XML, l'agent le lit et produit le Mermaid | – |

Points pratiques :
- Le `--ocr-lang` d'ocrmac attend les codes que macOS déclare. **Vérifié en local** : `VNRecognizeTextRequest` (niveau accurate) liste `fr-FR` et `nl-NL` sur ce Mac [7].
- Repli pour l'OCR si ocrmac donne de mauvais résultats : `--ocr-engine tesseract --ocr-lang fra,nld` (tesseract est déjà installé via Homebrew ; vérifier que `nld.traineddata` est présent [NV]).
- Débit indicatif : environ 1,27 à 2,45 pages/s sur M3 Max sans OCR (rapport technique docling, 2024) [32]. Pour un ordre de grandeur de 1 500 pages PDF, compter environ 15 à 40 min avec OCR partiel [NV, estimation].

### 3.2 Garder les images utiles, jeter les décoratives (le moins d'effort)

Il y a trois options :

| Option | Effort | Fiabilité | Limite |
|---|---|---|---|
| Classifieur natif docling | un flag | bonne sur logo/icon/qr/signature (P≥0,84) [3] | classe `other` peu fiable ; seulement sur les fichiers passés par docling |
| Heuristiques (taille, hash, ratio) | environ 20 lignes de script | très bonne pour les logos répétés | ne sait pas distinguer une photo d'un schéma |
| Laisser l'agent décider | zéro script, mais beaucoup de tokens | la meilleure | coûteux sur des centaines d'images, non déterministe |

**Recommandation : combiner les trois, dans cet ordre, avec un seul petit script de tri après conversion.**
1. Supprimer si la classe docling vaut `logo`, `icon`, `qr_code`, `bar_code`, `signature`, `stamp` ou `page_thumbnail` (confiance ≥ 0,6).
2. Supprimer si la taille est < 120 px sur un côté ou < 8 Ko, ou si le ratio est > 8:1 (bandeaux, filets).
3. Supprimer si le même SHA-256 apparaît dans **3 documents ou plus** (logos et fonds de charte récurrents). C'est l'heuristique la plus rentable pour un corpus d'administration.
4. Garder tout le reste, en écrivant la classe dans un `images.json` à côté du `.md`. L'agent ne tranche que les cas `other`/`photograph`, au moment où il rédige la page du wiki.

Il vaut mieux déplacer les images rejetées vers `_rejected/` que les effacer, pour pouvoir revenir en arrière. Le chemin exact de la classe dans le JSON docling (`picture.meta.classification…`) est à confirmer sur une première sortie [NV]. Sans docling (repli pandoc), seules les étapes 2 à 4 s'appliquent.

### 3.3 markitdown → docling pour les PDF ? pandoc encore utile ?

- **PDF : oui, remplacer markitdown entièrement.** markitdown ne fait ni OCR local, ni structure de tableaux, ni export d'images pour les PDF [8]. docling couvre ces trois manques. Il reste en open source et 100 % local.
- **docx/pptx : passer à docling par défaut, garder pandoc en repli.** Raisons :
  - un seul format de métadonnées d'images (classe, légende, ordre) pour tout le corpus ;
  - les graphiques natifs pptx/xlsx sont reconstruits en tableaux [30] ;
  - l'outil à installer est de toute façon nécessaire pour les PDF.
  
  pandoc reste excellent sur la structure docx (listes, notes, titres) et `--extract-media` récupère tous les médias, y compris EMF/WMF [10]. Il n'existe **aucun benchmark public docling vs pandoc sur Office**. Il faut donc faire un A/B sur 5 docx et 5 pptx représentatifs avant de basculer.
- **Pistes écartées** : marker (licence des poids non OSI et restreinte au-delà de 5 M$ [11], pas de classification d'images), MinerU en outil principal (lourd, télémétrie activée par défaut, pas de classification [13]), PyMuPDF (AGPL et Office propriétaire [15][16]), olmOCR (GPU NVIDIA requis [18]), Unstructured (installation lourde, sortie en éléments plutôt qu'en Markdown, pas de classification [19][20]).
- **Option UE signalée** : Mistral OCR 4.1, environ 4 $ / 1 000 pages, avec endpoint d'inférence UE et self-hosting annoncés [22]. Ces informations viennent de Perplexity et doivent être vérifiées dans le contrat et la doc avant tout usage. À réserver aux quelques PDF où docling et son VLM local échouent, avec accord explicite.

### 3.4 Benchmarks publics (chiffres et dates)

| Benchmark | Date / version | Scores pertinents | Remarque |
|---|---|---|---|
| **OmniDocBench** (CVPR 2025, opendatalab) [23] | v1.6, leaderboard mis à jour le 2026-11-26 | PaddleOCR-VL-1.6 **96,34** · MinerU2.5-Pro **95,75** · GLM-OCR 95,22 · dots.ocr 90,77 · MinerU-Pipeline 86,47 · olmOCR 85,74 · Mistral OCR 85,66 · Marker **78,44** | **docling est absent de v1.6** (il avait été évalué en v1.0, janvier 2025). Benchmark centré chinois/anglais. Overall = moyenne (1−EditDist texte, TEDS tableaux, CDM formules) |
| **olmOCR-bench** (AllenAI) [18] | table du README, modèles 2025 | Chandra 0.1.0 **83,1** · Infinity-Parser 82,5 · olmOCR v0.4.0 82,4 · PaddleOCR-VL 80,0 · Marker 1.10.1 76,1 · DeepSeek-OCR 75,7 · MinerU 2.5.4 75,2 · Mistral OCR 72,0 | docling absent. Tests unitaires pass/fail, PDF anglais |
| **OmniParseBench** (Datalab, éditeur de marker) [11] | README marker v2.2.0, 2026-11 | Chandra OCR 2 90,1 · Mistral OCR 89,5 · Marker vllm 85,9 · balanced 80,5 · **fast (CPU/MPS) 78,6** · **docling 67,5** · PP-StructureV3 58,4 · Tesseract 5,9 | **Mesuré par l'éditeur concerné**. 92 langues, 16 288 tests |
| **Carte Granite Docling V2** (IBM, éditeur de docling) [2] | 2026-11 (carte encore marquée « RELEASE: … » à finaliser) | Granite Docling V2 2B **96,5** · V2 500M 94,9 · dots.mocr 94,6 · MinerU 2.5 Pro 94,4 · Chandra 90,3 · Granite-Docling 258M 79,4 (métrique 1−NED agrégée sur 16 205 pages, mappées en DocLang) | **Mesuré par l'éditeur concerné**. Métrique différente d'OmniDocBench |
| Rapport technique docling [32] | arXiv 2408.09869, 2024 | 1,27 à 2,45 pages/s sur M3 Max, OCR désactivé | vitesse uniquement |

**Lecture** : aucun benchmark ne porte sur des documents administratifs FR/NL. Les deux classements les plus cités venant de tiers (OmniDocBench, olmOCR-bench) n'incluent pas docling dans leur version actuelle. Sur la qualité brute des PDF, les VLM spécialisés (PaddleOCR-VL, MinerU2.5-Pro) dominent. Le pipeline classique de docling est moyen (67,5 selon Datalab). Ses vrais atouts ici sont la licence, l'usage local, l'Office natif et surtout la **classification des images**. Si la qualité des tableaux PDF déçoit, `--pipeline vlm --vlm-model mineru2_pro` ou `granite_docling_v2_500m` donne accès à ces modèles de tête **sans quitter docling** [6].

---

## Recommandation

1. **Installer docling** (`uvx --from 'docling[ocrmac]' docling …`) et l'utiliser pour **PDF, docx, pptx, xlsx et eml** avec `--to md --to json --image-export-mode referenced --enrich-picture-classes`. Pour les PDF, ajouter `--ocr-engine ocrmac --ocr-lang fr-FR,nl-NL`, puis `--ocr-mode full_page` sur les scans.
2. **Retirer markitdown** du pipeline. **Garder pandoc** comme solution de repli pour les docx et xlsx, et comme référence pour un A/B sur 10 fichiers Office avant la bascule définitive.
3. **Écrire un seul script de tri** après conversion : classes décoratives docling + taille minimale + hash présent dans au moins 3 documents. Il produit un `images.json` (classe, page, légende) et déplace les rejets dans `_rejected/`. L'agent ne regarde que les images gardées, au moment de les redessiner en Mermaid.
4. **Escalade pour les PDF difficiles** : le VLM MLX via docling (`granite_docling_v2_500m`, sinon `mineru2_pro`). En dernier recours, Mistral OCR (UE), signalé comme tel et soumis à accord explicite.
5. **Hors conversion** : BPMN lu tel quel ; EPS/AI rendus en PNG avec Ghostscript ; jpg/png copiés.
6. **Premier test à faire** : 3 PDF (1 texte, 1 avec tableaux, 1 scanné), 2 pptx et 2 docx. Mesurer le temps, vérifier tableaux et OCR néerlandais, et contrôler le format de la classe dans le JSON avant d'écrire le script de tri.

---

## Sources

1. docling, dépôt et releases : https://github.com/docling-project/docling · https://github.com/docling-project/docling/releases/tag/v2.155.0 · licence MIT : https://github.com/docling-project/docling/blob/main/LICENSE
2. Granite Docling V2 500M (Apache-2.0, langues dont fr/nl, table de benchmark) : https://huggingface.co/ibm-granite/granite-docling-v2-500m · layout Heron (Apache-2.0) : https://huggingface.co/docling-project/docling-layout-heron · granite-docling-258M (Apache-2.0) : https://huggingface.co/ibm-granite/granite-docling-258M
3. DocumentFigureClassifier v2.5 (MIT, 26 classes, métriques) : https://huggingface.co/docling-project/DocumentFigureClassifier-v2.5
4. Installation docling (extras `ocrmac`, `vlm`, docling-slim) : https://github.com/docling-project/docling/blob/main/docs/getting_started/installation.md
5. Référence CLI docling : https://github.com/docling-project/docling/blob/main/docs/reference/cli.md
6. Catalogue de modèles docling (presets VLM, MLX, granite_docling_v2, mineru2_pro) : https://github.com/docling-project/docling/blob/main/docs/usage/model_catalog.md
7. OCR docling (langues, ocrmac) : https://github.com/docling-project/docling/blob/main/docs/concepts/OCR.md · Apple : https://developer.apple.com/documentation/vision/vnrecognizetextrequest/supportedrecognitionlanguages() · liste fr-FR/nl-NL obtenue en local via `swift` sur macOS 27.2.1
8. markitdown (README, plugin OCR LLM, `--keep-data-uris`) : https://github.com/microsoft/markitdown · https://github.com/microsoft/markitdown/blob/main/packages/markitdown/src/markitdown/__main__.py
9. pandoc releases : https://github.com/jgm/pandoc/releases/tag/3.14
10. Manuel pandoc (formats d'entrée docx/pptx/xlsx, `--extract-media`) : https://github.com/jgm/pandoc/blob/main/MANUAL.txt
11. marker (README : licences, modes, OmniParseBench) : https://github.com/datalab-to/marker · https://github.com/datalab-to/omni_parse_bench
12. marker, provider Office via WeasyPrint : https://github.com/datalab-to/marker/blob/master/marker/providers/document.py
13. MinerU (README, tiers, Office, télémétrie, matériel) : https://github.com/opendatalab/MinerU · licence : https://github.com/opendatalab/MinerU/blob/master/LICENSE.md
14. MinerU2.5-Pro (Apache-2.0) : https://huggingface.co/opendatalab/MinerU2.5-Pro-2604-1.2B
15. PyMuPDF (AGPL, 4llm intégré, OCR, Office) : https://github.com/pymupdf/PyMuPDF
16. pymupdf-office (licence commerciale) : https://pypi.org/project/pymupdf-office/
17. pymupdf4llm (paquet vide) : https://github.com/pymupdf/pymupdf4llm
18. olmOCR (Apache-2.0, GPU, olmOCR-bench) : https://github.com/allenai/olmocr · https://github.com/allenai/olmocr/tree/main/olmocr/bench
19. Unstructured : https://github.com/Unstructured-IO/unstructured
20. Unstructured `partition_pdf` (extract_image_block_types, languages) : https://github.com/Unstructured-IO/unstructured/blob/main/unstructured/partition/pdf.py
21. Unstructured `elements_to_md` : https://github.com/Unstructured-IO/unstructured/blob/main/unstructured/staging/base.py
22. Mistral OCR 4.1 (via Perplexity, à revérifier) : https://docs.mistral.ai/models/ocr-4-1 · https://mistral.ai/news/ocr-4/ · https://docs.mistral.ai/studio/document-processing/basic-ocr · https://docs.mistral.ai/inference/pricing
23. OmniDocBench (leaderboard v1.6) : https://github.com/opendatalab/OmniDocBench
24. Chandra OCR 2 (poids openrail) : https://huggingface.co/datalab-to/chandra-ocr-2 · https://github.com/datalab-to/chandra
25. CLI docling, génération des images à l'export : https://github.com/docling-project/docling/blob/main/docling/cli/main.py
26. Sérialiseur Markdown docling-core (`include_picture_classification`, `caption_placement`) : https://github.com/docling-project/docling-core/blob/main/docling_core/transforms/serializer/markdown.py
27. https://github.com/docling-project/docling/blob/main/docling/pipeline/base_pipeline.py
28. https://github.com/docling-project/docling/blob/main/docling/pipeline/simple_pipeline.py
29. Enrichissements docling et options de description d'images : https://github.com/docling-project/docling/blob/main/docs/usage/enrichments.md · https://github.com/docling-project/docling/blob/main/docling/datamodel/pipeline_options.py
30. Backends Office docling (graphiques) : https://github.com/docling-project/docling/blob/main/docling/backend/mspowerpoint_backend.py · https://github.com/docling-project/docling/blob/main/docling/backend/msword_backend.py · https://github.com/docling-project/docling/blob/main/docling/backend/msexcel_backend.py
31. Sélection auto d'ocrmac sur darwin : https://github.com/docling-project/docling/blob/main/docling/models/stages/ocr/auto_ocr_model.py
32. Docling Technical Report : https://arxiv.org/html/2408.09869
