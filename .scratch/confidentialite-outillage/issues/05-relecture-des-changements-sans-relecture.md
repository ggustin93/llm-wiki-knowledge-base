# 05 : Relecture indépendante des changements qui n'en ont pas eu

Status: ready-for-agent
Level: sensitive
Seams: aucun (lecture seule) ; `tests/run.sh` pour confirmer un constat
Blocked by: None (can start immediately)

**What to build:** les deux changements de code qui touchent la confidentialité et n'ont été relus par personne d'autre que leur auteur reçoivent une relecture indépendante, et chaque constat confirmé devient un ticket de cette spec.

1. Les trois derniers correctifs de l'interface web, déjà sur `main` : `c15e562..ef672e2` (Quartz ne lit que les pages Markdown du wiki ; aucun fichier du wiki n'est copié dans le site).
2. La seconde version du correctif de collision qmd (`scripts/setup.sh`, `tests/hooks_test.sh`), écrite le 2026-12-27 après une première relecture qui avait trouvé un état partiel : elle lit les deux collections avant toute écriture.

Règles : lecture seule, par un lecteur qui n'a pas écrit le code ; on lui donne le diff et le contexte, pas la conclusion attendue. Ne pas lancer `scripts/setup.sh`, ni `qmd update`, ni `qmd embed`.

- [ ] Chaque changement a un rapport : constats classés, avec fichier et ligne, un scénario concret, et ce qui a été lancé.
- [ ] Chaque constat est vérifié contre le code avant d'être retenu ; un constat écarté l'est avec sa raison.
- [ ] Pour la collision qmd, la relecture couvre au moins : l'échec d'une lecture avec `set -e`, un index illisible, une collection sans contexte, et la relance sur la même base.
- [ ] Les constats retenus sont ouverts comme tickets numérotés à la suite, avec leur `Level:` ; rien n'est corrigé dans ce ticket.
- [ ] S'il n'y a aucun constat sérieux, le rapport le dit et ce ticket se ferme.

## Comments

**2026-12-27, point 1 (`c15e562..ef672e2`).** Relu en lecture seule par un agent qui n'a pas écrit le code (`gpt-6.3-astra`). Aucune régression sérieuse dans le diff : l'émetteur `Assets` est bien retiré, au rechargement compris, et la construction s'arrête s'il est introuvable. Lancé : `tests/run.sh sanitize_html site` (2 sur 2), `tests/run.sh --quartz site` (1 sur 1), constructions réelles avant et après le changement dans un dossier temporaire. Cinq constats, relus par le coordinateur contre le code : un écart antérieur devient le ticket 06, les quatre autres le ticket 07.
