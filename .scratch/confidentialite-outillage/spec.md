# Spec : écarts de confidentialité restants dans l'outillage

Status: ready-for-agent

Écrite le 2026-12-27. Elle reprend les points laissés ouverts par la relecture de sécurité de l'outillage du 2026-12-26 et par la relecture du correctif de collision qmd du 2026-12-27.

## Problem Statement

L'outillage promet qu'une donnée personnelle signalée n'est jamais réaffichée, que l'interface web ne charge rien depuis une page, et que l'agent interroge les documents de la bonne base. Quatre écarts à ces promesses restent connus :

- Le lint réaffiche le nom d'un lot inconnu passé à `--lot`. Un nom de lot est un nom de dossier du corpus : il peut contenir le nom d'une personne.
- Sous Python 3.9 sur macOS, un chemin trop long ferait réafficher une valeur dans un message d'erreur du lint complet. Le cas a été rapporté, pas revérifié ; les hooks git, eux, le masquaient.
- Le filtre HTML de l'interface web laisse passer les adresses `http` et `https`, images comprises, alors que son en-tête dit que le HTML d'une page ne peut « rien exécuter ni charger ». Une page peut donc faire charger une image distante au navigateur du lecteur. Le README documente la limite ; le code ne la ferme pas.
- L'installation refuse désormais deux bases de même `KB_NAME`, mais l'agent qui cherche ne vérifie pas que la collection qu'il interroge indexe bien sa base : un index modifié après l'installation le ferait lire les documents d'une autre base.

Enfin, deux changements de code n'ont pas eu de relecture indépendante : les trois derniers correctifs de l'interface web, déjà sur `main`, et la seconde version du correctif de collision qmd.

## Solution

- Le lint ne réaffiche aucune valeur venue de l'utilisateur ou du corpus dans ses messages d'erreur : il la masque, comme il le fait déjà pour les chemins et les valeurs de frontmatter.
- Le cas du chemin trop long est reproduit sous Python 3.9, puis corrigé ou classé sans suite avec la preuve.
- Pour les images distantes, l'humain décide : les bloquer dans le filtre, ou garder la limite documentée. La décision est appliquée au code, à son en-tête et au README.
- Avant toute recherche qmd, l'agent vérifie que la collection indexe le dossier de sa base, et s'arrête sinon.
- Les deux changements sans relecture en reçoivent une, et ses constats deviennent des tickets.

## User Stories

1. En tant que responsable d'une base, je veux que le lint ne réaffiche jamais un nom de lot fautif, afin qu'un nom de personne présent dans un nom de dossier ne finisse pas dans un terminal, un journal de CI ou un rapport.
2. En tant qu'agent, je veux un message qui me dise quel argument est faux sans en recopier la valeur, afin de pouvoir corriger sans rien divulguer.
3. En tant que responsable d'une base sur macOS avec le Python du système, je veux le même masquage que sous un Python récent, afin que la protection ne dépende pas de la version installée.
4. En tant que mainteneur, je veux un test qui reproduit le cas du chemin trop long, afin de savoir s'il existe et de le garder fermé.
5. En tant que lecteur du wiki dans l'interface web, je veux qu'ouvrir une page ne fasse aucune requête vers un serveur tiers, afin que ma lecture ne soit pas signalée à l'extérieur.
6. En tant que responsable d'une base, je veux que l'en-tête du filtre, le README et le comportement du filtre disent la même chose, afin de savoir ce qui est garanti.
7. En tant que rédacteur du wiki, je veux savoir ce que devient un lien d'image distante dans une page, afin de ne pas en écrire qui disparaîtront sans explication.
8. En tant que responsable de plusieurs bases sur une machine, je veux que l'agent refuse de chercher dans une collection qui indexe un autre dossier, afin qu'une réponse ne cite jamais les documents d'un autre client.
9. En tant qu'humain, je veux être prévenu quand la collection ne correspond pas, afin de décider quoi retirer ou renommer.
10. En tant que mainteneur, je veux qu'aucun changement de code touchant la confidentialité n'aille sur `main` sans relecture indépendante, afin qu'un défaut comme l'état partiel de la collision qmd soit trouvé avant la publication.

## Implementation Decisions

- **Masquage plutôt que suppression.** Un message d'erreur garde sa catégorie et ce qu'il faut pour corriger (quel argument, quel contrôle), et remplace la valeur par la même marque que les autres catégories du lint (« [chemin masqué] », « [valeur masquée] »). Aucune nouvelle marque n'est inventée si une existante convient.
- **Reproduire avant de corriger.** Le cas du chemin trop long commence par un test qui échoue sous Python 3.9. S'il ne se reproduit pas, le ticket se ferme avec les commandes essayées, et le constat est retiré des points ouverts.
- **Images distantes : décision de l'humain.** Recommandation : bloquer. Une image distante n'a pas d'usage dans un wiki de documents privés, qui cite ses images par leur chemin local. Le filtre retirerait alors toute adresse distante des attributs qui chargent une ressource (image, source, affiche), en gardant les liens cliquables. Tant que la décision n'est pas prise, le code ne change pas.
- **Vérification avant recherche.** Elle entre dans la section « Query » d'`AGENTS.md` : comparer le dossier de la collection au dossier des conversions de la base, s'arrêter et prévenir l'humain en cas d'écart. La comparaison tolère ce que tolère l'installation (même dossier sous un autre chemin).
- **Relectures.** Lecture seule, par un lecteur qui n'a pas écrit le code, avec le diff et non la conclusion. Les constats confirmés deviennent des tickets de cette spec ; rien n'est corrigé dans le ticket de relecture.

## Testing Decisions

- Un bon test donne au lint ou au filtre une entrée fautive et relit ce qui sort : le code, la sortie standard et la sortie d'erreur. Pour le masquage, il vérifie que la valeur fautive n'apparaît dans aucune des deux sorties.
- **Lint : `tests/lint_wiki_test.sh`**, qui exerce déjà `scripts/lint-wiki.sh` sur des dossiers factices et vérifie le masquage des autres catégories. Le cas Python 3.9 demande de lancer le lint avec cet interpréteur ; s'il manque sur la machine ou en CI, le test se saute en le disant.
- **Filtre HTML : la suite `sanitize_html`** de `tests/run.sh`, qui donne du HTML au filtre et relit le résultat.
- **Vérification avant recherche** : c'est une règle pour l'agent, sans code. Elle se relit avec la grille de `writing-for-agents`, et se rapproche du test de collision de `tests/hooks_test.sh` pour le vocabulaire.
- Les fixtures restent sous `tests/`, seul dossier que les hooks ne contrôlent pas : elles contiennent exprès des valeurs fautives fictives.

## Out of Scope

- Un index qmd par base à la place de l'index global de la machine.
- L'authentification ou le chiffrement de l'interface web locale.
- Les exemples exécutés et l'évaluation : voir `.scratch/preuves-executees/spec.md`.

## Further Notes

- La règle qui fonde les deux premiers tickets est dans `AGENTS.md`, section « Lint » : la valeur fautive n'est jamais réaffichée, par aucune catégorie.
- La limite des images distantes est décrite dans le README, section des limites.
