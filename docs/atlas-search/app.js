// corpus comes from corpora.py: names, examples, categories and network layout.
const select = selector => document.querySelector(selector);
const input = select("textarea");
const statusLine = select(".modes [role=status]");
const suggestions = select("#suggestions");
const results = select("#results");
const intro = select(".intro");
const reader = select("dialog[aria-labelledby=reader-title]");
const article = select("article");
let mode = "hybrid";
let activeRequest;
let documents = [];

function element(tag, value) {
  const node = document.createElement(tag);
  node.textContent = value;
  return node;
}

function count(number, noun) {
  return number + " " + noun + (number === 1 ? "" : "s");
}

function action(text, onClick) {
  const button = element("button", text);
  button.append(select(".submit svg").cloneNode(true));
  button.onclick = onClick;
  return button;
}

function showExamples(message) {
  suggestions.hidden = false;
  select("#suggestions p").textContent = message || corpus.hints[mode];
  select("#suggestions div").replaceChildren(...corpus.examples.map(text => action(text, () => {
    input.value = text;
    search();
  })));
}

// Compare complete words, preserving the original spelling and accents on screen.
const words = /[\p{L}\p{N}][\p{L}\p{M}\p{N}]*/gu;
const fold = word => word.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();
const common = new Set(("a au aux avec ce ces d de des du en et la le les l ou pour un une the and of to in is on "
  + "are as at be by can do does for has have how if it its must or that this what when where which who with").split(" "));

function queryTerms(query) {
  const tokens = (query.match(words) || []).map(fold);
  const keywords = tokens.filter(word => !common.has(word));
  return new Set(keywords.length ? keywords : tokens);
}

function highlight(node, terms) {
  const text = node.textContent;
  let start = 0;
  const fragments = [];
  for (const match of text.matchAll(words)) {
    if (!terms.has(fold(match[0]))) continue;
    fragments.push(text.slice(start, match.index), element("mark", match[0]));
    start = match.index + match[0].length;
  }
  if (fragments.length) node.replaceChildren(...fragments, text.slice(start));
}

function preview(body, terms) {
  const candidates = body.split("\n\n").flatMap(block => {
    if (!block.startsWith("|")) return [block];
    return block.split("\n").filter((_, i) => i !== 1)
      .map(row => row.slice(1, -1).trim().replace(/\s*\|\s*/g, " · "));
  });
  const score = text => new Set((text.match(words) || []).map(fold).filter(w => terms.has(w))).size;
  return candidates.reduce((best, text) => score(text) > score(best) ? text : best);
}

// The documents contain prose and simple Markdown tables.
function makeTable(text) {
  const table = document.createElement("table");
  const rows = text.split("\n");
  rows.forEach((row, i) => {
    if (i === 1) return;
    const tr = table.insertRow();
    for (const cell of row.split("|").slice(1, -1)) {
      tr.append(element(i ? "td" : "th", cell.trim()));
    }
  });
  return table;
}

// Closing the reader gives the focus back to the button that opened it.
let opener;
// Only the visible ones: the hidden views change between leaving a page and coming back to it.
const openers = () => [...document.querySelectorAll("main button")].filter(button => button.offsetParent);

function openReader(button) {
  if (reader.open) return;
  opener = button;
  opener?.focus({preventScroll: true});
  reader.showModal();
}

// The pages that cite exactly this passage, or the document as a whole. Going back from one reopens the reader here.
function citedIn(label, target, position) {
  if (!pages || !target.cited.length) return "";
  const block = element("div", "");
  block.className = "cited";
  block.lang = "en";
  const list = document.createElement("ul");
  for (const slug of target.cited) {
    const link = element("a", pages[slug].title);
    link.lang = corpus.lang;
    link.href = "#wiki/" + slug + "?cites=" + (position.section || position.document);
    link.onclick = () => {
      if (link.hash !== location.hash) {
        history.replaceState({...position, opener: openers().indexOf(opener), scroll: window.scrollY}, "");
        return;
      }
      // Already at this address: the browser would not navigate.
      history.replaceState(null, "");
      switchView();
    };
    list.appendChild(document.createElement("li")).append(link);
  }
  block.append(element("h4", label), list);
  return block;
}

function openDocument(doc, selected, button, terms) {
  select("#reader-title").textContent = doc.title;
  article.replaceChildren();
  const position = {document: doc.slug, section: selected?.id, terms};
  if (!selected) article.append(citedIn("Whole document cited in", doc, position));
  for (const part of doc.sections) {
    const section = document.createElement("section");
    section.append(element("h3", part.title));
    if (part.level !== undefined) section.dataset.level = part.level;
    for (const block of part.body.split("\n\n")) {
      section.append(block.startsWith("|") ? makeTable(block) : element("p", block));
    }
    if (terms) {
      section.querySelectorAll("h3, p, td, th").forEach(node => highlight(node, terms));
    }
    if (part === selected) {
      section.className = "current";
      section.tabIndex = -1;
      section.setAttribute("aria-label", part.title);
      section.append(citedIn("Cited in", part, position));
    }
    article.append(section);
  }
  openReader(button);
  article.scrollTop = 0;
  const current = select(".current");
  current?.scrollIntoView({block: "start"});
  (current || reader.querySelector("button")).focus({preventScroll: true});
}

