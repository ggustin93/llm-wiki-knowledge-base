#!/usr/bin/env bash
# Revérifie l'exemple publié sans rejouer les sessions des agents.
set -euo pipefail
cd "$(dirname "$0")/.."

# Une base créée par new-kb.sh reçoit les tests sans l'exemple.
if [[ ! -d docs/example ]]; then
  echo "ignoré : exemple Atlas absent (docs/example)"
  exit 0
fi

cd docs/example
lint=../../scripts/lint-wiki.sh
sortie=$("$lint" wiki conversions 2>&1) || { echo "$sortie"; exit 1; }
echo "$sortie"
[[ $sortie == *"wiki sain : 9 page(s)"* ]] || { echo "Atlas : 9 pages attendues"; exit 1; }

"$lint" --donnees-perso . conversions

python3 -I - <<'PY'
import hashlib
import re
from pathlib import Path
from urllib.parse import unquote, urlsplit

note = Path("LISEZMOI.md").read_text(encoding="utf-8")
empreinte = hashlib.sha256(Path("questions.md").read_bytes()).hexdigest()
if re.findall(r"^`([0-9a-f]{64})`$", note, re.MULTILINE) != [empreinte]:
    raise SystemExit("Atlas : SHA-256 de questions.md absent ou différent dans LISEZMOI.md")
print("Atlas : SHA-256 de questions.md conforme")

guide = Path("README.md").read_text(encoding="utf-8")
liens = re.findall(r"\]\(([^)]+)\)", guide)
if not liens:
    raise SystemExit("Atlas : aucun lien trouvé dans README.md")
for cible in liens:
    lien = urlsplit(cible)
    if lien.scheme or lien.netloc or not lien.path:
        continue
    if not Path(unquote(lien.path)).is_file():
        raise SystemExit(f"Atlas : lien cassé dans README.md : {cible}")
PY
