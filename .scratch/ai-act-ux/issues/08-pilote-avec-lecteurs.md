# 08 : Réaliser le pilote UX

Status: ready-for-agent
Level: sensitive
Seams: Passation humaine, export restreint et double notation à l’aveugle
Blocked by: 07

**What to build:** Huit lecteurs métier utilisent les deux parcours selon le protocole figé. Deux évaluateurs notent indépendamment les réponses sans connaître le parcours.

- [ ] Avant la première séance, une personne à l’aise en anglais répond aux douze tâches depuis le texte, sans voir le corrigé, le wiki ni les réponses des modèles, puis compare avec le corrigé. Appliquer la règle des tâches fautives de la spec. Ajouter à `sceller.py` un second scellement qui conserve le premier et porte son empreinte. De préférence, cette personne n’est pas l’un des deux évaluateurs ; sinon, elle note séparément, sans connaître le parcours, et une troisième personne tranche les désaccords.
- [ ] Le lancement d’une séance exige que `sceller.py verifier --exiger-humain` passe.
- [ ] Avant les séances, vérifier les empreintes des tâches et du corrigé. Informer les lecteurs des mesures, de leur usage et de la conservation des données. Recueillir leur accord avant toute collecte.
- [ ] Appliquer l’entraînement distinct et le plan équilibré. Viser 48 observations, six par lecteur, sans répétition individuelle. Consigner les écarts, interruptions et données manquantes sans inventer de résultats.
- [ ] Faire noter indépendamment les conclusions et les références normalisées par deux évaluateurs. Conserver les deux verdicts, les désaccords et leur résolution avant de rattacher les parcours.
- [ ] Contrôler les effectifs par tâche et par parcours. Garder hors dépôt les données individuelles, les réponses brutes et les tables de correspondance. Transmettre à l’analyse uniquement les données nécessaires sous accès restreint.
- [ ] Sans participants, conserver le bilan fonctionnel du ticket 07 et laisser le pilote humain ouvert. Des simulations ne valent pas une passation.

## Comments

- 2026-12-30 — Reporté par décision de l'humain : étape ultérieure et souhaitable, après la livraison du prototype (spec, « Livraison en deux temps »). Quatre lecteurs au minimum au lieu de huit.
