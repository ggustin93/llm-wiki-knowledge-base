# 07 : Interface web : deux tests qui prouvent trop peu, deux phrases inexactes

Status: ready-for-agent
Level: standard
Seams: suites `sanitize_html` et `site` de `tests/run.sh`
Blocked by: None (can start immediately)

**What to build:** les tests de l'interface web échouent quand la protection qu'ils nomment est cassée, et les textes disent ce que le code fait. Quatre constats de la relecture du ticket 05 ; aucun n'est un défaut du code livré.

- [ ] `tests/sanitize_html_test.sh`, « s'arrête si cet émetteur est introuvable » : le test cherche des chaînes dans `quartz.ts` et passe encore si le `||` de la condition (`scripts/quartz_ts.py`, vers la ligne 104) devient `&&`. Il exécute la garde générée sur une liste sans `Assets` et sur une valeur absente, et attend une erreur.
- [ ] `tests/site_test.sh`, contrôles écrits `! grep -rqF …` : une erreur de lecture (code 2) y vaut une absence. Seul le code 1 de `grep` est accepté.
- [ ] `AGENTS.md`, « Un commentaire HTML n'est pas rendu » : un commentaire qui contient `<`, `>` ou `--` s'affiche en code et entre dans l'index de recherche du site. La phrase le dit.
- [ ] `AGENTS.md` et `README.md` disent que le lint ne lit pas les fichiers du wiki autres que les pages : le contrôle des données personnelles les lit, images exceptées. Les deux phrases sont corrigées.
- [ ] `tests/run.sh` passe ; `tests/run.sh --quartz site` est lancé une fois.
