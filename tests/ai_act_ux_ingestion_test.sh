#!/usr/bin/env bash
# Conversion de l'extrait du pilote AI Act en Markdown et contrôle des citations du wiki, sur une
# fixture et des pages fictives, sans réseau ni qmd.
set -euo pipefail
cd "$(dirname "$0")/.."

# Une base créée par new-kb.sh reçoit les tests sans le pilote.
if [[ ! -d docs/ai-act-ux ]]; then
  echo "ignoré : pilote AI Act absent (docs/ai-act-ux)"
  exit 0
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/ai-act-ux-ingestion.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

python3 -I - "$tmp" <<'PY'
import json
import os
import subprocess
import sys
from pathlib import Path

tmp = Path(sys.argv[1])
fixture = Path("tests/fixtures/ai-act-ux").resolve()
pilote = Path("docs/ai-act-ux").resolve()


def lancer(script, *args, attendu=0):
    r = subprocess.run([sys.executable, "-I", str(pilote / script), *map(str, args)],
                       env={**os.environ, "AI_ACT_UX_DIR": str(fixture)}, capture_output=True, text=True)
    sortie = r.stdout + r.stderr
    assert r.returncode == attendu, f"code {r.returncode}, attendu {attendu}\n{sortie}"
    assert "Traceback" not in sortie, sortie
    return sortie


# Un extrait fictif, avec un CELEX de version consolidée, dont le lecteur tire la date affichée.
manifeste = json.loads((fixture / "manifeste.json").read_text(encoding="utf-8"))
(tmp / "manifeste.json").write_text(json.dumps({**manifeste, "celex": "02033R0009-20340201"}), encoding="utf-8")
lancer("extraire.py", "--dossier", tmp)
extrait = tmp / "extrait.json"


def base(nom):
    dossier = tmp / nom
    (dossier / "wiki").mkdir(parents=True)
    (dossier / "kb.env").write_text(f"KB_NAME={nom}\n", encoding="utf-8")
    return dossier


def convertir(dossier, *options, attendu=0):
    return lancer("convertir.py", dossier, "--extrait", extrait, *options, attendu=attendu)


# --- Conversion : un fichier par unité, imbrication, identifiants et renvois hors extrait ------
une = base("une")
assert "6 unités, 19 passages" in convertir(une)
md = une / "raw/md"
assert sorted(p.name for p in md.iterdir()) == [
    "annex-iii.md", "article-16.md", "article-26.md", "article-27.md", "article-3.md", "article-6.md"]
article = (md / "article-6.md").read_text(encoding="utf-8")
assert article.startswith('---\nsource: "docs/ai-act-ux/extrait.json"\n'), article
for attendu in ('unite: "art_6"\n', 'celex: "02033R0009-20340201"\n', "\n# Article 6: Heading 6\n", "1 February 2034",
                "https://exemple.invalid/acte/eng#art_6",
                "\n- `art_6.par_1` 1. Two conditions, referred to in points (a) and (b):\n"
                "  - `art_6.par_1.pt_a` (a) condition alpha of Annex I; ⟦outside the extract: anx_I⟧\n",
                "\n  - `art_6.par_2.al_2` The second case applies where:\n"
                "    - `art_6.par_2.al_2.pt_a` (a) exception gamma, from a technical point of view.\n"):
    assert attendu in article, (attendu, article)
assert "Marked ▼M1 on EUR-Lex: `art_3.pt_1a`." in (md / "article-3.md").read_text(encoding="utf-8")
assert "▼" not in article
convertir(une, "--verifier")
print("conversion : fichiers, imbrication, renvois et marques conformes")

# --- Vérification : chaque écart avec l'extrait est nommé --------------------------------------


def abimer(nom, fichier, ancien, nouveau):
    dossier = base(nom)
    convertir(dossier)
    chemin = dossier / "raw/md" / fichier
    contenu = chemin.read_text(encoding="utf-8")
    assert ancien in contenu, ancien
    chemin.write_text(contenu.replace(ancien, nouveau), encoding="utf-8")
    return convertir(dossier, "--verifier", attendu=1)


