# 06 : Un dossier lié sous `wiki/` est publié sans passer par le lint

Status: ready-for-agent
Level: sensitive
Seams: `tests/lint_wiki_test.sh`
Blocked by: None (can start immediately)

**What to build:** un lien symbolique vers un dossier, placé sous `wiki/`, ne fait plus passer un wiki pour sain. Aujourd'hui Quartz suit ce lien et publie les notes du dossier dans le site local et son index de recherche, alors que le lint n'y descend pas : il ne les compte pas et sort avec le code 0. Le contrôle `donnee-perso` ne les lit pas non plus. Le filtre HTML s'applique à ces pages ; le risque est de publier localement un document hors périmètre, sans aucun contrôle.

Constat de la relecture du ticket 05, antérieur aux correctifs relus. La partie lint est revérifiée par le coordinateur le 2026-12-27 : une note fautive dans un dossier lié donne le code 0, la même note dans un dossier ordinaire donne cinq problèmes et le code 1. La publication par Quartz 5.4.2 a été constatée par le relecteur sur un build réel. Il faut un lien sur le disque : le texte d'une page ne peut pas en créer un.

Solution recommandée : le lint refuse tout lien symbolique sous `wiki/`, dossier ou fichier. Le wiki n'en a pas l'usage, et suivre les liens ouvrirait la question des boucles et des dossiers hors de la base.

- [ ] Un test place sous un wiki factice un dossier lié qui contient une page fautive et attend le code 1 ; il échoue sur le code actuel.
- [ ] Un fichier lié est traité de la même façon, `--donnees-perso` compris.
- [ ] Le message nomme le lien sous le wiki, masqué comme les autres chemins, et jamais sa cible.
- [ ] Un lien cassé ne fait pas planter le lint.
- [ ] Le dossier `wiki/` lui-même atteint par un lien reste accepté : l'interface web y accède ainsi.
- [ ] `AGENTS.md`, section « Lint », dit la nouvelle règle.
- [ ] `tests/run.sh` passe, Ruff et ShellCheck de la CI aussi.

## Comments

**2026-12-27.** Fait dans `2685c13`, relu par le coordinateur : nouvelle catégorie `lien-symbolique`, aussi avec `--donnees-perso`. Dans les hooks, seuls les liens sous `wiki/` sont refusés. Les 11 suites hors ligne passent ; `new_kb` a d'abord échoué sur un contrôle de durée pendant une veille de la machine, puis est passée une fois relancée seule, sans veille.

**2026-12-27, complément.** La relecture de sécurité faite au push a trouvé deux défauts, reproduits puis corrigés. Dans l'arbre des hooks, `wiki` versionné lui-même comme lien, ou un dossier `Wiki/`, échappait au refus. Pour un lien hors de `wiki/` dont la cible manque ou est un dossier, ni son nom ni le texte de sa cible, que git versionne, n'étaient vérifiés ; ce second défaut était antérieur au ticket. Quatre contrôles de `tests/hooks_test.sh` échouaient avant le correctif.
