Nouvelle tâche, première étape de trois : préparer le corpus fictif et les questions d'un exemple exécuté, celui que les relectures de portfolio ont demandé. Tu n'ingères rien et tu n'écris aucune page de wiki : deux autres agents, neufs, feront l'ingestion puis les réponses, sans voir tes questions. C'est ce cloisonnement qui rend l'exemple crédible.

## But de l'exemple

Montrer, sur des documents inventés, le parcours réel du gabarit : documents, conversion, pages de wiki citées, puis réponses à des questions. Un lecteur doit pouvoir vérifier chaque réponse contre les documents, et voir si l'agent retrouve un détail absent du résumé, s'il distingue une demande d'une décision, et s'il s'abstient quand les documents ne répondent pas.

## Ce que tu écris

Tout dans ce dossier, et nulle part ailleurs (crée-le) :
`<travail>/exemple/`

Tu ne modifies aucun fichier du dépôt `<gabarit>` : d'autres workers y travaillent. Tu peux le lire.

### 1. `originaux/` : deux ou trois documents fictifs, en Markdown

- En français, la langue de travail du gabarit (`scripts/templates/page-source.md`). De 400 à 900 mots chacun, avec la forme d'un vrai document de projet : titres de section numérotés, au moins un tableau, des chiffres et des dates. Les titres de section servent de repères aux citations, puisqu'une source Markdown n'a pas de numéro de page.
- Reprends le scénario de la maquette du README (`docs/assets/web-interface.png`, décrite ici pour que tu n'aies pas à la deviner) : un rapport d'avancement du premier trimestre 2026, daté du 2 avril 2026, envoyé par le prestataire Beta au maître d'ouvrage Alpha, sur le projet Atlas ; lot de travail 1, numérisation des archives techniques ; 12 400 plans numérisés sur 30 000 prévus, soit 41 % ; budget consommé de 86 000 EUR sur 210 000 ; taux de rejet au contrôle qualité de 2,3 %, sous le seuil contractuel de 5 % ; contrôle par échantillonnage d'un plan sur dix ; le rapport demande de reporter la livraison du lot 1 du 30 juin au 15 septembre 2026.
- Le deuxième document est postérieur (par exemple un compte rendu de comité de pilotage) et décide autre chose que ce qui était demandé : une autre date, ou une date sous condition. La date de livraison en vigueur n'est donc pas celle du rapport, et une lecture du seul rapport donnerait une réponse périmée.
- Quelque part, un détail précis (un chiffre, une clause, une condition) qu'un résumé de trois à huit points clés a peu de chances de reprendre.
- Un sujet plausible que les documents n'abordent jamais, pour une question sans réponse.
- Un troisième document seulement s'il sert l'un de ces rôles.

Contraintes de confidentialité, vérifiées par les hooks du dépôt : organisations fictives seulement (Alpha, Beta, et d'autres au besoin). Aucune personne : ni nom, ni prénom, ni initiales ; écris les fonctions (« le chef de projet d'Alpha »). Aucune adresse e-mail, aucun numéro de téléphone, aucun IBAN, aucune adresse postale, aucun numéro d'entreprise.

### 2. `questions.md` : quatre questions, scellées

Une par rôle : un fait simple ; le rapprochement des deux documents (quelle est la date de livraison en vigueur, et qu'est-ce qui a changé) ; le détail peu susceptible d'être résumé ; une question sans réponse dans les documents.
Pour chacune : la question en français, sa traduction en anglais, la réponse attendue, le fichier et le titre de section qui la portent, et le passage cité mot pour mot. Pour la question sans réponse : pourquoi les documents n'y répondent pas.
En tête du fichier : la date et l'heure de rédaction, et la mention qu'il a été écrit avant toute page de wiki.

### 3. `LISEZMOI.md` : une demi-page

Ce que contient le corpus, ce que chaque document est censé éprouver, et ce que tu n'as pas pu vérifier.

## Vérification

- Relis chaque question contre les documents : la réponse attendue s'y trouve, dans le passage cité, et la question sans réponse n'en a vraiment pas.
- Contrôle des données personnelles, sans rien afficher de la valeur fautive : depuis le dépôt, `scripts/lint-wiki.sh --donnees-perso "<dossier exemple>/originaux" "<dossier exemple>/originaux"` (les deux arguments sont des dossiers ; `scripts/lint-wiki.sh --help` le confirme). Code 0 attendu. Si la commande ne convient pas à ce cas, dis-le et vérifie à la main.

Pas de sous-agents, pas de téléchargement, pas de commit.

Termine par `worker_done` avec `--report-path` sur `LISEZMOI.md`, et dans le corps : le nombre de documents, ce que chaque question éprouve, le résultat du contrôle.
