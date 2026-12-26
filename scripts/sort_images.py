#!/usr/bin/env python3
"""Trie les images extraites par la conversion. Lancé par convert.sh ; bibliothèque standard uniquement.

Usage : sort_images.py <dossier des conversions>

Un images.json par document (media/<chemin>_images/), plus un pour les images seules du corpus
(media/.seules/, nom réservé : un dossier source caché n'est jamais converti) : fichier, classe,
confiance, page, légende, gardée ou non, raison du rejet.
Les images rejetées sont déplacées dans le _rejected/ voisin et leur lien est retiré du Markdown.
Les images gardées passent en WebP (<nom>.png.webp) si cwebp est installé ; liens du Markdown,
images.json et JSON de docling suivent. Largeur, hauteur et sha256 restent ceux de l'image extraite :
la règle des répétitions compare ainsi un nouveau document aux images déjà converties.
Un rejet est définitif : pour rejuger les images (seuils modifiés), relancer avec FORCE=1 convert.sh.
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import urllib.parse
from pathlib import Path

# Classes du modèle DocumentFigureClassifier de docling qui n'apportent rien au wiki.
DECORATIVE = {
    "logo", "icon", "signature", "stamp", "qr_code", "bar_code", "full_page_image", "page_thumbnail",
}
# ponytail: sous cette confiance la classe est ignorée et l'image gardée ; une partie des logos passe,
# mais un schéma pris à tort pour une icône n'est pas perdu.
MIN_CONFIDENCE = 0.5
# ponytail: en pixels de l'image extraite (le double des points pour un PDF) ; un petit pictogramme
# utile est écarté, un grand bandeau passe.
MIN_SIDE = 100
# ponytail: empreinte exacte ; un logo réencodé ou redimensionné échappe à la règle, et un schéma
# repris à l'identique dans trois documents (versions successives) est écarté.
MIN_DOCUMENTS = 3
# ponytail: qualité fixe, mesurée sur 40 images réelles : PNG 6,1 Mo, WebP q85 1,5 Mo (-76 %). AVIF est
# écarté, Claude ne le lit pas (formats d'image pris en charge : jpeg, png, gif, webp). L'orientation
# EXIF d'une photo n'est pas reportée.
CWEBP = ["cwebp", "-quiet", "-q", "85", "-m", "6"]

REJECTED = "_rejected"
ALONE = ".seules"
MD_IMAGE = r'!\[(?:\\.|[^\]\\])*\]\((?P<md>[^()\s]+)(?:\s+"[^"]*")?\)'
HTML_IMAGE = r'<img\b[^>]*?\bsrc="(?P<html>[^"]*)"[^>]*>'


def pixel_size(data: bytes) -> tuple[int | None, int | None]:
    """Largeur et hauteur d'un PNG ou d'un JPEG ; (None, None) pour le reste."""
    if data.startswith(b"\x89PNG\r\n\x1a\n") and len(data) >= 24:
        return struct.unpack(">II", data[16:24])
    if data.startswith(b"\xff\xd8"):
        at = 2
        while at + 9 <= len(data) and data[at] == 0xFF:
            marker = data[at + 1]
            if marker == 0xFF:  # octet de remplissage
                at += 1
                continue
            if 0xC0 <= marker <= 0xCF and marker not in (0xC4, 0xC8, 0xCC):
                height, width = struct.unpack(">HH", data[at + 5 : at + 9])
                return width, height
            at += 2 + struct.unpack(">H", data[at + 2 : at + 4])[0]
    return None, None


def files_under(folder: Path) -> list[str]:
    """Les fichiers d'un dossier d'images, _rejected/ compris, sous leur nom d'avant rejet."""
    names = set()
    for path in folder.rglob("*"):
        parts = path.relative_to(folder).parts
        if parts[0] == REJECTED:
            parts = parts[1:]
        if path.is_file() and parts and parts != ("images.json",) and not path.name.startswith("."):
            names.add("/".join(parts))
    return sorted(names)


def docling_pictures(json_path: Path, folder: Path) -> dict[str, dict]:
    """Nom dans le dossier -> classe, confiance, page et légende, d'après le JSON de docling."""
    doc = json.loads(json_path.read_text(encoding="utf-8"))
    pictures = {}
    for picture in doc.get("pictures", []):
        uri = (picture.get("image") or {}).get("uri")
        if not uri:
            continue
        predictions = ((picture.get("meta") or {}).get("classification") or {}).get("predictions") or []
        best = predictions[0] if predictions else {}
        captions = [
            doc["texts"][int(ref["$ref"].rsplit("/", 1)[-1])].get("text", "")
            for ref in picture.get("captions", [])
            if ref.get("$ref", "").startswith("#/texts/")
        ]
        name = os.path.relpath(json_path.parent / uri, folder)
        pictures[name] = {
            "classe": best.get("class_name"),
            "confiance": best.get("confidence"),
            "page": next((p.get("page_no") for p in picture.get("prov", [])), None),
            "legende": " ".join(captions) or None,
        }
    return pictures


