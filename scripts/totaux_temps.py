#!/usr/bin/env python3
"""Totaux d'une feuille de temps convertie en Markdown : par lot de travail et par période, par lot,
par période, et par personne désignée par ses initiales et son équipe. Bibliothèque standard.

Usage : python3 -I scripts/totaux_temps.py <conversion.md> --personne COL --lot COL
          (--periode COL --heures COL | --periodes "COL,COL,…") [--equipe COL] [--table N]…

--periode et --heures : une ligne par saisie ; les périodes sont triées (écrire « 2026-01 »).
--periodes : une colonne d'heures par période, dans l'ordre donné.
Seules les colonnes nommées sont lues : tarifs et coûts n'arrivent jamais en sortie, et les noms
complets n'y sont jamais écrits. Au moindre doute (heures illisibles, personne ou lot manquant, nom
dans un libellé), rien n'est écrit et le code de sortie vaut 1 ; les messages ne citent aucune cellule.
"""

from __future__ import annotations

import argparse
import re
import sys
from collections import defaultdict
from decimal import Decimal
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.dont_write_bytecode = True
from lint_wiki import name_regex, personal_data, read  # noqa: E402
from personnes import initials, strip_accents  # noqa: E402

NO_TEAM = "non précisée"
TOTAL_RE = re.compile(r"(sous[- ]?|sub[- ]?)?(total|totaux|totaal)\b")


def cells(line: str) -> list[str]:
    return [c.strip().replace("\\|", "|").strip("*_ ") for c in re.split(r"(?<!\\)\|", line.strip())[1:-1]]


def tables(text: str):
    """(en-têtes, [(numéro de ligne, cellules)]) de chaque tableau Markdown."""
    block: list[tuple[int, str]] = []
    for number, line in enumerate(text.split("\n") + [""], 1):
        if line.lstrip().startswith("|"):
            block.append((number, line))
            continue
        if len(block) > 2 and re.fullmatch(r"[|:\- \t]+", block[1][1].strip()):
            yield cells(block[0][1]), [(n, cells(row)) for n, row in block[2:]]
        block = []


def key(text: str) -> str:
    return " ".join(strip_accents(text).split())


def hours(text: str) -> Decimal | None:
    """Heures d'une cellule ; None si illisible ou ambiguë. Les espaces séparent les milliers ; virgule
    ou point sont décimaux, sauf répétés (milliers) ou suivis de l'autre (« 1.000,5 »). Un seul
    séparateur suivi de 3 chiffres (« 1.000 », mille ou un ?) est refusé."""
    value = re.sub(r"\s|h$", "", text.strip(), flags=re.I)
    if value in ("", "-", "–", "—"):
        return Decimal(0)
    for thousands, decimal in ((".", ","), (",", ".")):
        t, d = re.escape(thousands), re.escape(decimal)
        grouped = rf"-?[1-9]\d{{0,2}}(?:{t}\d{{3}})+"
        if re.fullmatch(rf"{grouped}{d}\d+", value) or re.fullmatch(rf"-?[1-9]\d{{0,2}}(?:{t}\d{{3}}){{2,}}", value):
            return Decimal(value.replace(thousands, "").replace(decimal, "."))
    if re.fullmatch(r"-?[1-9]\d{0,2}[.,]\d{3}", value):
        return None
    return Decimal(value.replace(",", ".")) if re.fullmatch(r"-?\d+([.,]\d+)?", value) else None


def number(value: Decimal) -> str:
    text = f"{value:f}"
    return (text.rstrip("0").rstrip(".") if "." in text else text).replace(".", ",")


def natural(text: str) -> list:
    return [int(part) if part.isdigit() else part for part in re.split(r"(\d+)", key(text))]


class Refused(Exception):
    pass


