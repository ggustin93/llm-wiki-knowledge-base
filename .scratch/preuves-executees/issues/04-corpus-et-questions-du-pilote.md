# 04 : Corpus fictif élargi et questions scellées du pilote

Status: ready-for-agent
Level: standard
Seams: artefacts publiés relus par la suite du ticket 01 ; `scripts/convert.sh` et `scripts/lint-wiki.sh` sur la base d'essai
Blocked by: 01

**What to build:** une base d'essai fictive assez large pour que le parcours « wiki d'abord » et la recherche directe puissent différer, avec ses questions et leur corrigé scellés avant toute page de wiki. L'exemple Atlas ne suffit pas : deux documents de moins de 600 mots, que leur résumé reprend presque en entier.

Corpus : huit à douze documents inventés, en français et en néerlandais, dont au moins un PDF (pour exercer docling), un tableau, un e-mail et une personne fictive (pour exercer le masquage, la liste des noms connus et la désignation par initiales). Un même fait y change d'un document à l'autre au moins deux fois. Assez de détails pour qu'un résumé de trois à huit points clés en laisse de côté.

Questions : 12 à 16 par langue, écrites depuis les documents d'origine par un agent qui n'a pas lu le wiki. Le nombre de questions sans réponse est fixé d'avance ; quelques questions sont posées dans l'autre langue que celle de la source. Pour chaque question à réponse : le document, l'endroit et le passage mot pour mot.

- [ ] Le corpus existe, sous un dossier qui ne s'appelle pas `raw/`, sans donnée réelle : organisations et personnes inventées, aucune adresse ni numéro réel.
- [ ] La conversion par `scripts/convert.sh` passe sur une base d'essai créée hors du dépôt par `scripts/new-kb.sh` ; le PDF est converti par docling, et ce qui n'a pas pu l'être est dit.
- [ ] L'ingestion suit `AGENTS.md`, par un agent neuf qui n'a pas reçu les questions ; le lint sort à 0 ; les consignes et la trace sont gardées.
- [ ] Les questions et le corrigé portent leur date et leur empreinte SHA-256, consignées avant l'ingestion.
- [ ] La personne fictive n'apparaît dans le wiki que sous sa forme (initiales, rôle, organisation) ; aucun annuaire ni liste de noms n'est publié.
- [ ] La métrique principale du pilote et le nombre de questions sans réponse sont écrits dans le protocole avant le ticket 05.
- [ ] Aucune commande n'a touché l'index qmd global de la machine.