// Back to the passage left through one of its “Cited in” links.
function reopen({document: slug, section, terms, opener: index, scroll}) {
  const doc = documents.find(d => d.slug === slug);
  if (!doc) return;
  window.scrollTo(0, scroll);
  openDocument(doc, doc.sections.find(s => s.id === section), openers()[index], terms);
}
// Once closed by the reader, the passage does not come back on a reload.
reader.onclose = () => {
  if (!reader.open) history.replaceState(null, "");
};

const libraryTitle = select("#reader-title").textContent;
select("#library").onclick = () => {
  select("#reader-title").textContent = libraryTitle;
  article.replaceChildren(...documents.map(doc => action(doc.title, () => openDocument(doc))));
  openReader(select("#library"));
};
reader.querySelector("button").onclick = () => reader.close();

function render(id, terms) {
  const doc = documents.find(d => d.sections.some(s => s.id === id));
  if (!doc) return;
  const section = doc.sections.find(s => s.id === id);
  const result = select("#result").content.firstElementChild.cloneNode(true);
  const [, number, title] = section.title.match(/^(?:(\d+)\. )?(.+)$/);
  const source = result.querySelector(".byline span");
  source.lang = corpus.lang;
  // The title names the button. A screen reader gives the document and the excerpt as its description.
  const [name, excerpt] = result.querySelectorAll("strong, .excerpt");
  name.id = "result-" + results.childElementCount;
  source.id = name.id + "-source";
  excerpt.id = name.id + "-excerpt";
  result.setAttribute("aria-labelledby", name.id);
  result.setAttribute("aria-describedby", source.id + " " + excerpt.id);
  source.textContent = doc.title + (number ? " · § " + number : "");
  result.querySelector("strong").textContent = title;
  result.querySelector(".excerpt").textContent = preview(section.body, terms);
  result.querySelectorAll(".byline span, strong, .excerpt").forEach(node => highlight(node, terms));
  result.onclick = () => openDocument(doc, section, result, terms);
  results.append(result);
}

function reset() {
  activeRequest?.abort();
  statusLine.textContent = "";
  results.replaceChildren();
  // Typing a new search leaves the field where it is.
  if (intro && !input.value) intro.hidden = false;
  showExamples();
}

async function search() {
  const query = input.value.trim().replace(/\s+/g, " ");
  if (!query) return reset();
  input.blur();
  activeRequest?.abort();
  const controller = new AbortController();
  activeRequest = controller;
  suggestions.hidden = true;
  if (intro) intro.hidden = true;
  results.replaceChildren();
  statusLine.textContent = "Searching…";
  try {
    const response = await fetch("/search", {
      method: "POST", headers: {"Content-Type": "application/json"},
      body: JSON.stringify({mode, query}), signal: controller.signal
    });
    if (!response.ok) throw new Error();
    const matches = await response.json();
    if (controller.signal.aborted) return;
    const terms = queryTerms(query);
    const guide = element("p", mode === "keyword" ? corpus.guide : corpus.guide + " " + corpus.nearest);
    guide.tabIndex = -1;
    if (matches.length) results.append(guide);
    matches.forEach(id => render(id, terms));
    statusLine.textContent = count(matches.length, corpus.units[mode]);
    // The field lost the focus, and an example that started the search is now hidden: the results take it.
    if (matches.length && document.activeElement === document.body) guide.focus({preventScroll: true});
    if (!matches.length) showExamples(mode === "keyword"
      ? corpus.noKeyword
      : "No matches. Try another question.");
  } catch {
    if (!controller.signal.aborted) {
      statusLine.textContent = "";
      showExamples("Search unavailable. Check the local server and try again.");
    }
  }
}

select("form").onsubmit = event => {
  event.preventDefault();
  search();
};
select(".clear").onclick = () => {
  input.value = "";
  reset();
  input.focus();
};
input.oninput = reset;
input.onkeydown = event => {
  if (event.key === "Enter" && !event.isComposing) {
    event.preventDefault();
    select("form").requestSubmit();
  } else if (event.key === "Escape") {
    select(".clear").click();
  }
};
for (const button of document.querySelectorAll("[data-mode]")) {
  button.onclick = () => {
    if (mode === button.dataset.mode) return;
    select(".modes [aria-pressed=true]").setAttribute("aria-pressed", "false");
    mode = button.dataset.mode;
    button.setAttribute("aria-pressed", "true");
    search();
  };
}

async function loadJSON(path) {
  const response = await fetch(path);
  if (!response.ok) throw new Error();
  return response.json();
}

select("#library").disabled = true;
const documentsReady = loadJSON("/documents").then(data => {
  select("#library").disabled = false;
  documents = data;
  for (const doc of documents) doc.title = doc.title.replace(/^Projet Atlas \u2014 /, "");
  if (!input.value) showExamples();
});
