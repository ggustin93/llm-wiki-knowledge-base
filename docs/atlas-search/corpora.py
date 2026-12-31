"""The two corpora of the demo: the fictional Atlas archive and the AI Act pilot. Python 3.9+.

A corpus is a dictionary: `pages` of a wiki, source `documents` cut into searchable sections, `texts` for
index.html and `settings` for the scripts. Pages and sections are data: the scripts only ever show them as text.
"""
import math
import re
import sys
from html import escape
from pathlib import Path

HERE = Path(__file__).resolve().parent
EXAMPLE = HERE.parent / "example"
PILOT = HERE.parent / "ai-act-ux"
ATLAS_FILES = ("atlas-comite-2026-04-23.md", "atlas-rapport-t1-2026.md")
ATLAS_PAGES = (
    "projets/atlas", "index", "acteurs/alpha", "acteurs/beta",
    "concepts/controle-qualite", "concepts/remises",
    "sources/atlas/atlas-rapport-t1-2026", "sources/atlas/atlas-comite-2026-04-23", "log",
)
# The short labels and positions belong to this small example, not to the wiki format.
ATLAS_LAYOUT = (
    ("projets/atlas", "Atlas", 50, 47),
    ("acteurs/alpha", "Alpha", 29, 14),
    ("acteurs/beta", "Beta", 71, 14),
    ("concepts/remises", "Remises", 13, 47),
    ("concepts/controle-qualite", "Contrôle qualité", 87, 47),
    ("sources/atlas/atlas-comite-2026-04-23", "Compte rendu", 29, 80),
    ("sources/atlas/atlas-rapport-t1-2026", "Rapport T1", 71, 80),
)


def kind(group, name=None, icon=None):
    """A category of pages: its heading, then its name and icon in the network."""
    return {"group": group, "name": name, "icon": icon}


def read_page(root, slug):
    path = root / (slug + ".md")
    if path.resolve() != path:
        raise ValueError(f"Expected a regular page, not a symbolic link: {slug}")
    meta, _, body = path.read_text(encoding="utf-8").partition("\n---\n")
    title = re.search(r'''^title: *(["']?)(.+)\1 *$''', meta, re.MULTILINE)
    if not title:
        raise ValueError(f"No title in the front matter of {slug}")
    return {"title": title[2], "body": body.strip(), "kind": slug.split("/")[0] if "/" in slug else "other",
            "links": re.findall(r"\[\[([^|#\]]+)", body)}


def cite(pages, documents):
    """Note on each passage the pages that cite it, once each, in the order of the wiki, and return the documents.

    As in wiki.js, a citation names a passage by its anchor or, without one, by its title. Any other is a
    citation of the whole document, noted there and never on one of its passages.
    """
    targets = {}
    for doc in documents:
        targets[doc["path"], None] = doc
        for section in doc["sections"]:
            targets[doc["path"], section["id"]] = targets[doc["path"], section["title"]] = section
    for target in targets.values():
        target["cited"] = []
    for slug, page in pages.items():
        for path, anchor, label in re.findall(r"\[\[([^|#\]]+)(?:#([^|\]]+))?(?:\|([^\]]+))?\]\]", page["body"]):
            target = targets.get((path, anchor + ".md" if anchor else label))
            if not target and not anchor:
                target = targets.get((path, None))
            if target and slug not in target["cited"]:
                target["cited"].append(slug)
    return documents


def atlas_documents():
    documents = []
    for filename in ATLAS_FILES:
        path = EXAMPLE / "conversions" / "atlas" / filename
        if path.resolve() != path:
            raise ValueError("Expected a regular Atlas source")
        header, *parts = path.read_text(encoding="utf-8").split("\n## ")
        sections = []
        for number, part in enumerate(parts, 1):
            title, body = part.strip().split("\n", 1)
            sections.append({"id": f"{path.stem}-{number}.md", "title": title, "body": body.strip()})
        documents.append({"slug": path.stem, "path": "raw/md/atlas/" + path.stem,
                          "title": header.split("\n# ")[1].splitlines()[0], "sections": sections})
    return documents


