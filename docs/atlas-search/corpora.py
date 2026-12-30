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
    title = re.search(r'^title: "(.+)"$', meta, re.MULTILINE)
    if not title:
        raise ValueError(f"No title in the front matter of {slug}")
    return {"title": title[1], "body": body.strip(), "kind": slug.split("/")[0] if "/" in slug else "other",
            "links": re.findall(r"\[\[([^|#\]]+)", body)}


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
    return {
        "collection": "atlas",
        "results": 3,
        "pages": {slug: read_page(EXAMPLE / "wiki", slug) for slug in ATLAS_PAGES},
        "documents": atlas_documents(),
        "texts": {
            "name": "Atlas", "title": "Atlas · Document search", "lang": "fr",
            "documents": "Documents", "library": "2 documents",
            "sources": "Source documents", "search": "Search source documents",
            "footer": "Fictional project archive · Local search with qmd", "notice": "", "source_notice": "",
        },
        "settings": {
            "name": "Atlas", "lang": "fr", "home": "projets/atlas", "units": dict.fromkeys(("hybrid", "semantic", "keyword"), "section"),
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


def notice(*lines):
    return '<p class="notice">' + " ".join(f"<span>{escape(line)}</span>" for line in lines) + "</p>"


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
    """The wiki of a trial base over the frozen extract. Its raw/ folder is never read."""
    pilot = HERE.parent / "ai-act-ux"
    sys.path[:0] = [str(pilot / "lecteur"), str(pilot)]  # absent with python3 -I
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
    # “Article 6: Classification rules…” is “Article 6” in the network.
    layout = [{**node, "label": pages[node["slug"]]["title"].split(": ")[0]} for node in ring(subjects)]
    version = f"AI Act, consolidated version of {law.version}. Only the Official Journal text is authentic."
    extract_only = f"Extract: {law.perimetre()} only."
    origin = "Wiki pages written by a language model, with no human review."
    return {
        "collection": "ai-act",
        "results": 10,
        "pages": pages,
        "documents": documents,
        "texts": {
            "name": "AI Act", "title": "AI Act · Passage search", "lang": "en-GB",
            "documents": "Legal text", "library": "Legal text",
            "sources": "Legal text", "search": "Search the legal text",
            "footer": "AI Act extract and trial wiki · Local search with qmd",
            "notice": notice(version, f"{extract_only} {origin}"),
            "source_notice": notice(version, extract_only),
        },
        "settings": {
            "name": "AI Act", "lang": "en-GB", "home": "index",
            # A vector search returns neighbours for any query, even an unrelated one.
            "units": {"hybrid": "nearest passage", "semantic": "nearest passage", "keyword": "passage"},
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
