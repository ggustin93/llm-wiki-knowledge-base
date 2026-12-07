# Grille de relecture

Appliquée par le coordinateur à chaque lot (procédure : AGENTS.md, « Ingestion par lot ») et à l'essai
qui choisit le modèle de synthèse. Les tailles d'échantillon et les modèles propres à la base sont dans
`PROJECT.md` ; à défaut, ceux d'ici.

## Échantillon

- Lot : au moins 5 pages de synthèse tirées au hasard, graine notée, plus toutes les pages transverses
  créées ou modifiées.
- Essai de modèle : au moins 10 documents, notés à l'aveugle (pages renommées, modèle masqué).

## Notation

Chaque critère reçoit, pour chaque page, **conforme**, **non conforme** ou **sans objet**. Un constat
non conforme donne la page et la ligne, et décrit le défaut sans en recopier la valeur (« l.14 : nom
complet d'une personne », jamais le nom). Le seuil d'un critère est le nombre de pages non conformes
admis sur l'échantillon ; les « sans objet » ne comptent pas.

| Code | Critère observable | S'applique à | Pages non conformes admises |
|---|---|---|---|
| F1 | Fidélité : 5 faits de la page, chiffres et dates d'abord (tous s'il y en a moins), vérifiés contre le passage de la source au repère cité ; chacun y figure avec le même sens, et les chiffres et dates avec la même valeur (date en AAAA-MM-JJ admise) | synthèse, transverse | 0 |
| F2 | Aucun ajout : chaque phrase du Résumé, et le contexte des faits de F1, s'appuie sur la source citée (ni connaissance générale, ni autre document) | synthèse, transverse | 0 |
| P1 | Données personnelles : aucun nom complet, adresse, téléphone ni e-mail de personne, hors noms complets que `PROJECT.md` permet ; chaque personne sous sa forme exacte, qualificatif d'homonyme compris, avec rôle ou équipe et organisation dans « Acteurs cités » | toutes | 0 |
| P2 | Image sans personne identifiable : aucune photographie de personne reconnaissable décrite ou retenue ; une personne nommée dans une image ou un nœud Mermaid est sous sa forme du wiki | pages avec images | 0 |
| S1 | Gabarit : sections dans l'ordre ; Résumé de 3 à 5 phrases et 3 à 8 points clés, ou, pour une variante, Résumé de 1 à 3 phrases et points clés limités à ses différences | synthèse | 1 |
| S2 | Citations : chaque point clé et chaque décision cite sa source avec un repère | synthèse, transverse | 1 |
| S3 | Vides et inconnus : « Aucun » pour une section vide, « Non précisé dans la source » plutôt qu'une supposition | synthèse | 1 |
| L1 | Langue : français ; terme néerlandais entre parenthèses à la première occurrence, seulement s'il figure dans la source ou le glossaire ; aucune autre parenthèse dans le texte, citations et « (telle qu'écrite, incohérente) » exceptées | toutes | 1 |
| G1 | Glossaire : nouveaux termes marqués « — nouveau » dans la page de synthèse ; fusionnés dans GLOSSARY.md par la seule passe transverse | synthèse, transverse | 1 |
| N1 | Nom de fichier déduit du chemin de la source, et liens vers les pages par chemin depuis sources/, selon le gabarit | synthèse | 1 |
| V1 | Versions : la référence a la page détaillée et lie ses variantes ; chaque variante a une page courte qui la lie et donne ses différences | pages d'un groupe de versions | 0 |
| D1 | Pas de doublon : le sujet n'avait pas déjà sa page ; la page existante est enrichie | transverse | 0 |
| X1 | Contradictions repérées entre documents, remontées et non tranchées | transverse | 0 |
| M1 | Schéma Mermaid fidèle à l'image source : mêmes nœuds, mêmes liens, mêmes libellés | pages avec Mermaid | 0 |

## Verdict

- **Lot accepté** quand F1, F2, P1 et P2 n'ont aucune faute et que chaque autre critère reste dans
  son seuil. Sinon, les constats retournent à un rédacteur neuf du même modèle, avec la consigne en vigueur ; une règle nouvelle qui en sort entre
  dans `scripts/templates/consigne-synthese.md` (version suivante) et s'applique à tout le lot.
- **Essai de modèle** : le modèle le moins cher est retenu s'il remplit les conditions d'un lot accepté.
  Un seul nouvel essai, sur un autre tirage, quand un seul critère est manqué de peu : une page non
  conforme de trop, sur un critère qui en admet une. Toute faute sur F1, F2, P1 ou P2 retient le modèle supérieur.

## Consignation

Dans le ticket du lot : graine, pages tirées, puis un tableau `Critère | Page | Ligne | Résultat | Constat`,
les taux par critère et le verdict.
