# 04 : Ingérer l’AI Act dans une base isolée

Status: ready-for-agent
Level: complex
Seams: Conversion de l’extrait, lint du wiki, contrôle des citations et journal de préparation
Blocked by: 02

**What to build:** Un lecteur peut consulter des synthèses par rôle et par sujet, puis contrôler les affirmations dans l’extrait daté. Un réviseur peut retracer les choix et les ressources engagées.

- [ ] Vérifier le manifeste de scellement avant ingestion. Créer une base d’essai hors dépôt, renseigner son contexte et confier l’ingestion à un agent neuf sans accès aux questions ni au corrigé.
- [ ] Normaliser le corpus figé en Markdown, puis contrôler les conversions contre les identifiants, listes et exceptions du ticket 01. Utiliser uniquement un index dédié et garder la base privée et l’index global intacts.
- [ ] Suivre la procédure d’ingestion du projet. Relier les pages de sources, de rôles et de sujets au catalogue, aux autres pages et aux passages exacts. Signaler les renvois hors extrait et toute ambiguïté au réviseur.
- [ ] Contrôler manuellement chaque affirmation et sa citation, en particulier les exceptions. Obtenir un lint sans erreur et consigner les corrections et les limites restantes.
- [ ] Conserver les versions, les traces, les appels, les jetons, les encodages et les minutes de relecture par étape. Distinguer les coûts communs aux deux parcours du travail propre au wiki et signaler les mesures inconnues.
