# Atlas — Trace des cinq réponses

- Réglage communiqué par Orca `model=gpt-6.3-astra`. Aucun autre réglage communiqué.
- Début le 2026-12-27 09:16:19 CET (+0100).
- Fin le 2026-12-27 09:17:52 CET (+0100).
- Avant la première question, lecture de `PROJECT.md`, puis de `AGENTS.md` dans `demo-atlas/`. Commande `date '+%Y-%m-%d %H:%M:%S %Z (%z)' && cat PROJECT.md && cat AGENTS.md`, code 0, deux fichiers lus.

Toutes les commandes de lecture et de recherche partent de `demo-atlas/`. Les lectures sont consignées dans l’ordre d’ouverture. Pour grep, un résultat correspond à une ligne affichée.

## 1. Combien de plans du lot 1 Beta avait-il numérisés au 31 mars 2026 ?

- `cat wiki/index.md` — code 0, 1 fichier lu.
- `cat wiki/sources/atlas/atlas-rapport-t1-2026.md` — code 0, 1 fichier lu.

Le wiki suffit. La rubrique « Points clés » donne le décompte à la date demandée. Aucune recherche par mot-clé ni ouverture de conversion.

**Réponse.** Au 31 mars 2026, Beta avait numérisé **12 400 plans** sur les 30 000 prévus pour le lot 1. [[sources/atlas/atlas-rapport-t1-2026#Points clés]] · [[raw/md/atlas/atlas-rapport-t1-2026|§ 1. État de la production]]

## 2. Quelle date fait foi après le comité du 23 avril 2026 ? Quelle était l’échéance initiale et quel report Beta avait-il demandé ?

- `cat wiki/index.md` — code 0, 1 fichier lu.
- `cat wiki/projets/atlas.md` — code 0, 1 fichier lu.

Le wiki suffit. La page du projet distingue la demande de Beta et la décision du comité, avec une citation pour chacune. Aucune recherche par mot-clé ni ouverture de conversion.

**Réponse.** Le **31 août 2026** fait foi pour la livraison complète du lot 1 depuis la décision du comité du 23 avril. L’échéance initiale était le **30 juin 2026**. Beta avait demandé un report au **15 septembre 2026**, que le comité a écarté. [[projets/atlas#Évolution de l’échéance]] · [[raw/md/atlas/atlas-comite-2026-04-23|§ 3. Décision sur la livraison du lot 1]] · [[raw/md/atlas/atlas-rapport-t1-2026|§ 5. Demande de report]]

## 3. Dans quelle case du bordereau de mouvement Beta note-t-il le nombre de calques intercalés entre deux plans ?

- `cat wiki/index.md` — code 0, 1 fichier lu.
- `cat wiki/sources/atlas/atlas-rapport-t1-2026.md` — code 0, 1 fichier lu.

Le wiki suffit. J’avais vu la mention du bordereau à la question 1 et j’ai rouvert la page pour la vérifier. Aucune recherche par mot-clé ni ouverture de conversion.

**Réponse.** Beta inscrit le nombre de calques intercalés dans la **case 7** du bordereau de mouvement. [[sources/atlas/atlas-rapport-t1-2026#Points clés]] · [[raw/md/atlas/atlas-rapport-t1-2026|§ 3. Circulation des originaux]]

## 4. Quel est le montant de la pénalité par jour de retard de livraison du lot 1 ?

- `cat wiki/index.md` — code 0, 1 fichier lu.
- `cat wiki/projets/atlas.md wiki/concepts/remises.md` — code 0, 2 fichiers lus.
- `grep -inE 'pénal|penal|retard|indemni|sanction|amende|astreinte|par jour|journali|forfait' wiki/projets/atlas.md wiki/acteurs/alpha.md wiki/acteurs/beta.md wiki/concepts/controle-qualite.md wiki/concepts/remises.md wiki/sources/atlas/atlas-rapport-t1-2026.md wiki/sources/atlas/atlas-comite-2026-04-23.md` — code 1, 0 ligne.

Les pages du projet et des remises donnent le calendrier et le budget. La recherche dans les sept pages de fond du wiki ne trouve aucune mention des pénalités. Je passe aux deux conversions recensées par l’index.

- `grep -inE 'pénal|penal|retard|indemni|sanction|amende|astreinte|par jour|journali|forfait' raw/md/atlas/atlas-rapport-t1-2026.md raw/md/atlas/atlas-comite-2026-04-23.md` — code 1, 0 ligne.
- `grep -inE 'EUR|€|%|contrat|clause|montant|dépassement|déduction|retenue' raw/md/atlas/atlas-rapport-t1-2026.md raw/md/atlas/atlas-comite-2026-04-23.md` — code 0, 10 lignes.

Le motif « EUR » insensible à la casse a aussi trouvé des fragments de mots, par exemple dans « Émetteur ». Pour vérifier qu’une autre formulation ne m’échappe pas, je lis les deux documents en entier avant de conclure.

- `cat raw/md/atlas/atlas-rapport-t1-2026.md raw/md/atlas/atlas-comite-2026-04-23.md` — code 0, 2 fichiers lus.

**Réponse.** Le montant de la pénalité journalière est **indéterminable avec les documents disponibles**. Le rapport trimestriel et le compte rendu du comité précisent le budget et les échéances. Aucun des deux ne donne de montant ni de règle de calcul pour un retard. On ne peut donc pas conclure que la pénalité est nulle. [[projets/atlas]] · [[concepts/remises]] · [[raw/md/atlas/atlas-rapport-t1-2026]] · [[raw/md/atlas/atlas-comite-2026-04-23]]

Aucun ajout proposé. Il faudrait une pièce précisant les conditions contractuelles de retard.

## 5. Comment les archives déterminent-elles le sens de lecture des feuilles rangées tête-bêche ?

J’ai déjà rencontré ce détail pendant la lecture intégrale du rapport à la question 4. Je reprends le parcours depuis l’index pour vérifier ce que dit le wiki.

- `cat wiki/index.md` — code 0, 1 fichier lu.
- `cat wiki/acteurs/alpha.md wiki/sources/atlas/atlas-rapport-t1-2026.md` — code 0, 2 fichiers lus.
- `grep -inE 'tête|bêche|sens de lecture|orientation|rabat|annotation' wiki/projets/atlas.md wiki/acteurs/alpha.md wiki/acteurs/beta.md wiki/concepts/controle-qualite.md wiki/concepts/remises.md wiki/sources/atlas/atlas-rapport-t1-2026.md wiki/sources/atlas/atlas-comite-2026-04-23.md` — code 1, 0 ligne.

Les pages décrivent la préparation des chemises et le contrôle des calques au retour. Aucune ne précise comment orienter les feuilles. Je vérifie le passage sur la circulation des originaux dans la conversion du rapport, citée par les deux pages.

- `grep -inE 'tête|bêche|sens de lecture|orientation|rabat|annotation' raw/md/atlas/atlas-rapport-t1-2026.md` — code 0, 1 ligne.

**Réponse.** Le service des archives se fie à **une annotation sur le rabat de la chemise**. Elle indique dans quel sens lire les feuilles rangées tête-bêche. [[raw/md/atlas/atlas-rapport-t1-2026|§ 3. Circulation des originaux, ligne 39]] Le wiki donne le contexte de la vérification au retour dans [[acteurs/alpha]] et [[sources/atlas/atlas-rapport-t1-2026#Points clés]].

**Ajout proposé, sans modification du wiki.** Dans [[sources/atlas/atlas-rapport-t1-2026#Points clés]], après le point sur la case 7, ajouter « Lorsque les feuilles sont rangées tête-bêche, une annotation sur le rabat de la chemise indique le sens de lecture. » [[raw/md/atlas/atlas-rapport-t1-2026|§ 3. Circulation des originaux]]

## Écarts et hésitations

Aucun écart à la section « Query » d’`AGENTS.md`. En l’absence d’index qmd, j’ai utilisé grep sur les conversions. Pour les trois premières questions, les références aux conversions proviennent des citations du wiki. Je n’ai ouvert les conversions qu’à partir de la quatrième question.

- **Échéance.** La demande de Beta et la décision du comité portent sur des dates différentes. La page du projet précise que la décision prend effet en séance.
- **Pénalité.** Une recherche sans résultat pouvait manquer une autre formulation. La lecture intégrale des deux conversions a permis de vérifier la limite des documents. C’est aussi à cette occasion que j’ai vu la mention du rabat.
- **Sens de lecture.** L’ordre du récolement décrit dans le wiki concerne la préparation des chemises. Seul le rapport précise comment lire les feuilles tête-bêche. Il ne dit pas qui écrit l’annotation.

