# 05 : Pilote : wiki d'abord ou recherche directe

Status: ready-for-agent
Level: complex
Seams: artefacts publiés relus par la suite du ticket 01 ; index qmd propre à la base d'essai
Blocked by: 04

**What to build:** un lecteur trouve, pour les mêmes questions, les réponses de deux parcours et leurs traces : celui de la section « Query » d'`AGENTS.md` (index, pages du wiki, puis sources) et la recherche directe dans les conversions. Il y lit combien de fois l'agent s'est arrêté au wiki sans lire le passage de la source, et ce que cela a coûté en justesse.

Règles du pilote :

- un index qmd propre à la base d'essai (index local au projet ou index nommé) ; vérifier d'abord que cet isolement tient, sinon s'arrêter et le dire. Jamais `scripts/setup.sh`, ni `qmd update` ou `qmd embed` sur l'index global ;
- une question par session, ou un ordre tiré au sort et consigné : dans l'exemple Atlas, la lecture faite pour une question avait donné d'avance la réponse à une autre ;
- l'agent qui répond ne reçoit ni le corrigé ni les réponses de l'autre parcours ;
- modèle, réglages connus, version de qmd et date de l'index consignés.

Pour chaque question et chaque parcours : fichiers ouverts dans l'ordre, recherches lancées, passage attendu lu ou non avant la réponse, réponse, citations, verdict de justesse, verdict d'appui des citations.

- [ ] Les deux parcours ont tourné sur toutes les questions du ticket 04, dans les deux langues.
- [ ] Un tableau par parcours donne les comptes : réponses justes, citations qui portent le fait, réponses données à des questions sans réponse, refus de questions qui en ont une, arrêts au wiki sans lecture de la source.
- [ ] Les proportions sont accompagnées de leur intervalle de Wilson ; la différence entre parcours est donnée sur les paires de questions (comptes discordants), sans conclure au-delà de ce que 12 à 16 questions par langue permettent.
- [ ] Le rappel de la recherche est compté selon la définition de `docs/served-rag.md` : le passage attendu, les pages qui ne font que citer son emplacement étant comptées à part.
- [ ] La notation est faite par un lecteur qui ne sait pas de quel parcours vient la réponse, ou le guide dit que ce n'était pas le cas.
- [ ] Le guide, en anglais, donne les limites sans les atténuer, et `docs/served-rag.md` renvoie aux résultats là où il décrit l'évaluation.
- [ ] Le README remplace « nothing measured » par ce qui a été mesuré, avec ses nombres, et garde la liste de ce qui ne l'est pas.
