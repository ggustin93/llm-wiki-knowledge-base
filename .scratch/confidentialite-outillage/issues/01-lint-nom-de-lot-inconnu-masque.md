# 01 : Le lint ne réaffiche plus le nom d'un lot inconnu

Status: ready-for-agent
Level: sensitive
Seams: `tests/lint_wiki_test.sh`
Blocked by: None (can start immediately)

**What to build:** `scripts/lint-wiki.sh --lot <nom>` avec un lot qui ne correspond à aucune conversion s'arrête toujours avec le code 2, mais son message ne recopie plus le nom reçu. Aujourd'hui il l'écrit en clair sur la sortie d'erreur (« lot sans aucune conversion sous … : <nom> »), alors qu'un nom de lot est un nom de dossier du corpus et peut contenir le nom d'une personne.

- [ ] Un test donne au lint un lot inconnu dont le nom contient une valeur fautive fictive et vérifie qu'elle n'apparaît ni sur la sortie standard ni sur la sortie d'erreur ; il échoue sur le code actuel.
- [ ] Le message dit toujours qu'un lot passé à `--lot` ne correspond à aucune conversion, et lequel par son rang parmi les `--lot` reçus.
- [ ] Le dossier des conversions n'est réaffiché que s'il passe déjà par le masquage des chemins.
- [ ] Le code de sortie reste 2, et un lot mal écrit ne passe toujours pas pour sain.
- [ ] Les autres messages d'erreur du lint qui recopient un argument sont relus ; ceux qui recopient une valeur sont corrigés de la même façon ou listés dans le rapport.
- [ ] `AGENTS.md`, section « Lint », reste exact.
- [ ] `tests/run.sh` passe, Ruff et ShellCheck de la CI aussi.

## Comments

**2026-12-27.** Fait dans `d112db5`, relu par le coordinateur. Le message donne le rang du `--lot` fautif et masque sa valeur. Les autres messages qui recopiaient un argument sont masqués aussi : dossier du wiki introuvable, dossier des conversions absent, liste des noms absente, racine des chemins dans les problèmes. Les nouveaux tests échouaient sur l'ancien code (5 échecs) et passent sous Python 3.9.6.
