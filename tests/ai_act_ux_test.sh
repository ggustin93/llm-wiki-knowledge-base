#!/usr/bin/env bash
# Extraction du corpus du pilote AI Act, sur une fixture fictive, sans réseau ni archive réelle.
set -euo pipefail
cd "$(dirname "$0")/.."

# Une base créée par new-kb.sh reçoit les tests sans le pilote.
if [[ ! -d docs/ai-act-ux ]]; then
  echo "ignoré : pilote AI Act absent (docs/ai-act-ux)"
  exit 0
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/ai-act-ux.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

python3 -I - "$tmp" <<'PY'
import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

tmp = Path(sys.argv[1])
fixture = Path("tests/fixtures/ai-act-ux").resolve()
script = Path("docs/ai-act-ux/extraire.py").resolve()


def lancer(sortie, *options, archives=fixture, attendu=0):
    r = subprocess.run([sys.executable, "-I", str(script), "--dossier", str(sortie), *options],
                       env={**os.environ, "AI_ACT_UX_DIR": str(archives)},
                       capture_output=True, text=True)
    assert r.returncode == attendu, f"code {r.returncode}, attendu {attendu}\n{r.stdout}{r.stderr}"
    return r.stdout + r.stderr


def neuf(nom):
    dossier = tmp / nom
    dossier.mkdir()
    shutil.copy(fixture / "manifeste.json", dossier)
    return dossier


def lire(dossier):
    extrait = json.loads((dossier / "extrait.json").read_text(encoding="utf-8"))
    return extrait, {p["id"]: p for u in extrait["unites"] for p in u["passages"]}


# Identifiants, ordre, imbrication et textes.
un = neuf("un")
lancer(un)
extrait, passages = lire(un)
assert [u["id"] for u in extrait["unites"]] == [
    "art_3", "art_6", "art_16", "art_26", "art_27", "anx_III"]
assert list(passages) == [
    "art_3.al_1", "art_3.pt_1", "art_3.pt_1a",
    "art_6.par_1", "art_6.par_1.pt_a", "art_6.par_1.pt_b", "art_6.par_2",
    "art_6.par_2.al_2", "art_6.par_2.al_2.pt_a", "art_6.par_2.al_3",
    "art_16.al_1", "art_16.pt_a", "art_26.par_1", "art_27.par_1",
    "anx_III.al_1", "anx_III.pt_1", "anx_III.pt_1.pt_a", "anx_III.pt_1.pt_a.al_2",
    "anx_III.pt_1.pt_b"], list(passages)
assert passages["art_3.pt_1"]["texte"] == "‘thing’ means a fictitious object no\xa07 for a floating-point operation;"
assert passages["art_3.pt_1a"]["numero"] == "(1a)"
assert passages["art_3.pt_1a"]["modification"] == "M1"
assert "modification" not in passages["art_3.pt_1"]
assert passages["art_6.par_2.al_2.pt_a"]["parent"] == "art_6.par_2.al_2"
assert passages["anx_III.pt_1.pt_a.al_2"]["texte"] == "Except case zero;"
assert extrait["unites"][1]["titre"] == "Heading 6"
assert extrait["unites"][1]["lien"] == "https://exemple.invalid/acte/eng#art_6"

# Chaque passage se retrouve dans l'archive aux octets indiqués.
octets = (fixture / "archive.html").read_bytes()
debut, fin = passages["art_6.par_2.al_2.pt_a"]["octets"]
assert octets[debut:fin].decode() == '<p class="norm">exception gamma, from a technical point of view.</p>'
print("extraction : identifiants, ordre, textes et positions conformes")
# Lecture humaine : un passage par élément de liste, imbriqué sous son parent.
md = (un / "extrait.md").read_text(encoding="utf-8")
assert "\n## Article 6: Heading 6\n" in md, md
assert ("\n  - `art_6.par_2.al_2` The second case applies where:\n"
        "    - `art_6.par_2.al_2.pt_a` (a) exception gamma, from a technical point of view.\n") in md, md

# Une deuxième extraction de la même archive restitue les mêmes fichiers, octet pour octet.
deux = neuf("deux")
lancer(deux)
for nom in ("extrait.json", "extrait.md"):
    assert (un / nom).read_bytes() == (deux / nom).read_bytes(), nom
assert "conforme à l'archive" in lancer(un, "--verifier")

# Sans l'archive, le contrôle signale une unité manquante ou un identifiant dupliqué.
vide = tmp / "vide"
vide.mkdir()
assert "non comparé à l'archive" in lancer(un, "--verifier", archives=vide)


