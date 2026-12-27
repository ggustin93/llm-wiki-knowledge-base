# 04 : L'agent vérifie la collection qmd avant de chercher

Status: ready-for-agent
Level: standard
Seams: aucun test automatique (règle pour l'agent) ; relecture avec `writing-for-agents`
Blocked by: None (can start immediately)

**What to build:** avant sa première recherche qmd dans une session, l'agent s'assure que la collection des sources de sa base indexe bien le dossier des conversions de cette base. En cas d'écart, il ne cherche pas et prévient l'humain. L'installation refuse déjà deux bases de même `KB_NAME`, mais un index modifié après coup (collection retirée puis recréée ailleurs, base déplacée) ferait lire à l'agent les documents d'une autre base, sans aucun signe.

Phrase proposée pendant le correctif de collision, à reprendre ou à améliorer : « Avant toute recherche qmd, vérifier avec `qmd collection show <KB_NAME>-sources` que `Path:` correspond au chemin absolu de `raw/md/` de cette base et, en cas d'écart, suspendre la recherche et prévenir l'humain. »

- [ ] La section « Query » d'`AGENTS.md` porte la règle, à l'étape où la recherche dans les sources commence, en une ou deux phrases.
- [ ] La règle dit quoi comparer, quoi faire en cas d'écart, et que le repli par `grep` dans `raw/md/` reste permis puisqu'il lit le bon dossier.
- [ ] Elle vaut aussi pour la collection du wiki si l'agent l'interroge.
- [ ] Le même dossier atteint par un autre chemin (casse, lien symbolique) n'est pas un écart, comme dans l'installation.
- [ ] La commande citée a été lancée en lecture seule sur une collection existante, et sa sortie correspond à ce que la règle décrit.
- [ ] `scripts/templates/` et le README ne contredisent pas la règle.
