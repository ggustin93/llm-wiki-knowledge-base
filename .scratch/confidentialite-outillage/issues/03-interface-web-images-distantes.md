# 03 : Interface web : une page ne charge plus d'image distante

Status: ready-for-agent
Level: sensitive
Seams: suite `sanitize_html` de `tests/run.sh`
Blocked by: None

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

## Comments

2026-12-27 — Décision de l’humain : bloquer les ressources distantes des pages du wiki. Conserver les liens cliquables externes et les images locales.

Les images Markdown passent par le filtre avant les transformations de Quartz. Une mention visible reprend le texte alternatif disponible, sans nouvelle catégorie de lint. Le filtre HTML contrôle aussi les inclusions produites par Quartz.

Un nœud image de Mermaid peut encore produire une adresse distante dans le navigateur. La Content Security Policy placée avant les ressources de chaque page bloque ce chargement, même si l’adresse reste dans le SVG. Le navigateur signale une violation de la directive `img-src`. Les liens externes restent cliquables et le rechargement à chaud utilise le port WebSocket local de Quartz.

2026-12-28 — Relu par le coordinateur (`df09485`, `5ae2f21`). Essai avec un second serveur local dans le rôle du tiers : sans la politique, il reçoit la requête du nœud image de Mermaid ; avec elle, aucune. Rendu identique avec et sans la politique à 700 et 1200 px. Recherche, aperçu, mode sombre, rechargement à chaud et redirections vérifiés dans un navigateur.