def abimer(nom, modifier):
    dossier = neuf(nom)
    lancer(dossier)
    donnees, _ = lire(dossier)
    modifier(donnees["unites"])
    (dossier / "extrait.json").write_text(json.dumps(donnees), encoding="utf-8")
    return dossier


sans_unite = abimer("sans-unite", lambda u: u.pop(2))
assert "unité manquante : art_16" in lancer(sans_unite, "--verifier", archives=vide, attendu=1)
double = abimer("double", lambda u: u[2]["passages"].append(u[2]["passages"][1]))
assert "identifiant dupliqué : art_16.pt_a" in lancer(double, "--verifier", archives=vide, attendu=1)
# Avec l'archive, un passage retiré ou retouché est nommé.
troue = abimer("troue", lambda u: u[2]["passages"].pop())
assert "passage manquant : art_16.pt_a" in lancer(troue, "--verifier", attendu=1)
retouche = abimer("retouche", lambda u: u[2]["passages"][1].update(texte="autre"))
assert "passage différent : art_16.pt_a" in lancer(retouche, "--verifier", attendu=1)

# Une archive qui n'est pas celle du manifeste est refusée.
autre = tmp / "autre"
autre.mkdir()
(autre / "archive.html").write_bytes((fixture / "archive.html").read_bytes() + b"\n")
assert "différent du manifeste" in lancer(neuf("refus"), archives=autre, attendu=1)
print("contrôle : reproduction, unités, identifiants et empreinte conformes")
# Renvois : internes à l'extrait, hors extrait, ou internes non résolus.


def renvois(ident, ps=passages):
    return [(r["cible"], r["statut"]) for r in ps[ident]["renvois"]]


assert renvois("art_6.par_1") == [("art_6.par_1.pt_a", "interne"), ("art_6.par_1.pt_b", "interne")]
assert renvois("art_6.par_1.pt_a") == [("anx_I", "hors_extrait")]
assert renvois("art_6.par_1.pt_b") == [("art_6.par_1.pt_a", "interne")]
assert renvois("art_6.par_2") == [
    ("art_6.par_1", "interne"), ("anx_III.pt_1", "interne"), ("art_40", "hors_extrait")]
assert renvois("art_6.par_2.al_3") == [
    ("art_6.par_2", "interne"), ("art_6.par_2.al_2.pt_a", "interne")]
assert renvois("art_16.pt_a") == [("chap_III.sct_2", "hors_extrait")] + [
    (f"art_{n}", "hors_extrait") for n in (102, 103, 104)]
assert renvois("art_27.par_1") == [
    ("anx_III.pt_1.pt_a", "interne"), ("anx_III.pt_1.pt_b", "interne")]
# Un autre acte ne reçoit jamais un identifiant de ce règlement ; « point operation » n'est pas un renvoi.
assert passages["art_3.pt_1a"]["renvois"] == [
    {"texte": "Article\xa01(2), point (c), of Regulation (EU) No 9999/1", "cible": None,
     "statut": "hors_extrait", "acte": "Regulation (EU) No 9999/1"},
    {"texte": "point (2) of the Annex to\xa0Recommendation 9998/2/EC", "cible": None,
     "statut": "hors_extrait", "acte": "Annex to Recommendation 9998/2/EC"}]
assert renvois("art_3.pt_1") == renvois("art_6.par_2.al_2.pt_a") == []
assert "⟦outside the extract: art_40⟧" in md


def variante(nom, remplacement):
    """Les renvois de l'article 26, dont le texte est remplacé, et le dossier de l'extrait."""
    archives, dossier = tmp / f"archives-{nom}", neuf(nom)
    archives.mkdir()
    ancien = "See paragraph 1 and Article 6(1), point (b)."
    page = (fixture / "archive.html").read_text(encoding="utf-8")
    assert ancien in page
    page = page.replace(ancien, remplacement)
    (archives / "archive.html").write_text(page, encoding="utf-8")
    donnees = json.loads((dossier / "manifeste.json").read_text(encoding="utf-8"))
    donnees["sha256"] = hashlib.sha256(page.encode("utf-8")).hexdigest()
    (dossier / "manifeste.json").write_text(json.dumps(donnees), encoding="utf-8")
    lancer(dossier, archives=archives)
    return lire(dossier)[1]["art_26.par_1"]["renvois"], dossier, archives


