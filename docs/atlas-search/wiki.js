// Only the Markdown constructs used by the two wikis. No HTML interpretation.
const searchView = select("#search-view");
const wikiView = select("#wiki-view");
const browser = select("#page-browser");
const filter = browser.querySelector("input");
const pageList = select("#page-list");
let category;
let limit;
let catalogue;
const pageBody = select("#page");
const wikiLink = select(".views a[href='#wiki']");
const searchLink = select(".views a[href='#search']");
const networkLink = select(".views a[href='#network']");
const networkView = select("#network-view");
let pages;
let previousView;
const offsets = new Map();

function filterPages() {
  const terms = fold(filter.value).trim().split(/\s+/);
  const matches = catalogue.filter(([, page]) =>
    (!category || category === page.kind) && terms.every(term => page.searchable.includes(term)));
  const visible = matches.slice(0, limit);
  pageList.replaceChildren();
  for (const [kind, {group: name}] of Object.entries(corpus.kinds)) {
    const group = visible.filter(([, page]) => page.kind === kind);
    if (!group.length) continue;
    pageList.append(element("h3", name));
    for (const [slug, page] of group) {
      const link = element("a", page.title);
      link.lang = corpus.lang;
      link.href = "#wiki/" + slug;
      if (link.hash === wikiLink.hash) link.setAttribute("aria-current", "page");
      link.onclick = () => browser.close();
      pageList.append(link);
    }
  }
  if (!matches.length) pageList.append(element("p", "No pages found. Try a shorter title."));
  if (matches.length > limit) {
    const more = element("button", "Show more pages");
    more.onclick = () => {
      const next = limit;
      limit += 30;
      filterPages();
      pageList.querySelectorAll("a")[next].focus();
    };
    pageList.append(more);
  }
  browser.querySelector("[role=status]").textContent =
    (visible.length < matches.length ? visible.length + " of " : "") +
    matches.length + (matches.length === 1 ? " page" : " pages");
}

function browse(kind) {
  category = kind;
  select("#browse-title").textContent = corpus.kinds[kind]?.group || "Browse pages";
  select(".browse-info button").hidden = !kind;
  filter.value = "";
  resetFilter();
  if (!browser.open) browser.showModal();
  filter.focus();
}

function resetFilter() {
  pageList.scrollTop = 0;
  limit = 30;
  filterPages();
}
filter.oninput = resetFilter;
select("#browse").onclick = select(".browse-info button").onclick = () => browse();
browser.querySelector("header button").onclick = () => browser.close();
document.addEventListener("keydown", event => {
  if (wikiView.hidden || reader.open || event.isComposing) return;
  if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === "k") {
    event.preventDefault();
    browse();
  } else if (browser.open && (event.target === filter || pageList.contains(event.target))) {
    const links = [...pageList.querySelectorAll("a, button")];
    const i = links.indexOf(event.target);
    if (event.key === "Enter" && event.target === filter) links[0]?.click();
    if (event.key !== "ArrowDown" && event.key !== "ArrowUp") return;
    event.preventDefault();
    if (event.key === "ArrowDown") links[i + 1]?.focus();
    else (links[i - 1] || filter).focus();
  }
});

function breadcrumbs(slug) {
  const trail = select("#breadcrumbs");
  const {kind, title} = pages[slug];
  const current = element("span", nodes.get(slug)?.label || title);
  current.lang = corpus.lang;
  current.setAttribute("aria-current", "page");
  trail.replaceChildren();
  if (slug !== "index") {
    const index = element("a", "Index");
    index.href = "#wiki/index";
    trail.append(index);
    if (kind !== "other") {
      const group = element("button", corpus.kinds[kind].group);
      group.setAttribute("aria-haspopup", "dialog");
      group.onclick = () => browse(kind);
      trail.append(group);
    }
  }
  trail.append(current);
}

function wikiReference(target, label) {
  if (Object.hasOwn(pages, target)) {
    const link = element("a", label || pages[target].title);
    link.href = "#wiki/" + target;
    return link;
  }
  // An anchor names the exact passage. Without one, the label may be the title of a section.
  const [path, anchor] = target.split("#");
  const doc = documents.find(d => d.path === path);
  const section = doc?.sections.find(s => anchor ? s.id === anchor + ".md" : s.title === label);
  if (!doc || (anchor && !section)) return document.createTextNode(label || target);
  const button = element("button", (label || doc.title).replace(/^Projet Atlas · /, ""));
  button.className = "citation";
  button.setAttribute("aria-haspopup", "dialog");
  button.dataset.document = doc.slug;
  if (section) button.dataset.section = section.id;
  button.onclick = () => openDocument(doc, section, button);
  return button;
}

