# 01 : L'exemple Atlas est relu par les tests

Status: ready-for-agent
Level: standard
Seams: `tests/run.sh` (suite hors ligne ; antécédent : `tests/lint_wiki_test.sh`)
Blocked by: None (can start immediately)

**What to build:** un changement du lint, du gabarit de page ou de l'exemple lui-même qui rend `docs/example/` faux fait échouer la suite hors ligne, en local et en CI. Aujourd'hui les quatre commandes de revérification du guide ne sont lancées par personne.

- [ ] La suite hors ligne lance le lint sur le wiki et les conversions de l'exemple et attend le code 0 sur neuf pages.
- [ ] Elle lance le contrôle des données personnelles sur tout le dossier de l'exemple et attend le code 0.
- [ ] Elle compare l'empreinte SHA-256 du fichier des questions scellées à celle consignée dans la note de leur auteur.
- [ ] Elle vérifie que chaque lien relatif du guide en anglais désigne un fichier présent.
- [ ] Le test échoue si l'on retire une section obligatoire d'une page de synthèse de l'exemple, ou si l'on modifie une question (vérifié une fois, puis annulé).
- [ ] Dans une base créée par `scripts/new-kb.sh`, qui reçoit `tests/` mais pas `docs/example/`, le test se saute en le disant, sans échouer.
- [ ] `tests/run.sh` passe, ShellCheck et Ruff de la CI aussi.
- [ ] Le guide de l'exemple dit que ces contrôles tournent en CI.

## Comments

**2026-12-27.** Fait dans `65ba338` : `tests/atlas_test.sh`. Le coordinateur a relancé la suite sur quatre copies : verte sur l'exemple intact, en échec avec une section retirée, une question modifiée et un lien cassé. Le saut dans une base neuve a été vérifié par l'auteur du test. Reste à voir : la CI distante, après le push.
