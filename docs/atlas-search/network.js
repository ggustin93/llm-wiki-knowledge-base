// Labels and positions come with the corpus. Edges come from the wiki itself.
// Index and log are navigation, not subject pages. The first page is the one selected by default.
const [centre] = corpus.layout;
const nodes = new Map();
const edges = [];

// Keep each line clear of the other circles.
function bend(node, other) {
  if (node.side) { // On the ellipse, lines curve towards the centre.
    const inwards = axis => (node[axis] + other[axis]) * .2 + 30;
    return "Q " + inwards("x") + " " + inwards("y");
  }
  // Route opposite outer nodes around the page in the middle.
  return node.x + other.x === 2 * centre.x && node.y + other.y === 2 * centre.y
    ? "Q " + node.x + " " + other.y : "L";
}

function buildNetwork(wiki) {
  for (const [kind, {name, icon}] of Object.entries(corpus.kinds)) {
    if (!icon) continue;
    const item = element("span", name);
    item.dataset.kind = kind;
    item.prepend(select("#open-page svg").cloneNode(true));
    item.querySelector("use").setAttribute("href", "#" + icon);
    select(".legend").append(item);
  }
  select("#map").style.setProperty("--count", corpus.layout.length);
  for (const {slug, label, x, y, side} of corpus.layout) {
    const node = element("div", "");
    node.className = "node";
    node.dataset.kind = wiki[slug].kind;
    if (side) node.dataset.side = side;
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
    name.lang = corpus.lang;
    link.append(name, select("#open-page svg").cloneNode(true));
    node.append(button, link);
    select("#map").append(node);
    nodes.set(slug, {label, button, x, y, side, links: new Set()});
  }

  for (const [slug, node] of nodes) {
    for (const target of wiki[slug].links) {
      const other = nodes.get(target);
      if (!other || node === other || node.links.has(target)) continue;
      node.links.add(target);
      other.links.add(slug);
      const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
      path.setAttribute("d", ["M", node.x, node.y, bend(node, other), other.x, other.y].join(" "));
      select("#edges").append(path);
      edges.push({path, slug, target});
    }
  }
}

function selectNode(slug) {
  if (!nodes.has(slug)) slug = centre.slug;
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
  neighbours.replaceChildren(count(current.links.size, "linked page") + (current.links.size ? " · " : ""));
  for (const id of current.links) {
    const link = element("a", nodes.get(id).label);
    link.lang = corpus.lang;
    link.href = "#wiki/" + id;
    if (neighbours.childElementCount) neighbours.append(", ");
    neighbours.append(link);
  }
}