def describe(folder: Path, name: str, meta: dict, previous: dict[str, dict]) -> dict | None:
    """L'entrée d'une image, avec son rejet antérieur s'il y en a un."""
    path = folder / name
    rejected = not path.is_file()
    if rejected:
        path = folder / REJECTED / name
        if not path.is_file():
            return None
    before = previous.get(name, {})
    if name.endswith(".webp") and "sha256" in before:  # mesures de l'image extraite, avant WebP
        width, height, digest = before["largeur"], before["hauteur"], before["sha256"]
    else:
        data = path.read_bytes()
        width, height = pixel_size(data)
        digest = hashlib.sha256(data).hexdigest()
    return {
        "nom": name,
        "classe": meta.get("classe", before.get("classe")),
        "confiance": meta.get("confiance", before.get("confiance")),
        "page": meta.get("page", before.get("page")),
        "legende": meta.get("legende", before.get("legende")),
        "largeur": width,
        "hauteur": height,
        "sha256": digest,
        "raison_rejet": (before.get("raison_rejet") or "rejetée lors d'un passage précédent") if rejected else None,
    }


def previous_entries(folder: Path) -> dict[str, dict]:
    """Les entrées du passage précédent, par nom (sans le préfixe _rejected/)."""
    try:
        entries = json.loads((folder / "images.json").read_text(encoding="utf-8"))
        return {e["fichier"].removeprefix(REJECTED + "/"): e for e in entries}
    except (OSError, ValueError, KeyError):
        return {}


def collect(conversions: Path) -> list[tuple[Path, Path | None, list[dict]]]:
    """(dossier d'images, son Markdown, ses images) ; pas de Markdown pour les images seules."""
    media = conversions / "media"
    found = []
    for dirpath, dirnames, _ in os.walk(media):
        for name in sorted(dirnames):
            folder = Path(dirpath, name)
            if not name.endswith("_images"):
                continue
            stem = folder.relative_to(media).as_posix()[: -len("_images")]
            markdown = conversions / f"{stem}.md"
            if not markdown.is_file():
                continue
            dirnames.remove(name)
            json_path = conversions / f"{stem}.json"
            pictures = (
                docling_pictures(json_path, folder)
                if json_path.is_file()
                else {n: {} for n in files_under(folder)}  # repli pandoc : ni classe ni page
            )
            previous = previous_entries(folder)
            entries = [describe(folder, n, meta, previous) for n, meta in pictures.items()]
            found.append((folder, markdown, [e for e in entries if e]))
        dirnames[:] = sorted(d for d in dirnames if d != ALONE)
    alone = media / ALONE
    if alone.is_dir():
        previous = previous_entries(alone)
        found.append((alone, None, [describe(alone, n, {}, previous) for n in files_under(alone)]))
    return found


def reason(entry: dict, documents: int) -> str | None:
    width, height = entry["largeur"], entry["hauteur"]
    if width is not None and min(width, height) < MIN_SIDE:
        return f"taille : {width}x{height}, moins de {MIN_SIDE} px de côté"
    if entry["classe"] in DECORATIVE and (entry["confiance"] or 0) >= MIN_CONFIDENCE:
        return f"classe décorative : {entry['classe']}"
    if documents >= MIN_DOCUMENTS:
        return f"répétée dans {documents} documents"
    return None


def relink(markdown: Path, rejected: dict[Path, str | None], converted: set[Path]) -> None:
    """Retire les liens vers les images rejetées, avec l'étiquette de classe que docling écrit dessous,
    et fait suivre ceux des images passées en WebP."""
    text = markdown.read_text(encoding="utf-8")

    def rewrite(match: re.Match) -> str:
        group = "md" if match["md"] else "html"
        target = Path(os.path.normpath(markdown.parent / urllib.parse.unquote(match[group])))
        if target in converted:
            at = match.end(group) - match.start()
            return match[0][:at] + ".webp" + match[0][at:]
        if target not in rejected:
            return match[0]
        label = (rejected[target] or "").replace("_", " ").capitalize()
        after = (match["label"] or "").strip()
        return "" if after == label else (match["label"] or "")

    new = re.sub(rf"(?:{MD_IMAGE}|{HTML_IMAGE})(?P<label>\n\n[A-Z][^\n]*(?=\n|\Z))?", rewrite, text)
    if new != text:
        markdown.write_text(re.sub(r"\n{3,}", "\n\n", new), encoding="utf-8")


