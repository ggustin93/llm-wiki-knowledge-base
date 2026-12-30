# 01 : Figer le corpus EUR-Lex

Status: ready-for-agent
Level: standard
Seams: Archive EUR-Lex, manifeste de version et contrôle des paragraphes extraits
Blocked by: None (can start immediately)

**What to build:** Un lecteur peut retrouver chaque passage de l’extrait dans la [consolidation anglaise du 27 juillet 2026](https://eur-lex.europa.eu/eli/reg/2024/1689/2026-07-27/eng) et reproduire l’extraction hors ligne.

- [x] Conserver le HTML complet hors dépôt. Le manifeste indique l’URL, le CELEX 02024R1689-20260727, la date de collecte, la langue et l’empreinte SHA-256 de l’archive.
- [x] Extraire les articles 3, 6, 16, 26, 27 et l’annexe III. Pour chaque paragraphe ou point, fournir un identifiant stable et une correspondance vérifiable avec le texte EUR-Lex.
- [x] Vérifier sur les six unités que l’ordre, les listes imbriquées, les conditions, les exceptions et les renvois sont conservés. Distinguer une cible hors extrait d’un renvoi interne non résolu.
- [x] Une deuxième extraction de la même archive restitue les mêmes textes et identifiants. Le contrôle signale une unité manquante ou un identifiant dupliqué.
- [x] Livrer l’extrait et sa notice de périmètre aux rédacteurs des tâches et du lecteur. Aucune synthèse du wiki n’est encore produite.

## Comments

- 2026-12-30 — Niveau standard, sous-agent Sonnet, branche `ai-act-ux-01-corpus` (`9835917`), fusionnée dans `ai-act-ux` (`7ff5e45`). Relu par le coordinateur : 179 passages, aucun identifiant en double, chaque texte retrouvé dans l'archive par un contrôle indépendant de l'outil, `extraire.py --verifier` conforme, 13 suites hors ligne vertes. Archive hors dépôt, empreinte au manifeste. Une nouvelle collecte de la page donne une autre empreinte pour le même texte extrait : c'est l'archive elle-même qui se copie d'une machine à l'autre.
- 2026-12-30 — Décision de l'humain : tout le pilote passe en anglais, avant scellement. La version anglaise de la même consolidation remplace la française. Source : service Cellar de l'Office des publications (`http://publications.europa.eu/resource/celex/02024R1689-20260727`, `Accept: application/xhtml+xml`, `Accept-Language: eng`), parce qu'EUR-Lex oppose désormais un contrôle anti-robot aux requêtes automatiques. Deux téléchargements donnent la même empreinte. Essai avec l'extracteur en place : 179 passages, mêmes identifiants que la version française sauf cinq numéros insérés (`14a`, `14b`, `1a`, `1b`, `1c`). Restent la grammaire des renvois et l'interface, confiées à un sous-agent Opus, branche `ai-act-ux-anglais`.
- 2026-12-30 — Extrait anglais fusionné dans `ai-act-ux` (`28b8886`). Contrôle du coordinateur : 179 passages conformes à l'archive ; pour chaque passage, mêmes cibles et mêmes statuts de renvoi que dans l'extrait français, aux cinq identifiants renumérotés près ; aucun renvoi non résolu. La commande de téléchargement de la notice redonne l'empreinte du manifeste.