# Les tournures du droit de l'Union, dans les deux sens de lecture.
formes = {
    "Article 6(1)": ["art_6.par_1"],
    "Article 6(1)(b)": ["art_6.par_1.pt_b"],
    "Article 6(1) and (2)": ["art_6.par_1", "art_6.par_2"],
    "Articles 6(1)(a) and (b), 6(2) and 16": ["art_6.par_1.pt_a", "art_6.par_1.pt_b", "art_6.par_2", "art_16"],
    "paragraph 1(b) of Article 6": ["art_6.par_1.pt_b"],
    "Article 6(1), points (a) and (b)": ["art_6.par_1.pt_a", "art_6.par_1.pt_b"],
    "point (b) of Article 6(1)": ["art_6.par_1.pt_b"],
    "the second subparagraph of paragraph 2 of Article 6": ["art_6.par_2.al_2"],
    "Article 6(2), first subparagraph": ["art_6.par_2"],
    "point (a) of the second subparagraph of Article 6(2)": ["art_6.par_2.al_2.pt_a"],
    "Article 3, points (1) and (1a)": ["art_3.pt_1", "art_3.pt_1a"],
    "Article 16 or 27": ["art_16", "art_27"],
    "Annex III, point 1(b)": ["anx_III.pt_1.pt_b"],
    "Annex III, point 1, point (b)": ["anx_III.pt_1.pt_b"],
    "point (b) of point 1 of Annex III": ["anx_III.pt_1.pt_b"],
    "Section 2 of Chapter III": ["chap_III.sct_2"],
    "Article 6(1) of this Regulation": ["art_6.par_1"],
}
for n, (forme, cibles) in enumerate(formes.items()):
    lus = [(r["cible"], r["statut"]) for r in variante(f"forme-{n}", f"See {forme}.")[0]]
    assert [c for c, _ in lus] == cibles and "non_resolu" not in [s for _, s in lus], (forme, lus)

# Un autre acte, numéroté ou non : hors extrait, sans identifiant.
for n, (forme, acte) in enumerate({
    "Article 6(1) and (2) of Regulation (EU) 2016/679": "Regulation (EU) 2016/679",
    "Articles 6 and 16 of Commission Implementing Decision 2002/16/EC": "Commission Implementing Decision 2002/16/EC",
    "point 1 of Annex III to Directive (EU) 2016/680": "Directive (EU) 2016/680",
    "Article 6 of that Regulation": "that Regulation",
    "Article 16 TFEU": "TFEU",
    "Article 6 of the Charter": "the Charter",
}.items()):
    lus = variante(f"acte-{n}", f"See {forme}.")[0]
    assert [(r["cible"], r["statut"], r.get("acte")) for r in lus] == [(None, "hors_extrait", acte)], (forme, lus)

# Le filet : une forme que la grammaire ne lit pas en entier ressort, au lieu d'une cible trop large.
for n, (forme, reste) in enumerate({
    "the next subparagraph": "next subparagraph", "the last paragraph": "last paragraph",
    "the first and second subparagraphs": "second subparagraphs",
    "Annexes I and III": "Annexes I", "recital (12)": "recital (12)", "article 6": "article 6",
    "Article 6 and (2)": "Article 6 and (2)", "Article 6(1) to (2)": "Article 6(1) to (2)",
    "Annex III and IV": "Annex III and IV", "paragraph 1 of Section 2": "paragraph 1 of Section 2",
    "Article 6(1), points (a) to (b)": "Article 6(1), points (a) to (b)",
    "Article 6 thereof": "Article 6 thereof", "Article 6 of the Protocol": "Article 6 of the Protocol",
}.items()):
    lus = variante(f"filet-{n}", f"See {forme}.")[0]
    assert reste in [r["texte"] for r in lus if r["statut"] == "non_resolu"], (forme, lus)
    assert not [r["cible"] for r in lus if r["cible"]], (forme, lus)

# Un renvoi interne sans cible est signalé, sans être confondu avec une cible hors extrait.
lus, base, archives = variante("non-resolu", "See paragraphs 1 and 9, the next subparagraph and point (4a).")
lus = [(r["cible"], r["statut"]) for r in lus]
assert ("art_26.par_1", "interne") in lus and ("art_26.par_9", "non_resolu") in lus
sortie = lancer(base, "--verifier", archives=archives, attendu=1)
for cible in ("art_26.par_9", "next subparagraph", "art_26.par_1.pt_4a"):
    assert f"renvoi non résolu : art_26.par_1 → {cible}" in sortie, sortie
print("renvois : internes, hors extrait et non résolus distingués")
PY
