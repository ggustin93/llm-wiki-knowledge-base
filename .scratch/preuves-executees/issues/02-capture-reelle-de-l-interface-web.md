# 02 : Une capture réelle de l'interface web remplace la maquette

Status: ready-for-agent
Level: standard
Seams: vérification à l'œil de l'image ; `tests/run.sh --quartz site` (partie non hors ligne)
Blocked by: None (can start immediately)

**What to build:** l'image du README montre le wiki de l'exemple Atlas tel que l'interface web le sert, et ne contredit plus l'exemple. La maquette actuelle (`docs/assets/web-interface.png`) dit dans son résumé que le rapport demande un report, et dans ses points clés que la livraison passe au 15 septembre 2026 ; le dépôt ne contient pas de quoi la régénérer.

Contraintes : l'interface web se prépare par un téléchargement (Quartz) et la capture demande un navigateur. Ne pas lancer `scripts/setup.sh`. Le wiki à servir est celui de `docs/example/wiki/`, dans une base d'essai créée hors du dépôt par `scripts/new-kb.sh`.

- [ ] L'image du README est une capture d'une page de l'exemple Atlas (la page projet ou la page de synthèse du rapport), servie par `scripts/site.sh`.
- [ ] Ce que l'image affiche concorde avec l'exemple : livraison fixée au 31 août 2026 par le comité, 15 septembre demandé par Beta et écarté.
- [ ] La procédure pour refaire la capture est écrite à côté de l'exemple, en quelques lignes, avec la taille de fenêtre utilisée.
- [ ] La phrase du README qui disait « The image above is a mock-up » est corrigée en conséquence, et le texte alternatif de l'image décrit la capture.
- [ ] Les citations `[[raw/md/…]]` apparaissent comme liens morts dans l'interface : c'est voulu (`AGENTS.md`), et la légende ou le guide le dit si l'image en montre.
- [ ] Si une capture réelle n'est pas possible, l'image est retirée du README plutôt que laissée contradictoire, et le rapport dit pourquoi.
- [ ] Le hook `pre-commit` accepte les fichiers ajoutés.

## Comments

**2026-12-27.** Fait dans `0c1f1bf` : capture de la page projet de l'exemple Atlas, servie par `scripts/site.sh`, sans retouche. Le coordinateur a comparé l'image au texte de la page : 31 août 2026 fixé par le comité, 15 septembre demandé par Beta et écarté. Procédure dans `docs/example/web-interface.md`.