def relink_json(json_path: Path, converted: set[Path]) -> None:
    """Fait suivre les chemins du JSON de docling, d'après lequel les images sont retrouvées ensuite."""
    def follow(node):
        if isinstance(node, dict):
            return {
                k: v + ".webp"
                if k == "uri" and isinstance(v, str) and Path(os.path.normpath(json_path.parent / v)) in converted
                else follow(v)
                for k, v in node.items()
            }
        return [follow(v) for v in node] if isinstance(node, list) else node

    doc = follow(json.loads(json_path.read_text(encoding="utf-8")))
    json_path.write_text(json.dumps(doc, ensure_ascii=False), encoding="utf-8")


def to_webp(path: Path) -> bool:
    """Remplace l'image par <nom>.webp ; en cas d'échec, la laisse telle quelle."""
    target = path.with_name(path.name + ".webp")
    result = subprocess.run([*CWEBP, str(path), "-o", str(target)], capture_output=True, text=True)
    if result.returncode:
        target.unlink(missing_ok=True)
        print(f"WebP impossible, image laissée telle quelle : {path}", file=sys.stderr)
        return False
    path.unlink()
    return True


def main(conversions: Path) -> None:
    folders = collect(conversions)
    documents: dict[str, set[str]] = {}
    for folder, markdown, entries in folders:
        for entry in entries:
            # Un dossier d'images vaut un document ; chaque image seule en est un à elle seule.
            document = str(folder) if markdown else str(folder / entry["nom"].removesuffix(".webp"))
            documents.setdefault(entry["sha256"], set()).add(document)

    cwebp = shutil.which(CWEBP[0])
    without_cwebp = False
    moved = 0
    renamed: dict[str, str] = {}  # images seules passées en WebP, chemins relatifs aux conversions
    for folder, markdown, entries in folders:
        output, rejected, converted = [], {}, set()
        for entry in entries:
            name = entry.pop("nom")
            path = folder / name
            why = entry["raison_rejet"] or reason(entry, len(documents[entry["sha256"]]))
            if why:
                if path.is_file():
                    (folder / REJECTED / name).parent.mkdir(parents=True, exist_ok=True)
                    path.replace(folder / REJECTED / name)
                    moved += 1
                rejected[Path(os.path.normpath(path))] = entry["classe"]
            # PNG et JPEG reconnus par leurs dimensions ; les autres formats restent tels quels.
            elif entry["largeur"] is not None and not name.endswith(".webp"):
                if not cwebp:
                    without_cwebp = True
                elif to_webp(path):
                    converted.add(Path(os.path.normpath(path)))
                    if not markdown:
                        old = path.relative_to(conversions).as_posix()
                        renamed[old] = old + ".webp"
                    name += ".webp"
            entry["raison_rejet"] = why
            file = f"{REJECTED}/{name}" if why else name
            output.append({"fichier": file, "gardee": why is None, **entry})
        if markdown and (rejected or converted):
            relink(markdown, rejected, converted)
            json_path = conversions / f"{markdown.relative_to(conversions).as_posix()[:-3]}.json"
            if converted and json_path.is_file():
                relink_json(json_path, converted)
        listing = folder / "images.json"
        content = json.dumps(output, ensure_ascii=False, indent=2) + "\n"
        if not listing.is_file() or listing.read_text(encoding="utf-8") != content:
            listing.write_text(content, encoding="utf-8")

    # L'inventaire, écrit avant le tri, doit désigner le fichier tel qu'il est désormais.
    inventory = conversions / "inventaire.txt"
    if renamed and inventory.is_file():
        text = inventory.read_text(encoding="utf-8")
        for old, new in renamed.items():
            text = text.replace(f"\t(converti : {old})\n", f"\t(converti : {new})\n")
        inventory.write_text(text, encoding="utf-8")
    if without_cwebp:
        print("cwebp absent : images gardées laissées en PNG ou JPEG (paquet webp)", file=sys.stderr)
    if moved:
        print(f"images écartées (voir les images.json) : {moved}")


if __name__ == "__main__":
    if sys.argv[1:] in (["-h"], ["--help"]):
        print(__doc__.strip())
        sys.exit(0)
    if len(sys.argv) != 2 or sys.argv[1].startswith("-"):
        print("usage : python3 -I scripts/sort_images.py <dossier des conversions>", file=sys.stderr)
        sys.exit(2)
    main(Path(sys.argv[1]))
