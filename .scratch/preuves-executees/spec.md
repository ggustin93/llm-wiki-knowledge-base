# Spec : des preuves exécutées pour ce que le README affirme

Status: ready-for-agent

Écrite le 2026-12-27, à partir de trois relectures du dépôt (ingénierie IA, RAG, rédaction technique) et de l'exemple Atlas (`docs/example/`).

## Problem Statement

Un lecteur technique qui découvre le dépôt lit des règles, des scripts et des tests, mais presque aucun résultat. Le README dit lui-même que rien n'est mesuré. Trois manques restent après l'exemple Atlas :

- L'image de l'interface web est une maquette, et elle se contredit : son résumé parle d'une demande de report, ses points clés d'une livraison qui passe au 15 septembre 2026. Le dépôt ne contient pas de quoi la régénérer.
- Les consignes données aux sous-agents ont sept versions, et leur journal dit pourquoi chaque règle est entrée (par exemple la v6 : six ajouts sans appui dans la source). Aucun résultat ne montre l'effet d'une de ces règles.
- L'exemple Atlas est une exécution unique sur deux documents courts : il ne permet aucun taux. Il a pourtant montré le risque que la proposition de service partagé décrit : pour trois questions sur cinq, l'agent a répondu depuis le wiki et recopié ses citations sans ouvrir la source.

Par ailleurs l'exemple Atlas n'est relu par aucun test : un changement du lint ou du gabarit de page peut le rendre faux sans que personne le voie.

## Solution

Chaque affirmation visible du README renvoie à un artefact exécuté, que le lecteur peut rouvrir et revérifier hors ligne :

- l'image de l'interface web est une capture du wiki de l'exemple Atlas, servi par l'interface réelle ;
- l'exemple Atlas est relu par la suite de tests ;
- une comparaison à modèle constant montre ce que change une règle de la consigne de synthèse ;
- un pilote d'évaluation, sur un corpus fictif plus large et en deux langues, compare le parcours « wiki d'abord » à la recherche directe dans les conversions, et compte les arrêts prématurés.

Chaque résultat est publié avec ses limites, ses comptes et ses intervalles, sans taux tiré de petits nombres.

## User Stories

1. En tant que lecteur technique, je veux que l'image de l'interface web montre un wiki réellement produit, afin de ne pas juger le dépôt sur une illustration.
2. En tant que lecteur technique, je veux que l'image et l'exemple racontent la même histoire (mêmes dates, même décision), afin de ne pas tomber sur une contradiction dès le README.
3. En tant que mainteneur, je veux pouvoir régénérer l'image par une procédure écrite, afin qu'elle suive les changements de l'interface.
4. En tant que mainteneur, je veux que la suite de tests relise l'exemple Atlas, afin qu'un changement du lint ou du gabarit de page qui le casse soit vu avant la fusion.
5. En tant que lecteur, je veux que l'empreinte des questions scellées soit vérifiée par un test, afin de savoir que le corrigé n'a pas été retouché après coup.
6. En tant que lecteur technique, je veux voir les sorties d'un même modèle avec et sans une règle de la consigne, afin de juger si la règle change quelque chose.
7. En tant que mainteneur, je veux connaître le coût en tokens d'une règle ajoutée, afin de décider si elle vaut sa place dans la consigne.
8. En tant que mainteneur, je veux un corpus fictif plus large que deux documents, en français et en néerlandais, avec un PDF, un tableau et une personne fictive, afin que la conversion, la pseudonymisation et la recherche soient exercées.
9. En tant que mainteneur, je veux des questions écrites depuis les documents d'origine par un agent qui n'a pas lu le wiki, avec le nombre de questions sans réponse fixé d'avance, afin que les questions ne favorisent pas le vocabulaire du wiki.
10. En tant que lecteur technique, je veux savoir, pour chaque question, si l'agent a lu le passage de la source avant de répondre, afin de mesurer les arrêts prématurés au wiki.
11. En tant que lecteur technique, je veux la comparaison des deux parcours sur les mêmes questions, avec des comptes et des intervalles, afin de ne pas lire un écart que les nombres ne portent pas.
12. En tant que lecteur technique, je veux que les réponses données aux questions sans réponse et les refus de questions qui en ont une soient comptés à part, afin de distinguer l'invention de la prudence excessive.
13. En tant que mainteneur, je veux que le pilote utilise un index qmd propre à la base d'essai, afin de ne pas toucher l'index global de la machine ni les autres bases.
14. En tant que lecteur, je veux que chaque résultat dise son modèle, ses réglages connus, ses dates et ses limites, afin de savoir ce qu'il prouve.
15. En tant que lecteur, je veux savoir qui a conçu quoi dans ce dépôt, afin d'attribuer le travail correctement.

## Implementation Decisions

