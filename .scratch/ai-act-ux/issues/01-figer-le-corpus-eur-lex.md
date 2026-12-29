# 01 : Figer le corpus EUR-Lex

Status: ready-for-agent
Level: standard
Seams: Archive EUR-Lex, manifeste de version et contrôle des paragraphes extraits
Blocked by: None (can start immediately)

**What to build:** Un lecteur peut retrouver chaque passage de l’extrait dans la [consolidation française du 27 juillet 2026](https://eur-lex.europa.eu/eli/reg/2024/1689/2026-07-27/fra) et reproduire l’extraction hors ligne.

- [ ] Conserver le HTML complet hors dépôt. Le manifeste indique l’URL, le CELEX 02024R1689-20260727, la date de collecte, la langue et l’empreinte SHA-256 de l’archive.
- [ ] Extraire les articles 3, 6, 16, 26, 27 et l’annexe III. Pour chaque paragraphe ou point, fournir un identifiant stable et une correspondance vérifiable avec le texte EUR-Lex.
- [ ] Vérifier sur les six unités que l’ordre, les listes imbriquées, les conditions, les exceptions et les renvois sont conservés. Distinguer une cible hors extrait d’un renvoi interne non résolu.
- [ ] Une deuxième extraction de la même archive restitue les mêmes textes et identifiants. Le contrôle signale une unité manquante ou un identifiant dupliqué.
- [ ] Livrer l’extrait et sa notice de périmètre aux rédacteurs des tâches et du lecteur. Aucune synthèse du wiki n’est encore produite.