def entries(args, text: str):
    """(clé de personne, personne, équipe, lot, période, heures) de chaque saisie non nulle."""
    periods = [p.strip() for p in args.periodes.split(",")] if args.periodes else []
    wanted = [args.personne, args.lot, *periods] if periods else \
        [args.personne, args.lot, args.periode, args.heures]
    if args.equipe:
        wanted.append(args.equipe)
    found = []
    for headers, rows in tables(text):
        columns = {key(h): i for i, h in enumerate(headers)}
        if all(key(w) in columns for w in wanted):
            found.append((columns, rows))
    if not found:
        raise Refused(f"aucun tableau avec toutes les colonnes demandées : {', '.join(wanted)}")
    if args.table:
        if not all(1 <= n <= len(found) for n in args.table):
            raise Refused(f"--table : {len(found)} tableau(x) conviennent")
        found = [found[n - 1] for n in sorted(set(args.table))]
    elif len(found) > 1:
        starts = ", ".join(str(rows[0][0]) for _, rows in found)
        raise Refused(f"{len(found)} tableaux conviennent (lignes {starts}) : choisir avec --table N, "
                      "répétable, pour ne rien compter deux fois")

    for columns, rows in found:
        for line, row in rows:
            def cell(name: str) -> str:
                index = columns[key(name)]
                return row[index] if index < len(row) else ""

            person, lot = cell(args.personne), cell(args.lot)
            if TOTAL_RE.match(key(person)) or TOTAL_RE.match(key(lot)):
                continue
            pairs = [(p, cell(p)) for p in periods] if periods else [(cell(args.periode), cell(args.heures))]
            for period, raw in pairs:
                value = hours(raw)
                if value is None:
                    raise Refused(f"ligne {line} : heures illisibles ou ambiguës (un seul séparateur suivi de "
                                  "3 chiffres)")
                if not value:
                    continue
                if not (person and lot and period):
                    raise Refused(f"ligne {line} : des heures sans personne, lot ou période")
                team = (cell(args.equipe) if args.equipe else "") or NO_TEAM
                yield key(person), person, team, lot, period, value


def report(rows: list, ordered_periods: list[str]) -> str:
    # Les libellés sont recopiés : aucun ne doit porter un nom ou une autre donnée personnelle.
    names = [p for p in (name_regex(person) for person in {r[1] for r in rows}) if p]
    for label in {text for r in rows for text in r[2:5]}:
        if personal_data(label, names):
            raise Refused("un libellé de lot, de période ou d'équipe contient un nom ou une donnée "
                          "personnelle : vérifier les colonnes choisies")

    by_lot_period, by_lot, by_period, by_person = (defaultdict(Decimal) for _ in range(4))
    for who, person, team, lot, period, value in rows:
        by_lot_period[lot, period] += value
        by_lot[lot] += value
        by_period[period] += value
        by_person[who, initials(person), team] += value
    order = {p: i for i, p in enumerate(ordered_periods or sorted(by_period, key=natural))}

    out: list[str] = []

    def table(title: str, headers: list[str], lines: list) -> None:
        out.extend([f"## {title}", "", f"| {' | '.join(headers)} |", f"|{'---|' * len(headers)}"])
        out.extend("| " + " | ".join(c.replace("|", "\\|") for c in line) + " |" for line in lines)
        out.append("")

    table("Heures par lot de travail et par période", ["Lot de travail", "Période", "Heures"],
          [(lot, p, number(v)) for (lot, p), v in
           sorted(by_lot_period.items(), key=lambda i: (natural(i[0][0]), order[i[0][1]]))])
    table("Heures par lot de travail", ["Lot de travail", "Heures"],
          [(lot, number(by_lot[lot])) for lot in sorted(by_lot, key=natural)])
    table("Heures par période", ["Période", "Heures"],
          [(p, number(by_period[p])) for p in sorted(by_period, key=order.get)])
    # Une ligne par personne, même si deux partagent initiales et équipe.
    table("Heures par personne", ["Personne", "Équipe", "Heures"],
          [(who[1], who[2], number(v)) for who, v in
           sorted(by_person.items(), key=lambda i: (key(i[0][2]), i[0][1], i[0][0]))])
    out.append(f"Total : {number(sum(by_lot.values(), Decimal(0)))} heures")
    return "\n".join(out)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("fichier", type=Path)
    parser.add_argument("--personne", required=True)
    parser.add_argument("--equipe")
    parser.add_argument("--lot", required=True)
    parser.add_argument("--periode")
    parser.add_argument("--heures")
    parser.add_argument("--periodes")
    parser.add_argument("--table", type=int, action="append")
    args = parser.parse_args()
    long, wide = bool(args.periode and args.heures), bool(args.periodes)
    if long == wide or bool(args.periode) != bool(args.heures):
        parser.error("donner soit --periode et --heures, soit --periodes")
    try:
        rows = list(entries(args, read(args.fichier)))
        if not rows:
            raise Refused("aucune heure trouvée")
        print(report(rows, [p.strip() for p in args.periodes.split(",")] if wide else []))
        # Une personne se désigne par ses initiales ET son équipe : leur absence se dit haut et fort.
        if not args.equipe:
            print(f"ATTENTION : sans --equipe, toutes les personnes sont en équipe « {NO_TEAM} » ; "
                  "nommer la colonne de l'équipe si la feuille en a une.", file=sys.stderr)
        elif any(r[2] == NO_TEAM for r in rows):
            print(f"ATTENTION : des saisies sans équipe sont en équipe « {NO_TEAM} ».", file=sys.stderr)
    except (Refused, OSError) as error:
        print(f"totaux non calculés : {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
