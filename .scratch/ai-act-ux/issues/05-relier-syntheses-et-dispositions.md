# 05 : Relier synthèses et dispositions

Status: ready-for-agent
Level: complex
Seams: Parcours B au navigateur, liens de citation dans les deux sens et comparaison avec A
Blocked by: 03, 04

**What to build:** Dans le parcours B, le lecteur part d’un passage pour découvrir les synthèses qui le citent, vérifie une autre disposition depuis la synthèse, puis retrouve ses résultats.

- [x] Ajouter au lecteur de référence les synthèses par rôle et par sujet. Afficher la même version et les mêmes limites documentaires dans A et B.
- [x] Chaque citation précise ouvre le bon paragraphe. Depuis ce paragraphe, afficher une seule fois chaque synthèse qui le cite et atteindre la citation correspondante. Une référence globale ne crée pas de lien vers un paragraphe particulier.
- [x] Vérifier le parcours complet au clavier et sur écran étroit, y compris le retour à la même recherche, le focus, les passages sans synthèse et les numéros de paragraphes identiques dans des articles différents.
- [x] Sur les mêmes requêtes de développement, A et B rendent les mêmes passages dans le même ordre. A ne donne aucun accès aux synthèses. Aucune réponse n’est générée à la consultation.

## Comments

- 2026-12-30 — Revue de code des tickets 01 à 03, à reprendre ici : le parcours B réutilise la classe `Recherche` du lecteur et sa collection limitée aux passages, sans y ajouter les synthèses, pour que A et B rendent les mêmes passages dans le même ordre ; le seuil de similarité, s'il est gardé, est le même dans les deux parcours.
- 2026-12-30 — Parcours B écrit par un sous-agent Opus 5.6, branche `ai-act-ux-05-parcours-b`, sans accès au jeu de test. `serve.py --base <base>` l'ouvre ; sans cette option, les pages de A sont identiques octet pour octet à celles d'avant sur 15 adresses comparées. Choix : une synthèse est une page de `wiki/roles/` ou `wiki/topics/` ; la page des limites s'ouvre aussi, sans figurer sous les passages ; un lien vers `wiki/sources/` ouvre l'unité, que le lecteur affiche en entier ; une unité citée en entier est signalée sous son titre seulement. Vérifié par le sous-agent : 16 suites vertes et `ruff` sans remarque ; avec le vrai qmd et la base d'essai, même classement dans A et B sur 12 requêtes de développement, 312 citations et aucun lien mort dans les 18 pages de B, index global et base inchangés ; dans Chromium sans interface, à 1280 et 375 px de large, un parcours fait au clavier (recherche, passage, synthèse, autre disposition, retour au même résultat et au même focus) et un passage sans synthèse. Les suites ont tourné sans l'archive EUR-Lex, dont le dossier contient aussi le jeu de test : la comparaison de l'extrait à sa source a donc été sautée. Non vérifié : Safari, Firefox, téléphone, lecteur d'écran ; la fidélité des synthèses au texte ; relecture par le coordinateur ou une personne.
- 2026-12-30 — Ajouts demandés par l'humain, hors du ticket : l'interface d'Atlas à trois vues affiche aussi l'extrait et ses synthèses (`docs/atlas-search/serve.py --ai-act`), et le wiki de la base d'essai est copié dans `docs/ai-act-ux/base/` pour que la démo se lance depuis un clone. Ce sont des démonstrations : la comparaison entre A et B garde le lecteur de `docs/ai-act-ux/lecteur/`.
