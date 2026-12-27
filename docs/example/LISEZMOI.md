# Atlas — Corpus fictif et questions scellées

Le dossier `originaux/` contient deux documents de projet inventés en français. **Seuls ces deux fichiers sont destinés à l’ingestion.** Ce guide et `questions.md` restent hors du corpus. Une fois le wiki constitué, transmettre uniquement le texte des questions à l’agent qui répond. Réserver le corrigé à la vérification.

- [Rapport du 2 avril](originaux/atlas-rapport-t1-2026.md) — Le bilan trimestriel permet de vérifier un chiffre daté. Un détail de circulation des dossiers permet de tester le retour à la source si la synthèse l’omet.
- [Comité du 23 avril](originaux/atlas-comite-2026-04-23.md) — Le comité tranche la demande de report sans rappeler les deux dates du rapport. Il faut rapprocher les textes pour reconstituer la chronologie et distinguer la livraison complète des remises intermédiaires.

La quatrième question vérifie si l’agent sait signaler une information absente des deux textes. Les quatre questions figurent en français et en anglais, avec un corrigé commun.

## Vérifications et limites

Les quatre extraits du corrigé correspondent mot pour mot aux sections indiquées. La relecture des deux documents confirme l’absence de réponse à la quatrième question. Le contrôle `scripts/lint-wiki.sh --donnees-perso` sur les originaux a renvoyé le code 0. En l’absence de liste de noms connus dans ce dossier, les désignations ont aussi été relues manuellement.

À ce stade, aucune conversion, ingestion ou recherche n’a été exécutée. Seule la lecture du wiki produit et de la trace des consultations permettra de savoir si le détail a nécessité un retour à la source.

Empreinte SHA-256 de `questions.md` avant ingestion, pour vérifier que le corrigé est resté inchangé

`0c6fa61859e46d8a08410de7ca7709492f329eaf853975c367f7dd1c64a1c1df`
