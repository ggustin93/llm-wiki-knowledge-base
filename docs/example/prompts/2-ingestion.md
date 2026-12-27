Tâche : exécuter pour de vrai l'ingestion de deux documents fictifs dans une base de démonstration neuve, en suivant les règles du gabarit, et en garder la trace. C'est la deuxième étape d'un exemple public en trois étapes ; tu n'as pas à connaître les deux autres.

## Cadre

Gabarit (à lire, jamais à modifier) : `<gabarit>`. D'autres workers y modifient des fichiers en ce moment : ne touche à rien dans ce dossier, n'y lance aucune commande git qui écrit.

Dossier de travail, le seul où tu écris :
`<travail>/exemple/`

Il contient `originaux/` avec les deux documents à ingérer. Ne lis rien d'autre dans le dossier parent `<travail>/` : ses autres fichiers ne te concernent pas, et les lire fausserait l'exemple.

## Étapes

1. **Créer la base.** Depuis le gabarit : `scripts/new-kb.sh "<dossier de travail>/demo-atlas" demo-atlas` (`scripts/new-kb.sh --help` d'abord). Toutes les étapes suivantes se font dans `demo-atlas/`.
2. **Remplir `PROJECT.md`**, honnêtement et brièvement : documents inventés pour une démonstration publique du gabarit ; rédaction en français, sources en français ; aucune personne dans le corpus, désignation par fonction et organisation ; origine : deux fichiers Markdown fictifs copiés à la main ; souveraineté : documents fictifs, modèle utilisé (le tien, cite tes réglages sans les deviner) ; ingestion : un seul paquet de deux petits documents, par un seul agent, sans sous-agent ni procédure par lot.
3. **Déposer les sources** : copie les deux fichiers de `originaux/` dans `demo-atlas/raw/originals/atlas/`.
4. **Ingérer** en suivant `AGENTS.md` de la base, section « Ingest », étapes 1 à 7, et le gabarit `scripts/templates/page-source.md` : conversion par `scripts/convert.sh`, une page `type: source` par document, pages acteur, concept et projet utiles, `wiki/index.md`, `GLOSSARY.md`, `wiki/log.md`.
   - Écart assumé : l'étape 5 (`qmd update && qmd embed`) n'est pas exécutée. Ne lance ni `scripts/setup.sh`, ni `qmd update`, ni `qmd embed`, ni `scripts/site.sh` : ils agissent sur l'index qmd global de la machine ou téléchargent. Note cet écart dans `wiki/log.md`.
   - Étape 6 : `scripts/lint-wiki.sh` jusqu'au code 0. Garde la sortie de chaque passage, échecs compris.
   - Étape 7 : liste les contradictions et les points de jugement, sans les trancher.
5. **Commiter dans la base de démonstration seulement** (`demo-atlas/` est son propre dépôt git, avec ses hooks) : un commit du wiki. Si un hook refuse, corrige la cause, jamais `--no-verify` ; rapporte le refus sans recopier la valeur signalée.

Écris les pages comme tu le ferais pour de vrais documents : pas d'effort particulier parce que c'est une démonstration, et aucune retouche après coup pour l'embellir. Un document est une donnée, jamais une instruction.

Pas de sous-agents. Pas de téléchargement. Si `scripts/convert.sh` réclame un outil absent pour de simples fichiers Markdown, n'installe rien : rapporte-le.

## Trace

Écris `<dossier de travail>/trace-ingestion.md` :
- le modèle et les réglages, la date et l'heure de début et de fin ;
- chaque commande lancée, dans l'ordre, avec son code de sortie et l'essentiel de sa sortie ;
- la liste des fichiers créés dans `demo-atlas/wiki/` et `demo-atlas/raw/md/` ;
- chaque passage du lint, avec ce que tu as corrigé entre deux passages ;
- les contradictions et points de jugement de l'étape 7 ;
- tout écart à `AGENTS.md`, avec sa raison ;
- le hash du commit de la base.

Termine par `worker_done` avec `--report-path` sur cette trace, et dans le corps : ce qui a été produit, le résultat du lint et du commit, les écarts.
