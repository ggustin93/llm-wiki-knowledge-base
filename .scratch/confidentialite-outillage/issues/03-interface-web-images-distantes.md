# 03 : Interface web : une page ne charge plus d'image distante

Status: needs-info
Level: sensitive
Seams: suite `sanitize_html` de `tests/run.sh`
Blocked by: None (attend la décision de l'humain)

**What to build:** ouvrir une page du wiki dans l'interface web ne fait aucune requête vers un serveur tiers. Aujourd'hui le filtre HTML garde les adresses `http` et `https` dans tous les attributs, images comprises : une page peut faire charger une image distante au navigateur du lecteur, ce qui signale la lecture à l'extérieur. L'en-tête du filtre dit pourtant que le HTML d'une page ne peut « rien exécuter ni charger », et le README décrit cette limite.

**Décision attendue de l'humain :** bloquer les ressources distantes (recommandé : un wiki de documents privés cite ses images par leur chemin local), ou garder le comportement et corriger seulement l'en-tête du filtre. Ce ticket décrit la première option.

Question ouverte à trancher pendant le travail : les images écrites en Markdown (`![…](https://…)`) passent-elles par ce filtre, ou seulement le HTML écrit dans la page ? Les deux doivent être couverts.

- [ ] La décision de l'humain est consignée sous `## Comments`.
- [ ] Un test donne au filtre une image, une source vidéo ou audio et une affiche dont l'adresse est distante, en HTML et en Markdown, et vérifie qu'aucune adresse distante ne reste dans un attribut qui charge une ressource ; il échoue sur le code actuel.
- [ ] Les liens cliquables vers un site externe restent.
- [ ] Les images locales du wiki s'affichent toujours.
- [ ] L'en-tête du filtre, `AGENTS.md` (règle sur le HTML d'une page) et la limite du README disent ce que le filtre fait désormais.
- [ ] Le lecteur d'une page voit qu'une image a été retirée, ou le lint la signale à l'écriture : l'un des deux, choisi et dit dans le rapport.
- [ ] `tests/run.sh` passe ; la partie Quartz réelle (`--quartz site`) est lancée une fois si la machine le permet, sinon le rapport le dit.
