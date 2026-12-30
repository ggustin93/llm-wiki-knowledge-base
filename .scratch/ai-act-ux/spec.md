# Pilote UX | Vérifier une affirmation dans l’AI Act

Status: needs-triage

Proposition du 29 décembre 2026. État au 30 décembre 2026 : tickets 01 à 06 réalisés, base d’essai rédigée et relue par des modèles seuls. Aucune séance avec des lecteurs ni évaluation. Les nombres et le périmètre ci-dessous sont proposés pour le pilote.

## Question

À recherche et lecteur de documents identiques, ajouter des synthèses reliées et révisables aide-t-il des lecteurs métier à justifier une conclusion dans le temps imparti ? À quel coût de préparation et d’usage ?

Le parcours visé part d’une question de travail, rapproche une règle, une exception et un renvoi, puis permet de rouvrir les passages exacts. L’[explorateur de la Commission](https://ai-act-service-desk.ec.europa.eu/en/ai-act-explorer) propose déjà une navigation par article, considérant et annexe. Il sert de référence ergonomique. La comparaison contrôlée ci-dessous isole l’apport du wiki.

Conserver Atlas comme exemple de décision répartie entre plusieurs documents. Les tickets [04](../preuves-executees/issues/04-corpus-et-questions-du-pilote.md) et [05](../preuves-executees/issues/05-pilote-wiki-d-abord-ou-recherche-directe.md) portent sur des agents et un corpus fictif distinct. Un texte public peut déjà être connu d’un modèle.

## Livraison en deux temps

Décision du 30 décembre 2026. **Ce pilote livre un prototype et une vérification fonctionnelle.** Idéalement, une étape ultérieure le testera avec au moins quatre lecteurs, après contrôle humain du corrigé. D’ici là, aucun gain du wiki sur la recherche directe n’est annoncé.

- **Maintenant** : étapes 1 à 4, tickets 01 à 05, puis l’instrumentation (06), avancée le 30 décembre 2026 à la demande de l’humain. Le jeu de test est scellé avant l’ingestion avec le statut « LLM » : relu par des modèles seuls.
- **Plus tard** : étapes 5 et 6, tickets 07 à 09. Avant toute séance, une personne répond aux douze tâches depuis le texte, sans voir le corrigé, le wiki ni les réponses des modèles. Elle est à l’aise en anglais ; un profil juridique n’est pas requis. `sceller.py verifier --exiger-humain` doit passer.
- **Lecteurs** : quatre suffisent à un plan équilibré (24 observations, chaque tâche une fois par parcours), huit doublent l’effectif. Dans les deux cas, donner des comptes et non une preuve d’efficacité.
- **Tâche fautive découverte après l’écriture du wiki** : les questions ne changent plus. Si le texte tranche clairement, corriger le corrigé seul, en consignant l’ancienne et la nouvelle réponse, le motif, le passage et la date. Si la tâche est ambiguë ou change de catégorie, la retirer des deux parcours sans la remplacer. Au-delà de deux retraits, ou si une catégorie tombe sous deux tâches, refaire un jeu avec des auteurs qui n’ont pas vu le wiki. Le wiki n’est jamais modifié à cause du corrigé. Le premier scellement est conservé et un second le complète avant la première séance.
- **Risque connu** : le corrigé et le wiki, tous deux écrits par des modèles, peuvent partager une même erreur de lecture, qui avantagerait à tort le parcours B. C’est la raison du contrôle humain.

## Étapes et critères de passage

1. **Figer les sources.** Partir de la [consolidation anglaise EUR-Lex du 27 juillet 2026](https://eur-lex.europa.eu/eli/reg/2024/1689/2026-07-27/eng), CELEX 02024R1689-20260727. Archiver le HTML complet hors dépôt, l’URL, la date de collecte et l’empreinte. Délimiter le pilote aux articles 3, 6, 16, 26, 27 et à l’annexe III. Conserver numéros, alinéas, listes et renvois. Rendre les renvois hors périmètre explicites. Une absence dans l’extrait ne dit rien du reste du droit. Afficher la version et les limites dans les deux parcours. Extrait, tâches, interface des deux parcours et pages du wiki sont en anglais (décision du 30 décembre 2026) ; prévoir des lecteurs à l’aise en anglais juridique.
2. **Sceller les tâches avant ingestion.** Une personne qui n’a pas vu les synthèses travaille sur les textes figés. Une seconde vérifie les passages et les cas indécidables (reporté : voir « Livraison en deux temps »). Dater et enregistrer l’empreinte des tâches et du corrigé hors de la base. Exclure les deux des entrées de l’agent d’ingestion et de l’index. Utiliser des exemples de développement distincts.
3. **Ingérer dans une base isolée.** Créer une base d’essai hors dépôt, renseigner son contexte et normaliser l’extrait en Markdown avec une correspondance vérifiable vers les paragraphes EUR-Lex. Vérifier la restitution des listes et exceptions avant conversion. Suivre la procédure d’ingestion du projet avec un agent neuf et un index qmd dédié. Contrôler chaque citation, les renvois et le lint. Conserver les traces et le temps de relecture. Aucun accès à la base privée ni mise à jour de l’index global.
4. **Préparer deux parcours.** A offre recherche hybride, table des matières, texte intégral de l’extrait, paragraphes voisins, renvois, liens stables et retour aux résultats. B ajoute les pages de synthèse par rôle et par sujet, reliées aux passages précis. Même moteur, mêmes résultats et aucun générateur de réponses à la consultation. Vérifier les liens dans les deux sens et la conservation de la recherche. Les identifiants et le graphe fixe d’Atlas sont propres à la démo. Le graphe est facultatif pour cet essai.
5. **Observer les lecteurs.** Étape ultérieure. Prévoir huit lecteurs métier, ou quatre au minimum, chacun sur six tâches différentes, trois par parcours. Former quatre groupes de deux (d’un seul lecteur à quatre), équilibrer les tâches entre A et B et alterner le parcours de départ. Chaque tâche passe deux fois par condition (une fois à quatre), jamais deux fois chez la même personne. Utiliser une tâche d’entraînement distincte. Figer les consignes, le délai et la grille après répétition hors test.
6. **Restituer les résultats.** Fournir des comptes par tâche et par parcours, les erreurs, les abandons et des exemples de passages manqués. Deux évaluateurs relisent les conclusions et les références normalisées sans voir le parcours utilisé. Signaler les désaccords. Les 48 observations (24 à quatre lecteurs) partagent des lecteurs et des questions. Ce pilote exploratoire ne mesure pas un gain généralisable.

## Mini jeu de test proposé

| Tâche | Nombre | Critère de réussite |
| --- | ---: | --- |
| Retrouver une définition ou un rôle | 3 | Terme exact et paragraphe pertinent |
| Rapprocher un article et une annexe ou deux articles | 3 | Chaque élément requis est justifié |
| Vérifier une condition ou une exception | 3 | La conclusion tient compte de la limite et la cite |
| Reconnaître une information insuffisante | 3 | Le lecteur explique ce qui manque sans extrapoler |

Chaque fiche comporte l’identifiant, le scénario, la question, les faits requis, les passages acceptés, les erreurs éliminatoires et la justification d’une éventuelle abstention. Aucun libellé de test n’est fourni au rédacteur du wiki.

## Mesures

- **Principale.** Parmi les tâches décidables assignées, compter celles où le lecteur fournit dans le délai une conclusion exacte et complète avec les passages justificatifs. Exiger les références au texte source. Un abandon ou un dépassement reste au dénominateur. Publier séparément les abstentions justifiées sur les trois tâches indécidables.
- **Effort.** Mesurer du début de la tâche à la remise de la conclusion et des références. Présenter le temps médian des réussites avec les échecs et les délais dépassés. Relever reformulations, retours aux sources et erreurs avec forte confiance.
- **Ressources.** Distinguer conversion, indexation, rédaction, révision, mises à jour et consultation. Compter les appels, jetons, encodages de requêtes et minutes humaines par étape. Pour 10, 100 et 1 000 consultations simulées, diviser le coût total, échecs inclus, par les tâches réussies. Documenter tarifs et hypothèses, garder le temps humain séparé et indiquer les coûts inconnus. Sans mesure énergétique, ne pas annoncer d’économie d’énergie.

## Décision après le pilote

Examiner d’abord les erreurs dues aux résumés, notamment les exceptions perdues. Étendre le corpus si les lecteurs justifient mieux leurs conclusions ou gagnent du temps à réussite comparable, sans nouvelle erreur critique. Sinon, corriger le parcours observé avant d’élargir l’ingestion. Sans participants, limiter le bilan à une vérification fonctionnelle.
