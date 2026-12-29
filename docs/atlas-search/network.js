// The short labels and positions belong to this small example, not to the wiki format.
// Edges come from the wiki itself. Index and log are navigation, not subject pages.
const layout = [
  ["projets/atlas", "Atlas", 50, 47],
  ["acteurs/alpha", "Alpha", 29, 14],
  ["acteurs/beta", "Beta", 71, 14],
  ["concepts/remises", "Remises", 13, 47],
  ["concepts/controle-qualite", "Contrôle qualité", 87, 47],
  ["sources/atlas/atlas-comite-2026-04-23", "Compte rendu", 29, 80],
  ["sources/atlas/atlas-rapport-t1-2026", "Rapport T1", 71, 80]
];
const nodes = new Map();
const edges = [];

function buildNetwork(wiki) {
  for (const [slug, label, x, y] of layout) {
    const node = element("div", "");
    node.className = "node";
    node.dataset.kind = slug.split("/")[0];
    node.style.left = x + "%";
    node.style.top = y + "%";
    const category = select('.legend [data-kind="' + node.dataset.kind + '"]');
    const button = element("button", "");
    button.setAttribute("aria-label", "Show links for " + label + ", " + category.textContent);
    button.append(category.querySelector("svg").cloneNode(true));
    button.onclick = () => selectNode(slug);

    const link = element("a", "");
    link.href = "#wiki/" + slug;
    link.setAttribute("aria-label", "Open " + label + " in Wiki");
    const name = element("span", label);
    name.lang = "fr";
    link.append(name, select("#open-page svg").cloneNode(true));
    node.append(button, link);
    select("#map").append(node);
    nodes.set(slug, {label, button, x, y, links: new Set()});
  }

  for (const [slug, node] of nodes) {
    for (const target of wiki[slug].links) {
      const other = nodes.get(target);
      if (!other || node === other || node.links.has(target)) continue;
      node.links.add(target);
      other.links.add(slug);
      const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
      // Route opposite outer nodes around the project in the middle.
      const bend = node.x + other.x === 100 && node.y + other.y === 94
        ? "Q " + node.x + " " + other.y : "L";
      path.setAttribute("d", ["M", node.x, node.y, bend, other.x, other.y].join(" "));
      select("#edges").append(path);
      edges.push({path, slug, target});
    }
  }
}

function selectNode(slug) {
  if (!nodes.has(slug)) slug = "projets/atlas";
  const current = nodes.get(slug);
  networkLink.href = "#network/" + slug;
  if (location.hash !== networkLink.hash) history.replaceState(null, "", networkLink.hash);
  for (const [id, node] of nodes) {
    node.button.setAttribute("aria-pressed", String(id === slug));
    node.button.classList.toggle("unrelated", id !== slug && !current.links.has(id));
  }
  for (const edge of edges) {
    edge.path.classList.toggle("direct", edge.slug === slug || edge.target === slug);
  }

  select("#selection h2").textContent = pages[slug].title;
  select("#open-page").href = "#wiki/" + slug;
  const neighbours = select("#neighbours");
  neighbours.replaceChildren(current.links.size + " linked pages · ");
  for (const id of current.links) {
    const link = element("a", nodes.get(id).label);
    link.lang = "fr";
    link.href = "#wiki/" + id;
    if (neighbours.childElementCount) neighbours.append(", ");
    neighbours.append(link);
  }
}