- **Tout est fictif.** Corpus, personnes et organisations sont inventés ; aucune donnée d'une base réelle n'entre dans ces artefacts. La règle de souveraineté de `PROJECT.md` ne restreint donc pas le choix du modèle, qui est consigné à chaque exécution.
- **Cloisonnement par sessions.** Comme pour l'exemple Atlas : l'auteur des questions, l'agent d'ingestion et l'agent qui répond sont des sessions distinctes ; l'agent d'ingestion ne reçoit pas les questions, l'agent qui répond ne reçoit pas le corrigé. L'empreinte du corrigé est consignée avant l'ingestion. La limite (cloisonnement par consigne, non par mécanisme) est écrite dans chaque guide.
- **Aucune retouche du contenu produit.** Pages, réponses et traces sont publiées telles qu'écrites. Seuls les chemins locaux sont masqués.
- **Emplacement.** Les artefacts publics vont sous `docs/`, à côté de l'exemple Atlas, avec un guide en anglais ; les artefacts eux-mêmes restent dans la langue de leurs sources. Les dossiers ne s'appellent pas `raw/` (ignoré par git où qu'il soit) et aucune copie de la liste des noms connus n'est publiée (refusée par les hooks).
- **Capture d'écran.** Elle vient du wiki de l'exemple Atlas servi par l'interface web réelle, et la procédure pour la refaire est écrite à côté. Si une capture réelle n'est pas possible, l'image est retirée du README plutôt que laissée contradictoire.
- **Comparaison de consigne.** Un seul facteur change (le contrôle final des sigles et des définitions, entré en v6) ; le modèle, le document et le reste de la consigne sont constants. Le document d'essai contient un sigle fictif que la source ne développe pas. Plusieurs exécutions par condition, en nombre fixé d'avance ; on publie les sorties et les comptes, pas un taux.
- **Pilote.** Deux configurations sur les mêmes questions : le parcours de la section « Query » d'`AGENTS.md` (index, pages, puis sources) et la recherche directe dans les conversions. La métrique principale est nommée avant l'exécution. La définition d'un résultat pertinent est celle de `docs/served-rag.md` : le passage attendu, pas une page qui cite son emplacement. Taille visée du pilote : 12 à 16 questions par langue ; le protocole complet de `docs/served-rag.md` (environ 50 par langue, deux relecteurs) reste hors de cette spec.
- **Index qmd.** Le pilote utilise un index propre à la base d'essai (qmd offre un index local au projet et des index nommés) ; ni `scripts/setup.sh` ni une mise à jour de l'index global ne sont lancés. Si l'isolement n'est pas vérifiable, le pilote s'arrête et le dit.
- **Attribution.** L'ouverture du README et la ligne d'auteur attendent les réponses de l'humain ; rien n'est écrit à sa place.

## Testing Decisions

- Un bon test relit un comportement visible : le code de sortie et la sortie du lint sur l'exemple, l'empreinte d'un fichier, l'existence des liens d'un guide. Il ne teste pas la manière dont un script est écrit.
- **Point de test principal : `tests/run.sh`**, par une suite hors ligne. L'exemple Atlas y entre comme jeu de données du lint, que `scripts/lint-wiki.sh` accepte déjà en recevant deux dossiers. Antécédent : `tests/lint_wiki_test.sh`, qui exerce le lint sur des dossiers factices.
- La capture d'écran se vérifie à l'œil, et par la partie Quartz réelle des tests (`tests/run.sh --quartz site`), qui n'est pas hors ligne.
- La comparaison de consigne et le pilote ne sont pas des tests : ce sont des exécutions de modèle, non déterministes. Ce qui se teste, ce sont leurs artefacts publiés (lint, données personnelles, liens, empreinte du corrigé), par la même suite que l'exemple Atlas.
- Les contrôles existants s'appliquent à tout fichier ajouté : hook `pre-commit` (données personnelles), ShellCheck et Ruff de la CI.

## Out of Scope

- Le service de questions-réponses partagé de `docs/served-rag.md`, et son protocole complet (environ 50 questions par langue, deux relecteurs, kappa).
- Toute mesure sur une base réelle ou sur des documents privés.
- La comparaison de plusieurs modèles ou fournisseurs.
- Les corrections de confidentialité de l'outillage : voir `.scratch/confidentialite-outillage/spec.md`.

## Further Notes

- L'exemple Atlas et son guide (`docs/example/README.md`) sont le modèle à suivre pour la forme : consignes, traces, corrigé scellé, limites.
- Constat de l'exemple à garder en tête pour le pilote : une lecture intégrale faite pour une question donne d'avance la réponse à une autre. Une question par session, ou un ordre tiré au sort et consigné.
- Les relectures qui ont motivé cette spec n'ont pas été conservées ; leurs constats encore ouverts sont dans les tickets.
