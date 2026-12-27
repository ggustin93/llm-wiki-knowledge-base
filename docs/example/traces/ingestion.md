# Trace d’ingestion de la base demo-atlas

- Réglage transmis par Orca `model=gpt-6.3-astra`. Aucun autre réglage communiqué. Un seul agent, sans sous-agent.
- Début le 27 décembre 2026 à 00:04:22 CET, soit le 26 décembre à 23:04:22 UTC, premier relevé de l’horloge.
- Interruption de connexion après l’écriture des synthèses. Reprise le 27 décembre à 09:05:55 CET. La durée calendaire inclut cette interruption.
- Fin des vérifications Git le 27 décembre à 09:07:19 CET. Clôture de la trace le 2026-12-27 08:08:22 UTC selon l’horloge de session.
- Commit d’ingestion sur la branche locale `main` de `demo-atlas/` — `f115194262b00dc918e137c5f691b02bbbf4e21a`. Le script de création avait déjà créé le commit initial `24ac0b98fe50b7f8ed8803dd2e53561fc2e6d5ba`.
- Lint complet réussi dès le premier passage, code 0 sur 9 pages. Aucune correction, aucun second passage. Hook de commit accepté sans dérogation. Aucun push.

## Fichiers dans demo-atlas

Les deux pages de navigation proviennent de la création de la base. L’ingestion les a mises à jour et a créé sept autres pages.

- `wiki/acteurs/alpha.md`
- `wiki/acteurs/beta.md`
- `wiki/concepts/controle-qualite.md`
- `wiki/concepts/remises.md`
- `wiki/index.md`
- `wiki/log.md`
- `wiki/projets/atlas.md`
- `wiki/sources/atlas/atlas-comite-2026-04-23.md`
- `wiki/sources/atlas/atlas-rapport-t1-2026.md`

Le script de création a initialisé la liste des noms. La conversion a produit les trois autres fichiers. Tous restent hors Git.

- `raw/md/atlas/atlas-comite-2026-04-23.md`
- `raw/md/atlas/atlas-rapport-t1-2026.md`
- `raw/md/inventaire.txt`
- `raw/md/noms-connus.txt`

Le commit comprend également `PROJECT.md` et le nouveau `GLOSSARY.md` à la racine de la base.

## Contradictions et points de jugement

Aucune contradiction non résolue identifiée dans les deux documents. Le [rapport du premier trimestre, § 5](demo-atlas/raw/md/atlas/atlas-rapport-t1-2026.md) maintient l’échéance du 30 juin 2026 en attendant la décision et demande le 15 septembre 2026. Le [compte rendu du 23 avril, § 3](demo-atlas/raw/md/atlas/atlas-comite-2026-04-23.md) écarte explicitement la proposition et remplace l’échéance initiale par le 31 août 2026 dès la séance. Les deux sources concordent sur 30 000 plans et 210 000 EUR.

- Le comité distingue les remises pour vérification du 29 mai et du 31 juillet de la livraison complète. La fin de traitement des ouvrages courants en mars et leur remise prévue en mai décrivent des opérations distinctes (rapport, § 1 et compte rendu, § 4).
- Point à apprécier si un suivi de l’exécution est attendu — les deux documents ne permettent pas de confirmer la tenue des remises, la clôture des corrections ni le respect du délai final. Le compte rendu, § 5, annonce une séance le 18 juin. Aucun résultat de cette séance ne figure dans le corpus. Aucun arbitrage entre les dates ni constat de réalisation ajouté.

## Périmètre et écarts

L’étape 5 de « Ingest » a été omise sur consigne pour préserver l’index qmd global. L’écart figure dans [le journal](demo-atlas/wiki/log.md). Aucun lancement de `scripts/setup.sh`, de `qmd update`, de `qmd embed` ni de `scripts/site.sh`. Aucun téléchargement. Les deux petits Markdown ont été traités ensemble par le même agent selon la procédure simple prévue dans `PROJECT.md`, sans procédure par lot. Aucun autre écart relevé.

## Commandes et opérations dans l’ordre

Les blocs reproduisent les commandes shell envoyées, avec le code de sortie de chaque invocation. Les lectures longues sont résumées. Les éditions directes par l’outil `apply_patch` sont indiquées séparément, sans code de sortie shell. Les premières opérations ont été relevées à partir des retours conservés dans la conversation après la coupure. La trace elle-même est enregistrée par édition directe après la dernière commande, avant la notification de clôture Orca.

### Depuis le gabarit en lecture seule

**1. Code 0**

```sh
cat PROJECT.md
```

