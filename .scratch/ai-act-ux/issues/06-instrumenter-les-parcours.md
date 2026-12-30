# 06 : Instrumenter les deux parcours

Status: ready-for-agent
Level: complex
Seams: Sessions A et B, chronométrage, compteurs de ressources et export pour notation aveugle
Blocked by: 05

**What to build:** Le responsable reproduit une session de chaque parcours et obtient les observations nécessaires à la comparaison, sans exposer le parcours aux évaluateurs.

- [ ] Chronométrer chaque tâche de sa présentation à la remise de la conclusion et des références. Distinguer remise, abstention, abandon et dépassement du délai. Enregistrer le niveau de confiance déclaré.
- [ ] Compter les recherches, reformulations, passages consultés, retours aux sources, appels de modèles et encodages par tâche. Séparer préparation, consultation et mise à jour. Distinguer un zéro mesuré d’une donnée indisponible.
- [ ] Utiliser des identifiants de session opaques. Garder les traces locales à accès restreint, sans identité ni historique brut des requêtes dans le dépôt. Prévoir la durée de conservation et l’effacement.
- [ ] Exporter pour notation la tâche, la conclusion et les références normalisées, sans identifiant de lecteur, parcours, URL interne ni chronologie. Conserver séparément la correspondance nécessaire à l’analyse.
- [ ] Rejouer des scénarios fictifs avec réussite, abandon et délai dépassé. Vérifier les durées, les compteurs, l’absence de double comptage et l’absence de génération de réponse.

## Comments

- 2026-12-30 — Revue de code des tickets 01 à 03, à reprendre ici : le lecteur garde en mémoire les requêtes déjà faites jusqu'à l'arrêt du serveur. Une recherche identique faite plus tard est donc plus rapide et n'appelle pas qmd : remettre ce cache à zéro par session ou le préchauffer de la même façon pour tous, et ne compter un encodage que lorsque qmd est réellement appelé.
- 2026-12-30 — Reporté par décision de l'humain : étape ultérieure et souhaitable, après la livraison du prototype (spec, « Livraison en deux temps »). Quatre lecteurs au minimum au lieu de huit.
