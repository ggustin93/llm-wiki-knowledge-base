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
import runpy
import tempfile
from pathlib import Path
from unittest.mock import patch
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

# La démo locale n'utilise que les pages et les sections publiées.
demo = runpy.run_path("../atlas-search/serve.py")
corpus = demo["corpora"].atlas()
pages = corpus["pages"]
assert set(pages) == {str(p.relative_to("wiki").with_suffix("")) for p in Path("wiki").rglob("*.md")}
contenu = set(pages) - {"index", "log"}
paires = {frozenset((page, cible)) for page in contenu for cible in pages[page]["links"]
          if cible in contenu and cible != page}
assert len(paires) == 17
assert {node["slug"] for node in corpus["settings"]["layout"]} == contenu

# « Cited in » : Atlas nomme une section par son titre, sans ancre. Citer le document entier ne cite aucune
# section : la page de Beta cite le rapport et sa section 3, celle d'Alpha aussi, chacune à sa place.
citees = {s["id"]: s["cited"] for doc in corpus["documents"] for s in doc["sections"]}
assert citees["atlas-rapport-t1-2026-3.md"] == ["acteurs/alpha", "acteurs/beta", "sources/atlas/atlas-rapport-t1-2026"]
assert citees["atlas-rapport-t1-2026-4.md"] == ["projets/atlas", "sources/atlas/atlas-rapport-t1-2026"]
assert {doc["slug"]: doc["cited"] for doc in corpus["documents"]} == {
    "atlas-comite-2026-04-23": ["acteurs/alpha", "sources/atlas/atlas-comite-2026-04-23"],
    "atlas-rapport-t1-2026": ["acteurs/alpha", "acteurs/beta", "sources/atlas/atlas-rapport-t1-2026"]}

# L'accueil reste celui d'Atlas : rien de l'autre corpus, aucune variable oubliée.
accueil = demo["contents"](corpus)["/"][0].decode("utf-8")
assert "<title>Atlas · Document search</title>" in accueil and "2 documents" in accueil
assert "notice" not in accueil and "intro" not in accueil and "AI Act" not in accueil and "$" not in accueil

# Vérifier la construction des requêtes sans appeler qmd ni toucher à son index.
with tempfile.TemporaryDirectory() as dossier, patch.object(demo["Search"], "run") as qmd:
    recherche = demo["Search"](Path(dossier), corpus)
    sections = [s["id"] for doc in corpus["documents"] for s in doc["sections"]]
    assert len(sections) == 10
    assert set(sections) == {p.name for p in (Path(dossier) / "sections").iterdir()}
    qmd.return_value = "#id,1.00,qmd://atlas/" + sections[0] + "\n"
    for mode, commande in [
        ("hybrid", ("query", "lex: contrôle qualité\nvec: contrôle qualité ?", "--no-rerank")),
        ("semantic", ("query", "vec: contrôle qualité ?", "--no-rerank")),
        ("keyword", ("search", "contrôle qualité")),
    ]:
        assert recherche.find(mode, "contrôle qualité ?") == sections[:1]
        qmd.assert_called_with(*commande, "-c", "atlas", "-n", "3", "--files")
    # Un tiret en début de mot serait une exclusion, que qmd refuse ; dans un mot, il reste.
    recherche.find("semantic", "-remise mi-lot --beta")
    assert qmd.call_args[0][1] == "vec: remise mi-lot beta"
print("Atlas : réseau, sections et trois modes de recherche conformes")
PY
