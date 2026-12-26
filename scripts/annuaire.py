#!/usr/bin/env python3
"""Annuaire local des personnes : pour chaque nom de noms-connus.txt, la forme à écrire dans le wiki.

Usage : python3 -I scripts/annuaire.py [<dossier raw>]    (par défaut raw/, à la racine de la base)
Écrit ou met à jour <raw>/annuaire.md d'après <raw>/md/noms-connus.txt, les conversions de <raw>/md/ et
les en-têtes des e-mails de <raw>/originals/ (leurs conversions sont déjà pseudonymisées). Les colonnes
remplies à la main (organisation, équipe, rôle, ou toute colonne ajoutée), les lignes ajoutées à la
main, les lignes de noms exclus depuis (marquées « exclue ») et le texte autour du tableau sont gardés.
Le fichier n'est lisible que par son propriétaire. Il contient les noms complets : il ne se
versionne pas (les hooks le refusent), et la sortie de ce script n'en affiche aucun.
Code 0, ou 2 si rien n'a été écrit. Bibliothèque standard uniquement.
"""

from __future__ import annotations

import email
import json
import os
import re
import sys
from email import policy
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # « python3 -I » ne l'ajoute pas
sys.dont_write_bytecode = True
from lint_wiki import markdown_files, read, slug_of  # noqa: E402
from personnes import initials, name_key, name_regex, read_known_names, strip_accents  # noqa: E402

COLUMNS = ["Forme dans le wiki", "Initiales", "Nom", "Organisation", "Équipe", "Rôle", "Domaine",
           "Documents"]
UNSET = "à préciser"
EXCLUDED = "exclue"  # par une ligne « - Nom » de noms-connus.txt
INTRO = """# Annuaire local des personnes

Fichier local : ne jamais le versionner, le copier ni le citer dans le wiki. Mis à jour par
`python3 -I scripts/annuaire.py`. Les colonnes Organisation, Équipe et Rôle, et les colonnes ou lignes
ajoutées, sont gardées ; les autres sont recalculées. Documents : chemins sous `raw/md/`.

La « Forme dans le wiki » identifie la personne ; dans le wiki, elle est toujours suivie du rôle ou de
l'équipe, et de l'organisation : « B.Q. (Données), architecte, Alpha ». « exclue » : nom écarté par une
ligne « - Nom » de noms-connus.txt, gardé pour ses colonnes saisies.
"""


class Refusal(Exception):
    pass


def cells(line: str) -> list[str]:
    inner = line.strip().removeprefix("|")
    if inner.endswith("|") and not inner.endswith("\\|"):
        inner = inner[:-1]
    return [c.strip() for c in re.split(r"(?<!\\)\|", inner)]


def escape(value: str) -> str:
    return value.replace("|", "\\|")


def read_directory(path: Path) -> tuple[str, list[str], list[dict[str, str]], str]:
    """(texte avant le tableau, colonnes, lignes, texte après). Refuse ce qu'il ne sait pas relire en
    entier, plutôt que de le perdre en réécrivant."""
    if not path.exists():
        return INTRO + "\n", [], [], ""
    lines = path.read_text(encoding="utf-8-sig").replace("\r\n", "\n").split("\n")
    start = next((i for i, line in enumerate(lines)
                  if line.startswith("|") and "Nom" in cells(line)), None)
    if start is None:
        raise Refusal("aucun tableau avec une colonne « Nom »")
    header = cells(lines[start])
    end = start
    while end < len(lines) and lines[end].lstrip().startswith("|"):
        end += 1
    rows = []
    for number in range(start + 1, end):
        values = cells(lines[number])
        if number == start + 1 and all(re.fullmatch(r":?-+:?", v) for v in values):
            continue
        if len(values) != len(header):
            raise Refusal(f"ligne {number + 1} : {len(values)} cellules au lieu de {len(header)}")
        row = dict(zip(header, values))
        if row["Nom"]:
            rows.append(row)
        elif any(values):
            raise Refusal(f"ligne {number + 1} : colonne « Nom » vide")
    for number in range(end, len(lines)):
        if lines[number].lstrip().startswith("|"):
            raise Refusal(f"ligne {number + 1} : ligne de tableau détachée du tableau")
    return "".join(line + "\n" for line in lines[:start]), header, rows, "\n".join(lines[end:])