def atlas():
    pages = {slug: read_page(EXAMPLE / "wiki", slug) for slug in ATLAS_PAGES}
    return {
        "collection": "atlas",
        "results": 3,
        "pages": pages,
        "documents": cite(pages, atlas_documents()),
        "texts": {
            "name": "Atlas", "title": "Atlas · Document search", "lang": "fr",
            "documents": "Documents", "library": "2 documents",
            "sources": "Source documents", "search": "Search source documents",
            "footer": "Fictional project archive · Local search with qmd", "intro": "", "notice": "", "source_notice": "",
        },
        "settings": {
            "name": "Atlas", "lang": "fr", "home": "projets/atlas", "units": dict.fromkeys(("hybrid", "semantic", "keyword"), "section"),
            "guide": "Open a section to read it in its document and see the wiki pages that cite it.",
            "nearest": "The nearest sections are always shown, even when none answers.",
            "examples": ["Which delivery deadline was approved?", "29 mai 2026", "contrôle qualité"],
            "hints": {
                "hybrid": "Search by meaning and keywords. Try a question, date or phrase.",
                "semantic": "Search by meaning, even across languages.",
                "keyword": "Find words that appear in the French documents.",
            },
            "noKeyword": "No keyword matches. Switch to Hybrid or try a French phrase.",
            "kinds": {
                "projets": kind("Projects", "Project", "folder"),
                "acteurs": kind("Organisations", "Organisation", "building"),
                "concepts": kind("Concepts", "Concept", "concept"),
                "sources": kind("Sources", "Source", "file"),
                "other": kind("Navigation"),
            },
            "layout": [dict(zip(("slug", "label", "x", "y"), node)) for node in ATLAS_LAYOUT],
        },
    }


def ring(slugs):
    """Place pages clockwise on an ellipse, one row per page on each side, as percentages of the map.

    No three pages are aligned, and names go outwards, each on its own row: links stay clear of both.
    """
    count, nodes = len(slugs), []
    for i, slug in enumerate(slugs):
        row = min(i, count - i)
        height = 2 * row / count  # 0 at the top, 1 at the bottom
        reach = 50 * math.sqrt(1 - (2 * height - 1) ** 2)
        if row == 0:
            side, x = "top", 50
        elif 2 * row == count:
            side, x = "bottom", 50
        elif i == row:
            side, x = "right", 50 + reach
        else:
            side, x = "left", 50 - reach
        nodes.append({"slug": slug, "x": x, "y": 100 * height, "side": side})
    return nodes


def notice(points, text):
    """One line that stays in view. The browser opens the rest on demand, without a script."""
    return (f'<details class="notice"><summary>{escape(" · ".join(points))} · <span>Scope and limits</span></summary>'
            f"<p>{escape(text)}</p></details>")


def intro(pages):
    """What the demo is for, above the search field, with a page to start from if the wiki has it."""
    start = "roles/deployer"
    link = f' <a href="#wiki/{start}">Start with the duties of deployers</a>' if start in pages else ""
    return ('<div class="intro"><h2>Explore the EU AI Act through a linked wiki</h2>'
            "<p>Read AI-written summaries by role or topic, then check each statement against the legal text."
            f"{link}</p></div>")


def ai_act_pages(base):
    """The wiki of the base in the order of its index. A title is the page's own “# ” heading."""
    wiki = base.resolve() / "wiki"
    links = [p for p in (wiki, *wiki.rglob("*")) if p.is_symlink()]
    if links:
        raise ValueError(f"Refused a symbolic link: {links[0]}")
    slugs = sorted(p.relative_to(wiki).with_suffix("").as_posix() for p in wiki.rglob("*.md"))
    index = read_page(wiki, "index")
    pages = {}
    for slug in dict.fromkeys(["index", *(s for s in index["links"] if s in slugs), *slugs]):
        page = pages[slug] = read_page(wiki, slug)
        if page["body"].startswith("# "):
            title, _, body = page["body"].partition("\n")
            page.update(title=title[2:].strip(), body=body.strip())
        if "/" not in slug and slug not in ("index", "log"):
            page["kind"] = "scope"
    return pages