function inline(node, text) {
  text = text.replaceAll(" \u2014 ", " · ");
  const pattern = /\[\[([^|\]]+)(?:\|([^\]]+))?\]\]|\*\*(.+?)\*\*|`([^`]+)`|\[([^\]]+)\]\((https:\/\/eur-lex\.europa\.eu\/[^)\s]+)\)/g;
  let start = 0;
  for (const match of text.matchAll(pattern)) {
    const [token, target, label, bold, code, title, address] = match;
    node.append(text.slice(start, match.index));
    if (target) node.append(wikiReference(target, label));
    else if (address) node.append(Object.assign(element("a", title), {href: address, rel: "noreferrer"}));
    else node.append(element(bold ? "strong" : "code", bold || code));
    start = match.index + token.length;
  }
  node.append(text.slice(start));
}

// A click during a preview shares the same request. Failed loads can be retried.
function readPage(slug) {
  const page = pages[slug];
  if (!page.request) {
    page.request = loadJSON("/wiki/" + slug).then(body => {
      page.body = body;
      return body;
    }).catch(error => {
      delete page.request;
      throw error;
    });
  }
  return page.request;
}

// Any other sign is the number of an ordered list.
const blocks = {p: "p", "##": "h2", "###": "h3", ">": "blockquote", "-": "ul"};

async function showPage(slug) {
  const page = pages[slug];
  breadcrumbs(slug);
  const heading = element("h1", page.title);
  heading.tabIndex = -1;
  pageBody.replaceChildren(heading);
  if (!page.body) {
    const message = element("p", "Loading…");
    message.lang = "en";
    pageBody.append(message);
    try {
      await readPage(slug);
    } catch {
      message.textContent = "Could not load this page. Reload to try again.";
      return;
    }
    if (!heading.isConnected) return;
    message.remove();
  }
  for (const block of page.body.split("\n\n")) {
    const [marker, sign] = block.match(/^(###?|>|-|\d+\.) /) || ["", "p"];
    const node = document.createElement(blocks[sign] || "ol");
    if (node.matches("ul, ol")) {
      for (const line of block.split("\n")) {
        inline(node.appendChild(document.createElement("li")), line.replace(/^(-|\d+\.) /, ""));
      }
    } else {
      inline(node, block.slice(marker.length));
    }
    pageBody.append(node);
  }
}

// The first citation of a passage or of a whole document, marked with the sentence around it.
function markCitation(cites) {
  const citation = [...pageBody.querySelectorAll(".citation")]
    .find(({dataset}) => cites === (dataset.section || dataset.document));
  if (!citation) return;
  const block = citation.parentElement;
  block.className = "target";
  block.tabIndex = -1;
  citation.setAttribute("aria-current", "location");
  return {citation, block};
}

async function switchView() {
  // A “Cited in” link names the citation to show: #wiki/<page>?cites=<passage or document>.
  const [, view = "search", slug, cites] =
    location.hash.match(/^#(wiki|network)(?:\/([^?]*)(?:\?cites=(.*))?)?$/) || [];
  const passage = history.state;
  const page = Object.hasOwn(pages, slug) ? slug : corpus.home;
  const key = view === "wiki" ? page : view;
  if (reader.open) reader.close();
  if (browser.open) browser.close();
  if (previousView && previousView !== key) offsets.set(previousView, window.scrollY);
  let shown;
  if (view === "network") {
    selectNode(page);
  } else if (view === "wiki") {
    if (slug !== page) history.replaceState(null, "", "#wiki/" + page);
    wikiLink.href = "#wiki/" + page;
    networkLink.href = "#network/" + (nodes.has(page) ? page : centre.slug);
    shown = showPage(page);
  }
  if (previousView !== key) showPanel(view, key);
  const {hash} = location;
  await shown;
  if (location.hash !== hash) return;
  const target = markCitation(cites);
  if (passage) reopen(passage);
  else if (target) {
    target.block.focus({preventScroll: true});
    target.citation.scrollIntoView({block: "center"});
  }
}

function showPanel(view, key) {
  for (const [link, panel] of [[searchLink, searchView], [wikiLink, wikiView], [networkLink, networkView]]) {
    panel.hidden = panel.id !== view + "-view";
    if (panel.hidden) link.removeAttribute("aria-current");
    else link.setAttribute("aria-current", "page");
  }
  const heading = select("#" + view + "-view h1");
  document.title = heading.textContent + " · " + corpus.name;
  if (previousView) heading.focus({preventScroll: true});
  previousView = key;
  window.scrollTo(0, offsets.get(key) || 0);
}

history.scrollRestoration = "manual";
Promise.all([documentsReady, loadJSON("/wiki")]).then(([, data]) => {
  pages = data;
  for (const [slug, page] of Object.entries(pages)) {
    const source = documents.find(doc => slug === "sources/atlas/" + doc.slug);
    page.title = source ? source.title : page.title.replace(/^Atlas \u2014 /, "");
    page.searchable = fold(page.title + " " + slug.split("/").pop());
  }
  // Keep the order stable when the next batch contains pages from earlier groups.
  const entries = Object.entries(pages);
  catalogue = Object.keys(corpus.kinds).flatMap(kind => entries.filter(([, page]) => page.kind === kind));
  buildNetwork(pages);
  window.addEventListener("hashchange", switchView);
  return switchView();
}).catch(() => {
  statusLine.textContent = "Reload to retry";
});
