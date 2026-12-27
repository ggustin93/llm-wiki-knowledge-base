# 03 : Ce que change une règle de la consigne de synthèse

Status: ready-for-agent
Level: standard
Seams: artefacts publiés relus par la suite du ticket 01 (lint, données personnelles, liens)
Blocked by: 01

**What to build:** un lecteur voit, sur un document fictif, les pages de synthèse qu'un même modèle écrit avec et sans le contrôle final des sigles et des définitions (entré en v6 de `scripts/templates/consigne-synthese.md`, après six ajouts sans appui dans la source relevés en relecture). Aujourd'hui le journal des versions dit pourquoi la règle existe ; rien ne montre son effet.

Protocole, à fixer par écrit avant la première exécution :

- un document fictif court, sans personne, qui contient un sigle inventé que la source ne développe jamais et un terme qu'elle emploie sans le définir ;
- deux conditions : la consigne en vigueur, et la même sans le contrôle final des sigles et des définitions ; rien d'autre ne change ;
- même modèle, mêmes réglages, un sous-agent neuf par exécution, le même nombre d'exécutions par condition, fixé d'avance (cinq par défaut) ;
- pour chaque page : le sigle est-il développé sans appui, le terme est-il défini sans appui (le constat « F2 » de la grille de relecture), et les tokens d'entrée et de sortie.

- [ ] Le protocole est écrit et daté avant la première exécution, et publié avec les résultats.
- [ ] Les dix pages produites sont publiées telles qu'écrites, avec la consigne exacte de chaque condition.
- [ ] Un tableau donne, par condition, le nombre de pages avec un ajout sans appui et les tokens ; aucun pourcentage n'est tiré de cinq exécutions.
- [ ] Le guide, en anglais, dit ce que l'essai montre et ce qu'il ne montre pas : un document, un modèle, un petit nombre d'exécutions, un critère relevé par un seul lecteur.
- [ ] Si les deux conditions ne diffèrent pas, le résultat est publié tel quel.
- [ ] Les artefacts passent le lint qui leur convient, le contrôle des données personnelles et le hook `pre-commit`.
- [ ] Le README y renvoie en une phrase, là où il parle des consignes d'agent.
