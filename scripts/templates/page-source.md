---
title: "<nom du fichier de la conversion, sans .md>"
type: source
sources: ["raw/md/<chemin de la conversion>.md"]
updated: AAAA-MM-JJ
---
<!-- Gabarit d'une page de synthèse (type: source). Les titres « ## » de ce fichier sont la liste des
sections que scripts/lint-wiki.sh exige, dans cet ordre : la liste n'existe qu'ici. Le reste de ce
fichier, commentaires compris, est la règle de rédaction de chaque section ; la procédure est dans
AGENTS.md, « Ingestion par lot ».

Fichier de la page : wiki/sources/ suivi du chemin de la conversion sous raw/md/, sans « .md »,
chaque partie du chemin en minuscules, sans accents, chaque suite de caractères autres que a-z et 0-9
remplacée par un tiret, sans tiret au début ni à la fin ; œ, æ et ß s'écrivent oe, ae et ss. Exemple (chemin inventé) :
raw/md/01. Étude/Annexe 2 – Budget_v1.2.md → wiki/sources/01-etude/annexe-2-budget-v1-2.md
Autres signes, même règle : « PV n°3 » → pv-n-3, « l’élève » → l-eleve.

Citation : chaque fait finit par ([[raw/md/<chemin sans .md>|<repère>]]). Le repère d'un PDF est la page,
lue dans la marque « <!-- page N --> » qui précède le passage (« p. 12 ») ; d'un pptx, la diapositive
(« diap. 4 ») ; d'un xlsx, la feuille. Sinon, ou en plus, l'article, la section ou le titre le plus
proche, écrit comme dans la source (« art. 4.1 », « Annexe I »). Un lien vers une autre page passe
par son chemin depuis sources/ ([[sources/01-etude/annexe-2-budget-v1-2]]) : des documents homonymes
existent dans des dossiers différents.

Règles de toute la page :
- Seul le document cité est la source : chaque phrase s'y retrouve, sans connaissance générale ni
  apport d'un autre document.
- Chiffres, montants, dates et codes repris mot pour mot, avec leur unité ; une date peut aussi s'écrire
  AAAA-MM-JJ, et son année se complète seulement si le même document la donne. Une valeur incohérente
  dans la source (date impossible, renvoi erroné, deux passages qui se contredisent) est reprise suivie de
  « (telle qu'écrite, incohérente) » ; une valeur seulement surprenante est reprise sans commentaire.
- Une information absente s'écrit « Non précisé dans la source » ; une section sans contenu, « Aucun ».
- Français. Un terme néerlandais s'écrit entre parenthèses à sa première occurrence, tel qu'il figure
  dans la source ou dans GLOSSARY.md ; un terme absent des deux reste en français seul. Les parenthèses
  dans le texte sont réservées à ce terme néerlandais, aux citations et à la mention d'incohérence : un sigle s'écrit « DNSH, pour Do Not Significant
  Harm », un complément entre virgules.
- Variante d'un document de référence (procédure : AGENTS.md) : Résumé en 1 à 3 phrases qui lient la
  page de référence ; Points clés réduits aux différences notables que montre le fichier des différences,
  chacune citée dans la variante ; les autres sections disent « Voir [[<page de référence>]]. »
-->

## Résumé
<!-- 3 à 5 phrases : nature du document, auteur et destinataire (organisations), objet, portée, date.
Pour une page de référence qui a des variantes, une dernière phrase les lie : « Autres versions :
[[…]], [[…]]. » -->

## Points clés
<!-- 3 à 8 puces, une idée par puce, chacune citée avec son repère. Prioriser les engagements, les
montants, les échéances et les livrables. -->

## Termes
<!-- Une puce par terme métier : « terme FR (terme NL) : définition tirée de la source ». Un terme
absent de GLOSSARY.md finit par « — nouveau » : seule la passe transverse l'ajoute au glossaire. -->

## Acteurs cités
<!-- Organisations d'abord, puis personnes. Une personne s'écrit telle que la liste « Personnes » de la
consigne la donne : forme dans le wiki, rôle ou équipe, organisation (« L.F., équipe Achats, Beta »).
Ailleurs dans la page, la forme seule suffit (« L.F. »), homonymes compris avec leur qualificatif.
Une personne absente de cette liste s'écrit par son rôle et son organisation seuls. Jamais de nom complet,
d'adresse, de téléphone ni d'e-mail, même s'ils figurent dans la source, sauf le nom complet que la liste
donne elle-même. -->

## Décisions et dates
<!-- Une puce par décision, échéance ou date, citée : « AAAA-MM-JJ ou date telle qu'écrite — ce qui est
décidé ou dû ». Une date que la source laisse vide s'écrit « date non remplie dans la source » ; un
modèle de date écrit dans la source (« xx/xx/xx ») se reprend tel quel. -->

## Images retenues
<!-- Les images gardées de ce document (« gardee »: true dans son images.json). Une puce par image :
chemin entre accents graves, ce qu'elle montre en une phrase, puis « à redessiner en Mermaid » pour un
schéma, un organigramme ou un processus. Une photographie où une personne est reconnaissable s'écrit
« non retenue, personne reconnaissable », sans la décrire. Une personne nommée dans une image s'écrit
comme dans « Acteurs cités », y compris plus tard dans un nœud Mermaid. Aucune image n'est copiée dans
wiki/. -->