def original_of(source: str, raw: Path) -> Path:
    """L'original d'après la ligne source: ; dans un zip, l'extraction sous md/.zips/ (« a.zip!/… »
    pour un zip contenu dans un autre). Cette convention de chemins appartient à scripts/convert.sh
    (collect_tree) : changer les deux ensemble."""
    direct = raw / "originals" / source
    if direct.is_file():
        return direct
    parts = source.split("/")
    zips = [i for i, part in enumerate(parts[:-1]) if part.lower().endswith(".zip")]
    for i in zips[:-1]:
        parts[i] += "!"
    return raw / "md" / ".zips" / "/".join(parts)


def header_addresses(path: Path) -> list[tuple[str, str]]:
    """(nom affiché et partie locale, sans accents, domaine) de chaque adresse des en-têtes."""
    with open(path, "rb") as f:
        message = email.message_from_binary_file(f, policy=policy.default)
    found = []
    for header in ("from", "sender", "reply-to", "to", "cc", "bcc"):
        for value in message.get_all(header, []):
            for address in value.addresses:
                # Un en-tête en UTF-8 brut, non encodé, arrive en « surrogates » : on le redécode.
                shown = address.display_name.encode("utf-8", "surrogateescape").decode("utf-8", "replace")
                # La barre sépare les deux : un nom ne se reconstitue pas à cheval sur eux.
                found.append((strip_accents(f"{shown} |||| {address.username}"), address.domain.lower()))
    return found


def appearances(names: list[str], raw: Path) -> dict[str, tuple[set[str], set[str]]]:
    """{nom : (documents, domaines)}.
    ponytail: chaque nom est cherché dans chaque conversion ; suffisant pour quelques centaines des deux."""
    patterns = {name: name_regex(name) for name in names}
    found = {name: (set(), set()) for name in names}
    conversions, missing = raw / "md", 0
    for path in markdown_files(conversions):
        key, text = slug_of(path, conversions), read(path)
        folded = strip_accents(text)
        addresses = []
        match = re.search(r'\A---\nsource: (".*")$', text, re.M)
        try:
            source = json.loads(match.group(1)) if match else ""
        except ValueError:
            source = ""
        if source.lower().endswith(".eml"):
            original = original_of(source, raw)
            if original.is_file():
                addresses = header_addresses(original)
            else:
                missing += 1
        for name, pattern in patterns.items():
            if not pattern:  # un mot seul : des faux positifs, on ne le cherche pas
                continue
            domains = {domain for who, domain in addresses if pattern.search(who)}
            if domains or pattern.search(folded):
                found[name][0].add(key)
                found[name][1].update(domains - {""})
    if missing:
        print(f"attention : {missing} e-mail(s) sans original sous {raw}, en-têtes non lus", file=sys.stderr)
    return found


def assign_forms(rows: list[dict[str, str]]) -> None:
    """« A.B. », ou pour des homonymes d'initiales « A.B. (équipe) » (à défaut l'organisation), avec le
    rôle quand l'équipe ne suffit pas ; « à préciser » tant que rien ne les distingue."""
    groups: dict[str, list[dict[str, str]]] = {}
    for row in rows:
        groups.setdefault(row["Initiales"].casefold(), []).append(row)
    for group in groups.values():
        if len(group) == 1:
            group[0]["Forme dans le wiki"] = group[0]["Initiales"]
            continue
        teams = [row["Équipe"] or row["Organisation"] for row in group]
        folded = [team.casefold() for team in teams]
        qualifiers = []
        for row, team in zip(group, teams):
            if folded.count(team.casefold()) == 1:
                qualifiers.append(team)
            else:  # équipe partagée : sans rôle, « A.B. (équipe) » désignerait aussi l'autre
                qualifiers.append(f"{team}, {row['Rôle']}" if team and row["Rôle"] else "")
        folded = [q.casefold() for q in qualifiers]
        for row, qualifier in zip(group, qualifiers):
            distinct = qualifier and folded.count(qualifier.casefold()) == 1
            row["Forme dans le wiki"] = f"{row['Initiales']} ({qualifier})" if distinct else UNSET


