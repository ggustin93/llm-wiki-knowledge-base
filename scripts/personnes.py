"""Les noms de personnes : initiales, comparaison, et liste locale des noms connus.

Partagé par convert.sh (e-mails), lint_wiki.py, annuaire.py et totaux_temps.py. Bibliothèque standard uniquement.
Les scripts sont lancés avec « python3 -I » : ils ajoutent ce dossier à sys.path avant d'importer.
"""

from __future__ import annotations

import re
import unicodedata
from pathlib import Path


def strip_accents(text: str) -> str:
    """Sans accents ni casse, pour comparer et chercher. La longueur peut changer (« ß » → « ss ») ;
    les retours à la ligne restent, pour compter les lignes."""
    decomposed = unicodedata.normalize("NFD", text)
    return "".join(c for c in decomposed if not unicodedata.combining(c)).casefold()


def fold_in_place(text: str) -> str:
    """Sans accents ni casse, caractère pour caractère (texte en NFC) : les positions trouvées ici
    valent dans le texte d'origine."""
    return "".join(unicodedata.normalize("NFD", c)[0].lower()[0] for c in text)


def given_name_first(name: str) -> str:
    """« Nom, Prénom » et « NOM Prénom » (nom en capitales d'abord) → « Prénom Nom » ; toute autre forme
    est rendue telle quelle."""
    parts = [p.strip() for p in name.split(",")]
    if len(parts) == 2 and all(parts):
        return f"{parts[1]} {parts[0]}"
    words = name.split()
    caps = 0
    while caps < len(words) and words[caps].isupper() and len(words[caps]) > 1 and re.fullmatch(r"[^\W\d_]+(?:[-'’][^\W\d_]+)*", words[caps]):
        caps += 1
    # ponytail: un prénom écrit en capitales après le nom (« DUPONT JEANNE ») reste dans l'ordre écrit.
    return " ".join(words[caps:] + words[:caps]) if 0 < caps < len(words) else name


def initials(name: str) -> str:
    """Prénom d'abord, quelle que soit la forme écrite : « A.B. »."""
    name = given_name_first(re.sub(r"\(.*?\)|\[.*?\]|<.*?>|@\S+", " ", name).strip())
    return "".join(w[0].upper() + "." for w in re.findall(r"(?<!\w)[^\W\d_]\w*", name)) or "?"


def name_key(name: str) -> tuple[str, ...]:
    """Le même nom, quels que soient l'ordre, les accents, la casse et les traits d'union."""
    return tuple(sorted(re.findall(r"[^\W_]+", strip_accents(name))))


def name_regex(name: str) -> re.Pattern | None:
    """Le motif d'un nom complet, à chercher dans un texte passé par strip_accents()."""
    words = re.findall(r"[^\W_]+", strip_accents(name))
    # Un nom complet seulement : des initiales ou un mot seul feraient des faux positifs.
    if len(words) < 2 or max(map(len, words)) < 2:
        return None
    # Les rotations couvrent « Nom Prénom » et « Nom, Prénom » ; les séparateurs, les chemins
    # (« prenom-nom », « Prenom_Nom ») et un nom coupé en fin de ligne.
    orders = {r"[\W_]{1,3}".join(words[i:] + words[:i]) for i in range(len(words))}
    return re.compile(rf"(?<![^\W_])(?:{'|'.join(sorted(orders))})(?![^\W_])")


def read_known_names(listing: Path) -> tuple[list[str], set[tuple[str, ...]]]:
    """(noms connus, clés exclues) de noms-connus.txt. Une ligne « - Nom » exclut ce nom : il n'est
    plus ni cherché, ni remplacé, ni rajouté. « # » commente."""
    names, excluded = [], set()
    if listing.is_file():
        for line in listing.read_text(encoding="utf-8-sig", errors="replace").splitlines():
            line = line.strip()
            if line.startswith("-"):
                excluded.add(name_key(line[1:]))
            elif line and not line.startswith("#"):
                names.append(line)
    return [n for n in names if name_key(n) not in excluded], excluded
