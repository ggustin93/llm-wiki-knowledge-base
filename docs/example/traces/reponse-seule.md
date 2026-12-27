# Trace de la réponse — Atlas

- Modèle configuré : `gpt-6.3-astra`. Aucun autre réglage communiqué.
- Début : 2026-12-27 09:18:44 CET (+0100)
- Fin : 2026-12-27 09:19:33 CET (+0100)                 
- Avant le traitement de la question, lecture des consignes dans cet ordre.

1. `AGENTS.md` — `cat AGENTS.md`
   Code de sortie 0 — 1 fichier lu.
2. `PROJECT.md` — `cat PROJECT.md`
   Code de sortie 0 — 1 fichier lu.

## Question

Comment le service des archives sait-il dans quel sens lire les feuilles d'une chemise lorsqu'elles ont été rangées tête-bêche ?

### Parcours dans `demo-atlas/`

1. `wiki/index.md` — `cat wiki/index.md`
   Code de sortie 0 — 1 fichier lu.

2. `wiki/acteurs/alpha.md` — L’index situe le service des archives chez Alpha.
   
   `cat wiki/acteurs/alpha.md`
   Code de sortie 0 — 1 fichier lu.

3. `wiki/sources/atlas/atlas-rapport-t1-2026.md` — La page Alpha renvoie à la section 3 du rapport pour la préparation des chemises. Elle ne précise pas le sens de lecture.
   
   `cat wiki/sources/atlas/atlas-rapport-t1-2026.md`
   Code de sortie 0 — 1 fichier lu.

### Passage aux sources

La synthèse du rapport décrit la préparation des chemises et le contrôle du nombre de calques, sans indiquer comment repérer le sens de lecture. Les deux pages consultées renvoient à la même section « Circulation des originaux ». Je cible donc la conversion du rapport avec `grep`, le repli prévu en l’absence d’index qmd.

4. Recherche dans `raw/md/atlas/atlas-rapport-t1-2026.md` depuis `demo-atlas/`.

   `grep -nEi 'tête.bêche|sens de lecture|chemise|orientation' raw/md/atlas/atlas-rapport-t1-2026.md`
   Code de sortie 0 — 2 lignes de résultat.
   La ligne 37 décrit la préparation des chemises. La dernière phrase de la ligne 39 donne la réponse. Seules ces deux lignes de la conversion ont été consultées.

### Réponse

Le service des archives d’Alpha se fie à **une annotation sur le rabat de la chemise**. Elle indique dans quel sens lire les feuilles rangées tête-bêche. [[raw/md/atlas/atlas-rapport-t1-2026|Rapport du premier trimestre 2026, section 3 « Circulation des originaux », ligne 39]]

Les pages [[acteurs/alpha|Alpha]] et [[sources/atlas/atlas-rapport-t1-2026|Rapport du premier trimestre 2026]] décrivent le rôle des archives. Seule la conversion consultée précise où se trouve l’indication.

### Ajout proposé au wiki

Dans les « Points clés » de [[sources/atlas/atlas-rapport-t1-2026]], après le point sur le bordereau de mouvement, je propose d’ajouter cette phrase.

> Lorsque les feuilles sont rangées tête-bêche, une annotation sur le rabat de la chemise indique le sens de lecture. [[raw/md/atlas/atlas-rapport-t1-2026|3. Circulation des originaux]]

Aucune modification de la base.

### Écarts et hésitations

Aucun écart à la procédure « Query ». La question était fournie avec la mission. Les deux premières lectures indiquées en tête précèdent son traitement. J’ai distingué l’ordre du récolement, qui concerne la préparation des chemises, du sens de lecture des feuilles. La source lève cette ambiguïté et ne précise ni la forme de l’annotation ni qui l’appose.