def update(raw: Path) -> None:
    listing = raw / "md" / "noms-connus.txt"
    if not listing.is_file():
        raise Refusal(f"liste des noms connus introuvable ({listing}) : lancer scripts/convert.sh")
    target = raw / "annuaire.md"
    before, header, old_rows, after = read_directory(target)

    known, excluded = read_known_names(listing)
    rows: dict[tuple[str, ...], dict[str, str]] = {}
    for row in old_rows:
        key = name_key(row["Nom"])
        if key in rows:
            raise Refusal(f"personne en double (initiales {row.get('Initiales') or '?'}) : fusionner ses lignes")
        rows[key] = row
    listed = set()
    for name in known:
        listed.add(name_key(name))
        rows.setdefault(name_key(name), {"Nom": escape(name)})
    unlisted = [initials(row["Nom"]) for key, row in rows.items() if key not in listed | excluded]
    if unlisted:
        print(f"attention : absente(s) de noms-connus.txt, donc non bloquée(s) par les hooks : "
              f"{', '.join(unlisted)} (y ajouter le nom complet)")

    # Un nom exclu n'est plus cherché ni compté, mais sa ligne reste, pour ce qui y a été saisi.
    found = appearances([row["Nom"] for key, row in rows.items() if key not in excluded], raw)
    columns = COLUMNS + [c for c in header if c not in COLUMNS]
    previous = {key: row.get("Forme dans le wiki", "") for key, row in rows.items()}
    for key, row in rows.items():
        for column in columns:
            row.setdefault(column, "")
        documents, domains = (set(), set()) if key in excluded else found[row["Nom"]]
        row["Initiales"] = initials(row["Nom"])
        # Un original disparu ne fait pas perdre un domaine déjà trouvé.
        row["Domaine"] = ", ".join(sorted(domains)) or row["Domaine"]
        row["Documents"] = escape(" ; ".join(sorted(documents)))
    ordered = sorted(rows.items(), key=lambda item: (item[1]["Initiales"], item[0]))
    people = [row for key, row in ordered if key not in excluded]
    assign_forms(people)
    for key in excluded & rows.keys():
        rows[key]["Forme dans le wiki"] = EXCLUDED
    newly = [row["Initiales"] for key, row in ordered if key in excluded and previous[key] != EXCLUDED]
    if newly:
        print(f"exclue(s) par noms-connus.txt, ligne gardée : {', '.join(newly)}")

    table = ["| " + " | ".join(columns) + " |", "|" + " --- |" * len(columns)]
    table += ["| " + " | ".join(row[c] for c in columns) + " |" for _, row in ordered]
    temporary = target.with_name(".annuaire.md.tmp")
    temporary.touch()
    temporary.chmod(0o600)  # une clé de réidentification : lisible par son seul propriétaire
    temporary.write_text(before + "\n".join(table) + "\n" + after, encoding="utf-8")
    os.replace(temporary, target)

    shared: dict[str, list[str]] = {}
    for row in people:
        shared.setdefault(row["Initiales"], []).append(row["Forme dans le wiki"])
    for letters, forms in shared.items():
        if len(forms) > 1:
            print(f"homonymes : {letters} → {' / '.join(forms)} (dans le wiki, ces formes exactes, "
                  "suivies du rôle ou de l'équipe, et de l'organisation)")
            if UNSET in forms:
                print(f"  {UNSET} : remplir la colonne Équipe (ou Rôle) pour distinguer les {letters}, puis relancer")
    for key, row in ordered:
        old, new = previous[key], row["Forme dans le wiki"]
        if old not in ("", UNSET, EXCLUDED, new) and new != EXCLUDED:
            print(f"forme changée : « {old} » → « {new} » : corriger les pages du wiki qui l'emploient")
    print(f"annuaire à jour : {len(people)} personne(s) dans {target}")


def main(argv: list[str]) -> int:
    if argv[1:] in (["-h"], ["--help"]):
        print(__doc__.strip())
        return 0
    if len(argv) > 2:
        print("usage : python3 -I scripts/annuaire.py [<dossier raw>]", file=sys.stderr)
        return 2
    raw = Path(argv[1]) if len(argv) == 2 else Path(__file__).resolve().parent.parent / "raw"
    try:
        update(raw)
    except Refusal as refusal:
        print(f"annuaire non écrit : {refusal}", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
