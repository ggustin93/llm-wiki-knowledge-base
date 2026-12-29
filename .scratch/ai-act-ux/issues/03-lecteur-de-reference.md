# 03 : Construire le lecteur de référence

Status: ready-for-agent
Level: complex
Seams: Parcours A au navigateur, recherche hybride et liens directs vers les passages
Blocked by: 01

**What to build:** Dans le parcours A, le lecteur retrouve une disposition, ouvre son contexte, suit ses renvois puis revient à sa recherche. Le lecteur fonctionne sans wiki ni génération de réponse.

- [ ] Afficher la version, les limites de l’extrait, une table des matières et le texte complet des six unités. Signaler les renvois hors extrait.
- [ ] Indexer uniquement les passages du corpus figé dans un index qmd isolé. Vérifier que la recherche hybride fonctionne sans modifier l’index global ni lire la base privée.
- [ ] Depuis un résultat, ouvrir le passage exact et les paragraphes voisins. Un lien direct rouvert affiche le même passage. Le retour conserve la requête, le classement et la position.
- [ ] Vérifier au clavier et sur écran étroit un parcours entre deux dispositions, un renvoi hors périmètre et une recherche sans résultat, avec des exemples de développement.
- [ ] Conserver Atlas opérationnel. Vérifier séparément les tests hors ligne et une recherche réelle sur l’index dédié.
