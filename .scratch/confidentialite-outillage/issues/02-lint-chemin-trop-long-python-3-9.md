# 02 : Chemin trop long sous Python 3.9 : reproduire, puis fermer

Status: ready-for-agent
Level: sensitive
Seams: `tests/lint_wiki_test.sh`, lancé avec l'interpréteur Python 3.9 du système
Blocked by: None (can start immediately)

**What to build:** on sait si le lint complet peut réafficher une valeur fautive quand un chemin dépasse la longueur admise sous Python 3.9 sur macOS, et si oui ce cas est fermé. Le constat a été rapporté le 2026-12-26 pendant la relecture de sécurité, sans être revérifié depuis ; les hooks git masquaient bien ce cas, seul le lint complet était en cause.

Sur macOS, le Python du système est en 3.9 (`/usr/bin/python3`). La CI tourne aussi sur macOS.

- [ ] Un test construit, sous `tests/`, une citation ou un chemin de `sources:` trop long qui contient une valeur fautive fictive, lance le lint complet avec Python 3.9 et relit les deux sorties.
- [ ] Si la valeur apparaît : le test échoue d'abord, puis le lint la masque comme les autres chemins, et le test passe sous 3.9 et sous le Python courant.
- [ ] Si elle n'apparaît pas : le ticket se ferme sans changement de code, avec les commandes essayées et leurs sorties sous `## Comments`, et le test reste comme garde.
- [ ] Sans Python 3.9 sur la machine, le test se saute en le disant, sans passer pour réussi.
- [ ] Aucune sortie du rapport ne recopie la valeur fautive.
- [ ] `tests/run.sh` passe.
