# 03 : Construire le lecteur de référence

Status: ready-for-agent
Level: complex
Seams: Parcours A au navigateur, recherche hybride et liens directs vers les passages
Blocked by: 01

**What to build:** Dans le parcours A, le lecteur retrouve une disposition, ouvre son contexte, suit ses renvois puis revient à sa recherche. Le lecteur fonctionne sans wiki ni génération de réponse.

- [x] Afficher la version, les limites de l’extrait, une table des matières et le texte complet des six unités. Signaler les renvois hors extrait.
- [x] Indexer uniquement les passages du corpus figé dans un index qmd isolé. Vérifier que la recherche hybride fonctionne sans modifier l’index global ni lire la base privée.
- [x] Depuis un résultat, ouvrir le passage exact et les paragraphes voisins. Un lien direct rouvert affiche le même passage. Le retour conserve la requête, le classement et la position.
- [x] Vérifier au clavier et sur écran étroit un parcours entre deux dispositions, un renvoi hors périmètre et une recherche sans résultat, avec des exemples de développement.
- [x] Conserver Atlas opérationnel. Vérifier séparément les tests hors ligne et une recherche réelle sur l’index dédié.

## Comments

- 2026-12-30 — Lancé après la fusion du ticket 01 : niveau complex, sous-agent Opus, branche `ai-act-ux-03-lecteur`. Consigne : exemples de développement propres, sans accès au dossier du jeu de test.
- 2026-12-30 — Branche `ai-act-ux-03-lecteur` (`43930af`) fusionnée dans `ai-act-ux` (`8babd74`), 15 suites vertes. Relu par le coordinateur : page d'article et ancre de passage servies, recherche réelle sur l'index dédié (une requête sur les obligations du déployeur rend d'abord des paragraphes des articles 26 et 27), index qmd global inchangé avant et après (date et taille), fichiers d'Atlas non modifiés. Vérifié par le worker et non par le coordinateur : parcours au clavier à 1280 et 360 px dans Chromium sans interface, recherche sans résultat. Non testé : Safari, Firefox, téléphone, lecteur d'écran. Point de jugement pour l'humain avant le pilote : un seuil de similarité de 0,22, réglé sur 25 requêtes de développement, écarte les voisins trop lointains de la recherche vectorielle et pourrait masquer un passage utile.
- 2026-12-30 — Revue de code de la branche d'intégration (deux relecteurs Opus, standards et spec) : aucun constat bloquant. Neuf corrections confiées à un sous-agent Opus et fusionnées : empreinte de l'extrait ajoutée au scellement, lien direct vers une disposition tapée par son numéro sans toucher au classement, renvoi non résolu distingué d'un renvoi hors extrait, ordinaux définis une seule fois, notice tirée de l'extrait, dossier de données défini une fois, lint étendu à `docs/`, documentation des suites. Puis une correction du coordinateur après le contrôle de sécurité automatique : le lecteur refuse un extrait dont un identifiant n'a pas la forme d'un identifiant de passage, puisqu'il sert de nom de fichier dans l'index et d'ancre dans la page. 15 suites vertes. Non vérifié : la ligne de lien direct dans un navigateur, au clavier et sur écran étroit.
- 2026-12-30 — Le pilote passe en anglais (voir ticket 01) : interface et reconnaissance des dispositions à adapter, seuil de similarité à remesurer sur des requêtes anglaises.
- 2026-12-30 — Lecteur anglais fusionné dans `ai-act-ux` (`28b8886`), 15 suites vertes et `ruff` sans remarque. Seuil de similarité retiré : sur 41 requêtes anglaises de développement, les hors-sujet montent à 0,32 et le premier passage pertinent descend à 0,20, aucune valeur ne les sépare. La page de résultats dit désormais que la recherche rend toujours les passages les plus proches, même si aucun ne répond ; le parcours B doit garder la même règle et la même phrase. Le point de jugement sur le seuil de 0,22 est donc sans objet. Relu par le coordinateur : pages, recherche réelle, liens directs, index global inchangé. Vérifié par le worker seulement : clavier à 1280 et 360 px dans Chromium sans interface, lien direct compris. Non testé : Safari, Firefox, téléphone, lecteur d'écran.