def ai_act(base, extract=None):
    """The wiki of a base over the frozen extract. Its raw/ folder is never read."""
    sys.path[:0] = [str(PILOT / "lecteur"), str(PILOT)]  # absent with python3 -I
    from extraire import nom_fichier
    from serve import EXTRAIT, Extrait  # the pilot's reader, which names each passage

    law = Extrait(extract or EXTRAIT)
    kinds = {
        "scope": kind("Scope", "Scope", "folder"),
        "roles": kind("Roles", "Role", "building"),
        "topics": kind("Topics", "Topic", "concept"),
        "sources": kind("Article summaries", "Article summary", "file"),
        "other": kind("Navigation"),
    }
    pages = ai_act_pages(base)
    for page in pages.values():
        if page["kind"] not in kinds:
            page["kind"] = "other"

    documents = []
    for unit in law.unites.values():
        slug = nom_fichier(unit)[:-len(".md")]
        sections = [{"id": p["id"] + ".md", "title": law.libelles[p["id"]].replace("ANNEX", "Annex", 1),
                     "body": p["texte"], "level": law.niveaux[p["id"]]} for p in unit["passages"]]
        documents.append({"slug": slug, "path": "raw/md/" + slug, "sections": sections,
                          "title": f"{unit['numero'].replace('ANNEX', 'Annex')}: {unit['titre']}"})

    subjects = [slug for slug, page in pages.items() if page["kind"] != "other"]
    if not subjects:
        raise ValueError(f"No page about a role, a topic or an article in {base}/wiki")
    # “Article 6: Classification rules…” is “Article 6” in the network.
    layout = [{**node, "label": pages[node["slug"]]["title"].split(": ")[0]} for node in ring(subjects)]
    version = f"Consolidated version of {law.version}"
    limits = (f"The extract contains {law.perimetre()} only: absence from it says nothing about the rest of the law. "
              "Consolidated text is for documentation: only the text published in the Official Journal is authentic.")
    origin = "The wiki was written by a language model and is not legal advice."
    return {
        "collection": "ai-act",
        "results": 10,
        "pages": pages,
        "documents": cite(pages, documents),
        "texts": {
            "name": "AI Act", "title": "AI Act · Passage search", "lang": "en-GB",
            "documents": "Legal text", "library": "Legal text",
            "sources": "Legal text", "search": "Search the legal text",
            "footer": "AI Act extract and trial wiki · Local search with qmd",
            "intro": intro(pages),
            "notice": notice((version, "Partial extract", "Wiki not reviewed by a human"), f"{limits} {origin}"),
            "source_notice": notice((version, "Partial extract"), limits),
        },
        "settings": {
            "name": "AI Act", "lang": "en-GB", "home": "index",
            # A vector search returns neighbours for any query, even an unrelated one.
            "units": {"hybrid": "nearest passage", "semantic": "nearest passage", "keyword": "passage"},
            "guide": "Open a passage to read it in context and see the wiki pages that cite it.",
            "nearest": "The nearest passages are always shown, even when none answers.",
            "examples": ["Which systems count as high-risk?", "How long must logs be kept?", "emotion recognition"],
            "hints": {
                "hybrid": "Search the legal text by meaning and keywords. Try a question or a term.",
                "semantic": "Search the legal text by meaning, even without its exact words.",
                "keyword": "Find words that appear in the legal text.",
            },
            "noKeyword": "No keyword matches. Switch to Hybrid or try fewer words.",
            "kinds": kinds,
            "layout": layout,
        },
    }