assert "passage différent : art_6.par_2.al_2.pt_a" in abimer("mot", "article-6.md", "exception gamma", "exception delta")
assert "passage différent : art_6.par_1.pt_a" in abimer("renvoi", "article-6.md", " ⟦outside the extract: anx_I⟧", "")
assert "passage différent : art_6.par_2.al_2.pt_a" in abimer(
    "niveau", "article-6.md", "    - `art_6.par_2.al_2.pt_a`", "  - `art_6.par_2.al_2.pt_a`")
assert "passage manquant : anx_III.pt_1.pt_a.al_2" in abimer(
    "perte", "annex-iii.md", "    - `anx_III.pt_1.pt_a.al_2` Except case zero;\n", "")
assert "passage en trop : art_6.par_9" in abimer("ajout", "article-6.md", "\n- `art_6.par_2`", "\n- `art_6.par_9` 9. New.\n- `art_6.par_2`")
assert "article-6.md : modifié hors des passages" in abimer("titre", "article-6.md", "# Article 6: Heading 6", "# Article 6: Other")
assert "article-6.md : modifié hors des passages" in abimer("note", "article-6.md", "\n# Article 6", "\nAdded by hand.\n# Article 6")

(une / "raw/md/article-26.md").unlink()
(une / "raw/md/intrus.md").write_text("x", encoding="utf-8")
sortie = convertir(une, "--verifier", attendu=1)
assert "conversion absente : article-26.md" in sortie and "fichier inattendu : intrus.md" in sortie, sortie
(une / "raw/md/intrus.md").unlink()
convertir(une)
# Le nom du fichier vient de l'identifiant, contrôlé à la lecture : un numéro ne fait pas sortir de raw/md/.
piege = json.loads(extrait.read_text(encoding="utf-8"))
piege["unites"][0]["numero"] = "../originals/Article 3"
(tmp / "piege.json").write_text(json.dumps(piege), encoding="utf-8")
sortie = lancer("convertir.py", base("piege"), "--extrait", tmp / "piege.json")
assert sorted(p.name for p in (tmp / "piege/raw").rglob("*.md")) == sorted(p.name for p in md.iterdir())
assert not (tmp / "piege/raw/originals").exists()
# Un dossier qui n'est pas une base n'est pas touché.
(tmp / "ailleurs").mkdir()
assert "kb.env" in convertir(tmp / "ailleurs", attendu=1)
assert not list((tmp / "ailleurs").iterdir())
print("vérification : textes, imbrication, renvois, ajouts et manques contrôlés")

# --- Citations : cible, fichier, libellé --------------------------------------------------------


def citer(texte, nom="page.md", attendu=0, glossaire=None):
    for ancienne in (une / "wiki").rglob("*.md"):
        ancienne.unlink()
    (une / "wiki" / nom).parent.mkdir(exist_ok=True)
    (une / "wiki" / nom).write_text(texte, encoding="utf-8")
    (une / "GLOSSARY.md").write_text(glossaire or "", encoding="utf-8")
    return lancer("citations.py", une, "--extrait", extrait, attendu=attendu)


JUSTES = """---
title: "Page"
---
# Page

Alpha ([[raw/md/article-6#art_6.par_1|Article 6(1)]]), beta
([[raw/md/article-6#art_6.par_1.pt_b|Article 6(1), point (b)]]).

- Gamma ([[raw/md/article-6#art_6.par_2.al_2.pt_a|Article 6(2), second subparagraph, point (a)]]).
- Delta ([[raw/md/article-6#art_6.par_2.al_2.pt_a|Article 6(2)(a)]]).
- Thing ([[raw/md/article-3#art_3.pt_1a|Article 3, point (1a)]]).
- Intro ([[raw/md/article-16#art_16.al_1|Article 16, introductory wording]]).
- Case ([[raw/md/annex-iii#anx_III.pt_1.pt_b|Annex III, point 1(b)]]).
- Whole ([[raw/md/article-26|Article 26]]).
"""
sortie = citer(JUSTES)
assert "1 page(s), 8 citations" in sortie, sortie
# Deux citations du même passage n'en font qu'un ; une unité entière citée ne couvre aucun passage.
assert "6 passages cités sur 19" in sortie, sortie
assert "passage non cité : art_26.par_1" in sortie and "passage non cité : art_6.par_1\n" not in sortie, sortie
assert "paragraphe sans citation" not in sortie, sortie

