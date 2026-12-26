"""Partagé par les blocs Python de convert.sh : listes de chemins séparés par des NUL."""

from __future__ import annotations

import os
import unicodedata
from pathlib import Path


def nfc(text: str) -> str:
    """Les noms synchronisés peuvent être en NFC ou en NFD : on les compare sous une seule forme."""
    return unicodedata.normalize("NFC", text)


def read_nul(path: Path | str) -> list[str]:
    """Les champs d'un fichier dont chacun finit par un NUL ; vide si le fichier n'existe pas.
    Les noms qui ne sont pas de l'UTF-8 se réécrivent à l'identique avec os.fsencode()."""
    path = Path(path)
    return [os.fsdecode(v) for v in path.read_bytes().split(b"\0")[:-1]] if path.exists() else []
