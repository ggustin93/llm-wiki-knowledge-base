"""Marques de page dans les conversions : « <!-- page N --> » avant le premier texte de chaque page.

Usage : python3 -I scripts/pages.py <dossier des conversions>

Pour chaque conversion d'un PDF ou d'un pptx (ligne source: de son en-tête ; une diapositive est une
page) qui a son JSON de docling à côté, la marque se pose avant la ligne du Markdown qui contient le
premier texte de cette page, dans l'ordre de lecture du corps. Une ligne de tableau la reçoit avant le
début du tableau. Les marques déjà présentes sont d'abord retirées : la commande se relance sans risque,
et ne relance jamais docling. Le reste du Markdown (images triées, frontmatter) n'est pas touché.
ponytail: le texte est retrouvé par son début, normalisé, et les images par leur numéro ; une page
dont aucun contenu n'est retrouvé dans l'ordre n'a pas de marque (texte réécrit par la conversion, page sans texte). Exporter le Markdown depuis le
JSON avec page_break_placeholder ferait mieux, mais referait le tri des images.
"""
import bisect
import html
import json
import re
import sys
from pathlib import Path

MARK = re.compile(r"^<!-- page \d+ -->$")
SOURCE = re.compile(r'---\nsource: ".*\.(pdf|pptx)"\n', re.I)
NEEDLE = 40  # caractères du début d'un texte, assez pour le distinguer, assez court pour rester sur une ligne
MIN = 8  # un texte plus court (numéro, puce) se retrouve partout : il n'est pas cherché
MAX_HITS = 5  # un texte présent plus souvent (en-tête, pied de page) n'aide pas à placer une page


def norm(s: str) -> str:
    s = html.unescape(s).replace("\\", "")
    s = re.sub(r"[*_`#|>]", " ", s)
    return re.sub(r"\s+", " ", s).strip().lower()


def items(doc: dict):
    """(page, motif, brut) dans l'ordre de lecture du corps, groupes dépliés. Un texte se cherche par son
    début normalisé ; une image par son numéro de fichier (image_000003), dans la ligne brute. Le texte
    lu dans une image n'est pas dans le Markdown : il n'est pas cherché."""
    def resolve(ref):
        kind, n = ref.lstrip("#/").split("/")
        return kind, int(n), doc.get(kind, [])[int(n)]

    def walk(node):
        for child in node.get("children", []):
            kind, n, item = resolve(child["$ref"])
            prov = item.get("prov") or []
            page = prov[0].get("page_no") if prov else None
            if kind == "pictures":
                if page:
                    yield page, f"image_{n:06d}", True
                continue
            if page:
                cells = item.get("data", {}).get("table_cells", [])
                for s in [item.get("text", "")] + [c.get("text", "") for c in cells]:
                    if len(norm(s)) >= MIN:
                        yield page, norm(s)[:NEEDLE], False
            yield from walk(item)

    yield from walk(doc.get("body", {}))


def mark(md_path: Path, json_path: Path) -> None:
    text = md_path.read_text(encoding="utf-8")
    # Une sortie réécrite à la main (sans ligne source:), ou d'un autre format, reste telle quelle.
    if not SOURCE.match(text):
        return
    doc = json.loads(json_path.read_text(encoding="utf-8"))
    lines, skip = [], False
    for line in text.split("\n"):  # retire les marques, et la ligne vide posée avec chacune
        if MARK.match(line):
            skip = True
        elif not (skip and line == ""):
            lines.append(line)
            skip = False
        else:
            skip = False
    start = 0
    if lines and lines[0] == "---":  # frontmatter
        start = lines.index("---", 1) + 1 if "---" in lines[1:] else 0
    normalized = [norm(line) for line in lines]
    # Chaque texte peut se trouver à plusieurs lignes : on garde la plus longue suite de positions
    # croissantes (plus longue sous-suite croissante), où chaque texte compte au plus une fois. Un texte
    # rare sert d'ancre ; un texte trop fréquent (en-tête de colonne, pied de page) n'est pas cherché.
    seq = []  # (ligne, page), dans l'ordre de lecture ; positions d'un même texte en ordre décroissant
    for page, needle, raw in items(doc):
        hay = lines if raw else normalized
        hits = [i for i in range(start, len(lines)) if needle in hay[i]]
        if 0 < len(hits) <= MAX_HITS:
            seq += [(i, page) for i in reversed(hits)]
    tails, tail_at, back = [], [], [None] * len(seq)
    for k, (line, _) in enumerate(seq):
        j = bisect.bisect_right(tails, line)
        back[k] = tail_at[j - 1] if j else None
        if j == len(tails):
            tails.append(line)
            tail_at.append(k)
        else:
            tails[j], tail_at[j] = line, k
    first: dict[int, int] = {}
    k = tail_at[-1] if tail_at else None
    while k is not None:
        line, page = seq[k]
        first[page] = min(first.get(page, line), line)
        k = back[k]
    # Les marques doivent rester dans l'ordre des pages : une page dont la ligne précède celle d'une
    # page antérieure n'en reçoit pas.
    kept, last = {}, start
    for page in sorted(first):
        if first[page] >= last:
            kept[page] = last = first[page]
    first = kept
    inserts, last = [], start
    for page, hit in sorted(first.items()):
        at = hit
        while at > start and lines[at].startswith("|") and lines[at - 1].startswith("|"):
            at -= 1
        # ponytail: un tableau commencé à la page précédente ne peut pas recevoir de marque en son milieu
        # sans être coupé ; la page n'en a pas.
        if at < last:
            continue
        inserts.append((at, page))
        last = hit
    for at, page in reversed(inserts):
        lines[at:at] = [f"<!-- page {page} -->", ""]
    new = "\n".join(lines)
    if new != text:
        md_path.write_text(new, encoding="utf-8")


def main(root: str) -> int:
    status = 0
    for md in sorted(Path(root).rglob("*.md")):
        if any(part.startswith(".") for part in md.relative_to(root).parts):
            continue
        js = md.with_suffix(".json")
        if js.is_file():
            try:
                mark(md, js)
            except (ValueError, KeyError, IndexError, OSError, TypeError, AttributeError) as e:
                print(f"marques de page : {md.relative_to(root)} : {e}", file=sys.stderr)
                status = 1
    return status


if __name__ == "__main__":
    if sys.argv[1:] in (["-h"], ["--help"]):
        print(__doc__.strip())
        sys.exit(0)
    if len(sys.argv) != 2 or sys.argv[1].startswith("-"):
        print("usage : python3 -I scripts/pages.py <dossier des conversions>", file=sys.stderr)
        sys.exit(2)
    sys.exit(main(sys.argv[1]))
