# 06 : Instrumenter les deux parcours

Status: ready-for-agent
Level: complex
Seams: Sessions A et B, chronométrage, compteurs de ressources et export pour notation aveugle
Blocked by: 05

**What to build:** Le responsable reproduit une session de chaque parcours et obtient les observations nécessaires à la comparaison, sans exposer le parcours aux évaluateurs.

- [x] Chronométrer chaque tâche de sa présentation à la remise de la conclusion et des références. Distinguer remise, abstention, abandon et dépassement du délai. Enregistrer le niveau de confiance déclaré.
- [x] Compter les recherches, reformulations, passages consultés, retours aux sources, appels de modèles et encodages par tâche. Séparer préparation, consultation et mise à jour. Distinguer un zéro mesuré d’une donnée indisponible.
- [x] Utiliser des identifiants de session opaques. Garder les traces locales à accès restreint, sans identité ni historique brut des requêtes dans le dépôt. Prévoir la durée de conservation et l’effacement.
- [x] Exporter pour notation la tâche, la conclusion et les références normalisées, sans identifiant de lecteur, parcours, URL interne ni chronologie. Conserver séparément la correspondance nécessaire à l’analyse.
- [x] Rejouer des scénarios fictifs avec réussite, abandon et délai dépassé. Vérifier les durées, les compteurs, l’absence de double comptage et l’absence de génération de réponse.

## Comments

- 2026-12-30 — Revue de code des tickets 01 à 03, à reprendre ici : le lecteur garde en mémoire les requêtes déjà faites jusqu'à l'arrêt du serveur. Une recherche identique faite plus tard est donc plus rapide et n'appelle pas qmd : remettre ce cache à zéro par session ou le préchauffer de la même façon pour tous, et ne compter un encodage que lorsque qmd est réellement appelé.
- 2026-12-30 — Reporté par décision de l'humain : étape ultérieure et souhaitable, après la livraison du prototype (spec, « Livraison en deux temps »). Quatre lecteurs au minimum au lieu de huit.
- 2026-12-30 — Ticket 06 implémenté dans le worktree `ai-act-ux-06-mesures`. Les coches portent sur les vérifications fonctionnelles sans port, avec tâches, base et sessions fictives. `serve.py --session` lance un parcours par processus, avec cache réinitialisé, horloge monotone, formulaires POST protégés et contrôle du délai même sans requête. `sessions.py` produit les traces privées hors Git, exporte les réponses mélangées et leur correspondance séparée, puis permet leur effacement manuel sous 30 jours. Définitions et commandes dans `docs/ai-act-ux/lecteur/README.md`. Une ouverture ne prouve pas une lecture. Les encodages sont les demandes lancées auprès de qmd. Une conclusion libre peut révéler le parcours.
- 2026-12-30 — Avant les corrections, le coordinateur a fait passer Ruff et les 17 suites, y compris sur port local. Son essai Chromium avec qmd et la base d’essai a révélé la perte du brouillon et le blocage après un refus. Lors d’un essai de panne antérieur, le vrai qmd a pu être trouvé après désactivation de la doublure. Le test isole désormais le chemin des exécutables dès le départ.
- 2026-12-30 — Corrections de revue dans le worktree. Chaque POST accepté renvoie un 303, démarrage compris. Un refus réaffiche le formulaire rempli avec un lien vers le champ en erreur. La navigation conserve le brouillon en mémoire pour la tâche. Entrée dans la recherche lance la recherche. L’effacement compte les traces, exports et temporaires supprimés et signale les fichiers inconnus. L’échec du second renommage annule le premier. En-tête resserré sur petit écran.
- 2026-12-30 — Après corrections, `SANS_HTTP=1 tests/run.sh ai_act_ux_sessions` passe sur Python 3.9.6 et 3.14.7 avec gestionnaire HTTP en mémoire et doublure de qmd. Vérifications incluses des refus, rechargements, abandons, délais, temporaires après arrêt brutal et reprise d’export après panne simulée. Hors session, 20 rendus A et 22 rendus B identiques octet pour octet à HEAD. Ruff, ShellCheck et `git diff --check` passent. Restent à rejouer les suites complètes, le serveur sur port local et les parcours au navigateur avec qmd réel, dont l’en-tête à 375 px. Aucun accès au jeu scellé, aucune passation humaine.
- 2026-12-30 — Écrit par GPT Astra (`gpt-6.3-astra`, par `codex`, sans réseau) en deux passes, relu et rejoué par le coordinateur : 17 suites vertes, serveur sur port local compris ; sessions complètes en A et en B dans Chromium avec le vrai qmd et des tâches inventées (refus, brouillon conservé après recherche, passage, synthèse et rechargement, remise, abstention, abandon à l'arrêt), export puis effacement ; en-tête sur une ligne à 375 px. Limites : une conclusion qui contient une barre oblique isolée (« /b ») est refusée comme un lien ; aucun lecteur n'a encore utilisé une session.
