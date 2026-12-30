# 05 : Relier synthèses et dispositions

Status: ready-for-agent
Level: complex
Seams: Parcours B au navigateur, liens de citation dans les deux sens et comparaison avec A
Blocked by: 03, 04

**What to build:** Dans le parcours B, le lecteur part d’un passage pour découvrir les synthèses qui le citent, vérifie une autre disposition depuis la synthèse, puis retrouve ses résultats.

- [ ] Ajouter au lecteur de référence les synthèses par rôle et par sujet. Afficher la même version et les mêmes limites documentaires dans A et B.
- [ ] Chaque citation précise ouvre le bon paragraphe. Depuis ce paragraphe, afficher une seule fois chaque synthèse qui le cite et atteindre la citation correspondante. Une référence globale ne crée pas de lien vers un paragraphe particulier.
- [ ] Vérifier le parcours complet au clavier et sur écran étroit, y compris le retour à la même recherche, le focus, les passages sans synthèse et les numéros de paragraphes identiques dans des articles différents.
- [ ] Sur les mêmes requêtes de développement, A et B rendent les mêmes passages dans le même ordre. A ne donne aucun accès aux synthèses. Aucune réponse n’est générée à la consultation.

## Comments

- 2026-12-30 — Revue de code des tickets 01 à 03, à reprendre ici : le parcours B réutilise la classe `Recherche` du lecteur et sa collection limitée aux passages, sans y ajouter les synthèses, pour que A et B rendent les mêmes passages dans le même ordre ; le seuil de similarité, s'il est gardé, est le même dans les deux parcours.