Modèle vierge lu avant toute source.

**2. Code 0**

```sh
scripts/new-kb.sh --help
```

Usage confirmé pour la création à partir d’un dossier et d’un nom.

**3. Code 0**

```sh
cat ~/.agents/skills/orca-cli/SKILL.md
```

Mode de sélection de l’exécutable Orca et du guide local.

**4. Code 0**

```sh
cat scripts/new-kb.sh
```

Vérification de la copie des fichiers suivis, de l’initialisation et de l’activation des hooks.

**5. Code 0**

```sh
scripts/new-kb.sh "<travail>/exemple/demo-atlas" demo-atlas
```

Base « demo-atlas » créée. Le script propose ensuite de renseigner le contexte, de lancer la configuration et de déposer les sources. Configuration volontairement omise.

### Depuis demo-atlas

**6. Code 0**

```sh
cat PROJECT.md && date '+%Y-%m-%d %H:%M:%S %Z' && printf '%s\n' "${ORCA_CLI_COMMAND:-orca}" && git rev-parse --show-toplevel HEAD && git config core.hooksPath
```

Modèle vierge. 2026-12-27 00:04:43 CET. CLI dans /Applications/Orca.app/Contents/Resources/bin/orca. Dépôt autonome demo-atlas au commit 24ac0b98fe50b7f8ed8803dd2e53561fc2e6d5ba, hooks dans scripts/hooks.

**7. Code 0**

```sh
cat > PROJECT.md <<'CONTEXTE'
# Démonstration Atlas

## Client et mission

Deux documents inventés pour une démonstration publique du gabarit servent à construire un wiki vérifiable.

## Langues

Les sources et le wiki sont en français.

## Confidentialité

Le corpus ne contient aucune personne. La désignation prévue est la fonction et l’organisation.

## Origine des sources

Deux fichiers Markdown fictifs copiés à la main dans `raw/originals/atlas/`.

## Souveraineté

Seuls les documents fictifs de cette démonstration sont concernés. Réglage communiqué par Orca pour cette exécution : `model=gpt-6.3-astra`.

## Ingestion

Un seul agent traite les deux petits documents en un paquet selon la section « Ingest » d’`AGENTS.md`, sans sous-agent ni procédure par lot. L’index global qmd reste inchangé.
CONTEXTE
```

Aucune sortie. Contexte écrit avant le dépôt des sources.

**8. Code 0**

```sh
cat PROJECT.md && sed -n '1,/^### Ingestion par lot/p' AGENTS.md && cat scripts/templates/page-source.md wiki/index.md wiki/log.md docs/agents/domain.md && ls -la ../originaux
```

Contexte relu, règles d’ingestion et six rubriques du gabarit identifiées. Index et journal vierges. Deux Markdown de 3 432 et 3 338 octets.

**9. Code 0**

```sh
grep -nE 'uvx|uv |curl|wget|mktemp|qmd|\.md\b|command -v|pip |docling|python3' scripts/convert.sh
```

La branche md|txt emploie cat. Le dossier temporaire dépend de TMPDIR.

**10. Code 0**

```sh
mkdir -p raw/originals/atlas && cp ../originaux/*.md raw/originals/atlas/ && for f in ../originaux/*.md; do cmp "$f" "raw/originals/atlas/${f##*/}" || exit 1; done
```

Aucune sortie. Les deux copies sont identiques aux originaux.

**11. Code 0**

```sh
TMPDIR="$PWD" UV_OFFLINE=1 scripts/convert.sh
```

Deux conversions réussies.

```text
converti : atlas/atlas-comite-2026-04-23.md
converti : atlas/atlas-rapport-t1-2026.md
```

**12. Code 0**

```sh
find raw/md -type f | sort && cat raw/md/inventaire.txt raw/md/atlas/*.md && find raw/md -name images.json -exec cat {} \;
```

Quatre fichiers sous raw/md/. Lecture intégrale des deux conversions. Inventaire vide, aucun images.json, aucune image à redessiner. Le rapport contient une demande de report et le compte rendu une décision.

**13. Code 0**

```sh
/Applications/Orca.app/Contents/Resources/bin/orca skills get orca-cli
```

Guide local consulté pour la transmission finale au coordinateur.

**14. Édition directe réussie**

Synthèses rédigées en six sections. Leur présence et leur contenu sont vérifiés après la reprise.

- `wiki/sources/atlas/atlas-rapport-t1-2026.md`
- `wiki/sources/atlas/atlas-comite-2026-04-23.md`

### Reprise dans demo-atlas après la coupure