for lien, motif in {
    "[[raw/md/article-6#art_6.par_7|Article 6(7)]]": "identifiant inconnu",
    "[[raw/md/article-3#art_6.par_1|Article 6(1)]]": "mauvais fichier",
    "[[raw/md/article-9#art_9.par_1|Article 9(1)]]": "fichier inconnu",
    "[[raw/md/article-6#art_6.par_1|Article 6(2)]]": "libellé",
    "[[raw/md/article-6#art_6.par_1|Article 6]]": "libellé",
    "[[raw/md/article-6#art_6.par_1|Articles 6(1) and 16]]": "libellé",
    "[[raw/md/article-6#art_6.par_1|the first rule]]": "libellé",
    "[[raw/md/article-6#art_6.par_1]]": "libellé",
    "[[raw/md/article-6#art_6.par_1.pt_a|Article 6(1), point (a), of Regulation (EU) No 9999/1]]": "libellé",
    "[[raw/md/article-6#art_6.par_1|Article 6(1) and (2) of Regulation (EU) 2016/679]]": "libellé",
    "[[raw/md/article-26|Article 27]]": "libellé",
    "[[raw/md/article-26#|Article 26]]": "identifiant inconnu",
}.items():
    sortie = citer(f"# Page\n\nText\n({lien}).\n", attendu=1)
    assert f"citation fautive : wiki/page.md:4 : {motif}" in sortie, (lien, sortie)
# Le glossaire est contrôlé, sans compter parmi les pages qui citent.
sortie = citer(JUSTES, attendu=1, glossaire="- x ([[raw/md/article-6#art_6.par_8|Article 6(8)]])\n")
assert "citation fautive : GLOSSARY.md:1 : identifiant inconnu" in sortie and "1 page(s), 8 citations" in sortie, sortie
# Ni un libellé fautif, ni un chemin de page qui porte un nom connu ne sont réaffichés.
(une / "raw/md/noms-connus.txt").write_text("Zoé Fictive\n", encoding="utf-8")
FAUTE = "# Page\n\nText ([[raw/md/article-6#art_6.par_1|Zoé Fictive]]).\n\nUncited.\n"
for nom in ("page.md", "Zoé Fictive.md"):
    sortie = citer(FAUTE, nom=nom, attendu=1)
    assert "attendu Article 6(1)" in sortie and "Fictive" not in sortie, sortie
assert "[chemin masqué]:3" in sortie and "[chemin masqué]:5" in sortie, sortie
(une / "raw/md/noms-connus.txt").unlink()
# Un lien symbolique est refusé sans que sa cible soit lue.
(tmp / "dehors.md").write_text("Outside ([[raw/md/article-6#art_6.par_7|secret]]).\n", encoding="utf-8")
for lien in (une / "wiki/lien.md", une / "GLOSSARY.md"):
    citer(JUSTES)
    lien.unlink(missing_ok=True)
    lien.symlink_to(tmp / "dehors.md")
    sortie = lancer("citations.py", une, "--extrait", extrait, attendu=1)
    assert "lien symbolique" in sortie and "identifiant inconnu" not in sortie, sortie
    lien.unlink()
print("citations : cible, fichier et libellé contrôlés")

# --- Ce qui reste à relire : signalé, sans échec -----------------------------------------------
sortie = citer("""---
title: "Page"
---
# Page

> Reading note without a citation.

Uncited statement
on two lines.

Two things follow:

- Cited ([[raw/md/article-6#art_6.par_1|Article 6(1)]]).
- Uncited item
  - Uncited nested item.
- [[sources/article-6|Article 6]]

## None

None

<!-- a comment,
on two lines -->
""")
lignes = [li for li in sortie.splitlines() if li.startswith("paragraphe sans citation")]
assert lignes == [f"paragraphe sans citation : wiki/page.md:{n}" for n in (8, 14, 15)], sortie
# Ce que seules les pages de sources citent se voit à part.
sortie = citer(JUSTES, nom="sources/article-6.md")
assert "6 passages cités sur 19, dont 0 hors de wiki/sources/" in sortie, sortie
# L'index et le journal ne sont pas des pages à citer.
assert "paragraphe sans citation" not in citer("Uncited.\n", nom="index.md")
print("relecture : passages non cités et paragraphes sans citation signalés")
PY