**15. Code 0**

```sh
cat PROJECT.md && date '+%Y-%m-%d %H:%M:%S %Z' && git status --short && find wiki raw/md -type f | sort && cat wiki/sources/atlas/*.md
```

À 09:06:01 CET, le contexte et les deux synthèses sont déjà sur disque. Le wiki contient aussi les deux modèles de navigation. Les quatre fichiers de conversion sont présents.

**16. Édition directe réussie**

Création de la page projet, des deux pages acteur et des deux pages concept.

- `wiki/projets/atlas.md`
- `wiki/acteurs/alpha.md`
- `wiki/acteurs/beta.md`
- `wiki/concepts/controle-qualite.md`
- `wiki/concepts/remises.md`

**17. Édition directe réussie**

Création du glossaire, mise à jour de l’index et du journal avec l’écart qmd.

- `wiki/index.md`
- `GLOSSARY.md`
- `wiki/log.md`

**18. Code 0**

```sh
TMPDIR="$PWD" scripts/lint-wiki.sh
```

Sortie intégrale du lint, sans correction ultérieure.

```text
wiki sain : 9 page(s) vérifiée(s), aucun problème
```

**19. Code 0**

```sh
git add -- PROJECT.md GLOSSARY.md wiki/ && git diff --cached --check && git diff --cached --stat && git status --short && find wiki raw/md -type f | sort && wc -c raw/md/{inventaire,noms-connus}.txt && git ls-files -- raw/ && cat wiki/projets/atlas.md wiki/index.md wiki/log.md
```

Contrôle du diff sans anomalie. 11 fichiers indexés, 204 insertions et 24 suppressions. Aucun fichier de raw/ suivi. Inventaire et liste des noms à zéro octet. La liste des fichiers figure ci-dessus.

**20. Code 0**

```sh
TMPDIR="$PWD" git commit -m 'Ingérer le rapport trimestriel et le compte rendu du comité Atlas'
```

Aucun refus du hook. Sortie intégrale du commit et de son contrôle des données personnelles.

```text
wiki sain : 22 page(s) vérifiée(s), aucun problème
[main f115194] Ingérer le rapport trimestriel et le compte rendu du comité Atlas
 11 files changed, 204 insertions(+), 24 deletions(-)
 create mode 100644 GLOSSARY.md
 create mode 100644 wiki/acteurs/alpha.md
 create mode 100644 wiki/acteurs/beta.md
 create mode 100644 wiki/concepts/controle-qualite.md
 create mode 100644 wiki/concepts/remises.md
 create mode 100644 wiki/projets/atlas.md
 create mode 100644 wiki/sources/atlas/atlas-comite-2026-04-23.md
 create mode 100644 wiki/sources/atlas/atlas-rapport-t1-2026.md
```

**21. Code 0**

```sh
git rev-parse HEAD && git log -2 --format='%H %cI %s' && git status --short && git ls-files -- raw/ && for f in ../originaux/*.md; do cmp "$f" "raw/originals/atlas/${f##*/}" || exit 1; done && date '+%Y-%m-%d %H:%M:%S %Z'
```

État Git propre et aucun fichier suivi sous raw/. Les deux comparaisons des originaux réussissent.

```text
f115194262b00dc918e137c5f691b02bbbf4e21a
f115194262b00dc918e137c5f691b02bbbf4e21a 2026-12-27T09:07:18+01:00 Ingérer le rapport trimestriel et le compte rendu du comité Atlas
24ac0b98fe50b7f8ed8803dd2e53561fc2e6d5ba 2026-12-27T00:04:38+01:00 Nouvelle base de connaissances : demo-atlas
2026-12-27 09:07:19 CET
```

**22. Code 0**

```sh
cat scripts/hooks/pre-commit
```

Le hook lit l’arbre indexé et vérifie les chemins interdits avant le contrôle des données personnelles.

**23. Code 0**

```sh
grep -nE 'verifier|lint-wiki|donnees-perso|chemin|cat-file' scripts/hooks/commun.sh
```

Le hook utilise lint_wiki.py en mode --donnees-perso. Le nombre 22 affiché pendant le commit porte sur ce contrôle et ne correspond pas au nombre de pages du wiki.

**24. Code 0**

```sh
test -s ../trace-ingestion.md && grep -F "$(git rev-parse HEAD)" ../trace-ingestion.md && grep -F 'wiki sain' ../trace-ingestion.md && git status --short
```

La trace existe et contient le hash vérifié ainsi que les deux sorties de contrôle. L’état Git reste propre.
