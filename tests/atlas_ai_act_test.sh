#!/usr/bin/env bash
# Le wiki AI Act dans l'interface Atlas (docs/atlas-search/serve.py --ai-act), avec une doublure de qmd,
# un extrait et un wiki fictifs. Ni réseau, ni vrai qmd, ni navigateur.
set -euo pipefail
cd "$(dirname "$0")/.."

# Une base créée par new-kb.sh reçoit les tests sans la démo ni le pilote.
if [[ ! -d docs/atlas-search || ! -d docs/ai-act-ux/lecteur ]]; then
  echo "ignoré : démo Atlas ou pilote AI Act absent (docs/atlas-search, docs/ai-act-ux)"
  exit 0
fi

tmp=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/atlas-ai-act.XXXXXX")" && pwd -P)
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"

# La doublure note ses arguments et les fichiers indexés, puis rend toujours les deux mêmes passages.
cat >"$tmp/bin/qmd" <<'PY'
#!/usr/bin/env python3
import json
import os
import sys
from pathlib import Path

args = sys.argv[1:]
appel = {"args": args}
if args[:2] == ["collection", "add"]:
    appel["indexes"] = {p.name: p.read_text(encoding="utf-8") for p in Path(args[2]).rglob("*")}
with open(os.environ["DOUBLURE_JOURNAL"], "a", encoding="utf-8") as journal:
    journal.write(json.dumps(appel) + "\n")
if args[0] in ("query", "search"):
    print("#a,0.90,qmd://ai-act/art_2.par_1.pt_a.md\n#b,0.40,qmd://ai-act/anx_I.pt_1.md")
PY
chmod +x "$tmp/bin/qmd"

python3 -I - "$tmp" <<'PY'
import http.client
import json
import math
import os
import re
import runpy
import shutil
import subprocess
import sys
from contextlib import contextmanager
from itertools import combinations
from pathlib import Path

tmp = Path(sys.argv[1])


def passage(ident, parent, texte, numero=None):
    nature = {"par": "paragraphe", "pt": "point", "al": "alinéa"}[ident.rsplit(".", 1)[1].split("_")[0]]
    return {"id": ident, "type": nature, "parent": parent, "texte": texte, "renvois": [],
            **({"numero": numero} if numero else {})}


def unite(ident, numero, titre, *passages):
    return {"id": ident, "numero": numero, "titre": titre, "renvois": [], "passages": list(passages)}


# Un règlement inventé, avec du balisage dans le texte : une donnée, jamais du code.
extrait = tmp / "extrait.json"
extrait.write_text(json.dumps({
    "source": {"url": "https://exemple.invalid/<kite>", "celex": "02031R0007-20330201",
               "date_collecte": "2033-02-05", "langue": "en", "sha256": "0" * 64},
    "unites": [
        unite("art_2", "Article 2", "Kites", passage("art_2.par_1", "art_2", "A kite shall have a tail:", "1."),
              passage("art_2.par_1.pt_a", "art_2.par_1", "made of <b>paper</b>;", "(a)"),
              passage("art_2.par_1.al_2", "art_2.par_1", "The first subparagraph shall not apply indoors.")),
        unite("art_10", "Article 10", "Strings", passage("art_10.par_1", "art_10", "A string shall hold.", "1.")),
        unite("anx_I", "ANNEX I", "Colours", passage("anx_I.pt_1", "anx_I", "Red.", "1.")),
    ]}), encoding="utf-8")

base = tmp / "base"
PAGES = {
    "index": ("Index", "Start here.\n\n- [[limits|Limits]]\n- [[roles/flyer|Flyer]]\n- [[roles/builder|Builder]]\n"
                       "- [[sources/article-2|Article 2]]\n- [[sources/article-10|Article 10]]\n"),
    "log": ("Log", "- [[roles/flyer]]\n"),
    "limits": ("Limits", "# The limits\n\n> A note.\n\nSee [[roles/flyer|the flyer]].\n"),
    # L'annexe entière, une ancre et un fichier inconnus : aucun passage n'est cité.
    "roles/builder": ("Builder", "# Builder\n\nWorks with the [[roles/flyer|flyer]] and [[roles/flyer|again]]. "
                                 "[[raw/md/annex-i|Annex I]], [[raw/md/article-2#art_2.par_9|Article 2(1)]], "
                                 "[[raw/md/article-9#art_2.par_1|Article 2(1)]].\n"),
    "roles/flyer": ("Flyer", "# Flyer\n\n<script>alert(1)</script> Flies "
                             "([[raw/md/article-2#art_2.par_1|Article 2(1)]]). See [[roles/builder]]. "
                             "Again ([[raw/md/article-2#art_2.par_1|Article 2(1)]]; "
                             "[[raw/md/article-2#art_2.par_1.pt_a|Article 2(1), point (a)]]).\n"),
    "sources/article-2": ("article-2", "# Article 2: Kites\n\nA tail ([[raw/md/article-2#art_2.par_1|Article 2(1)]]). See [[index]].\n"),
    "sources/article-10": ("article-10", "# Article 10: Strings\n\nA string.\n"),
    "topics/unlisted": ("Unlisted", "# Unlisted\n\nMissing from the index.\n"),
}
for slug, (titre, corps) in PAGES.items():
    fichier = base / "wiki" / (slug + ".md")
    fichier.parent.mkdir(parents=True, exist_ok=True)
    fichier.write_text(f'---\ntitle: "{titre}"\n---\n{corps}', encoding="utf-8")
(base / "raw").mkdir()
(base / "raw/secret.md").write_text("SECRET", encoding="utf-8")

corpora = runpy.run_path("docs/atlas-search/corpora.py")
ai_act = corpora["ai_act"]
corpus = ai_act(base, extrait)

# Les documents : les seules unités de l'extrait, et la désignation de chaque passage.
assert [(d["path"], d["title"]) for d in corpus["documents"]] == [
    ("raw/md/article-2", "Article 2: Kites"), ("raw/md/article-10", "Article 10: Strings"),
    ("raw/md/annex-i", "Annex I: Colours")]
sections = {s["id"]: s for d in corpus["documents"] for s in d["sections"]}
assert {i: s["title"].replace("\u00a0", " ") for i, s in sections.items()} == {
    "art_2.par_1.md": "Article 2(1)", "art_2.par_1.pt_a.md": "Article 2(1), point (a)",
    "art_2.par_1.al_2.md": "Article 2(1), second subparagraph", "art_10.par_1.md": "Article 10(1)",
    "anx_I.pt_1.md": "Annex I, point 1"}
assert [s["level"] for s in corpus["documents"][0]["sections"]] == [0, 1, 1]
assert sections["art_2.par_1.pt_a.md"]["body"] == "made of <b>paper</b>;"

# Les pages : l'ordre de l'index, puis les autres ; le titre « # » plutôt que celui du frontmatter.
pages = corpus["pages"]
assert list(pages) == ["index", "limits", "roles/flyer", "roles/builder", "sources/article-2",
                       "sources/article-10", "log", "topics/unlisted"], list(pages)
assert pages["sources/article-2"]["title"] == "Article 2: Kites"
assert not pages["limits"]["body"].startswith("# ")
assert {s: p["kind"] for s, p in pages.items()} == {
    "index": "other", "log": "other", "limits": "scope", "roles/flyer": "roles", "roles/builder": "roles",
    "sources/article-2": "sources", "sources/article-10": "sources", "topics/unlisted": "topics"}

# « Cited in » : les pages qui citent ce passage même, une fois chacune, dans l'ordre de l'index. Citer
# un document entier ne cite aucun de ses passages, ni citer un point son paragraphe.
assert {i: s["cited"] for i, s in sections.items() if s["cited"]} == {
    "art_2.par_1.md": ["roles/flyer", "sources/article-2"], "art_2.par_1.pt_a.md": ["roles/flyer"]}
assert {d["slug"]: d["cited"] for d in corpus["documents"]} == {
    "article-2": [], "article-10": [], "annex-i": ["roles/builder"]}

# L'accueil ne propose la page du déployeur que si la base en a une.
assert "#wiki/" not in corpus["texts"]["intro"]

# Le réseau : ni index, ni journal, ni citation ; toujours la même disposition.
reseau = corpus["settings"]["layout"]
assert [n["label"] for n in reseau] == ["The limits", "Flyer", "Builder", "Article 2", "Article 10", "Unlisted"]
assert reseau == ai_act(base, extrait)["settings"]["layout"]
assert corpus["settings"]["home"] in pages

# Trois pages ne sont jamais alignées : aucun lien ne passe par le cercle d'une troisième. Du même côté,
# les noms sont sur des lignes différentes, à intervalles égaux.
for n in range(1, 41):
    ronde = corpora["ring"]([str(i) for i in range(n)])
    assert len({(round(p["x"], 6), round(p["y"], 6)) for p in ronde}) == n
    assert all(-1e-6 <= p[axe] <= 100 + 1e-6 for p in ronde for axe in "xy")
    for a, b, c in combinations(ronde, 3):
        aire = (b["x"] - a["x"]) * (c["y"] - a["y"]) - (c["x"] - a["x"]) * (b["y"] - a["y"])
        assert abs(aire) > 1e-3, (n, a, b, c)
    for cote in ("left", "right"):
        lignes = sorted(p["y"] for p in ronde if p["side"] == cote)
        assert all(math.isclose(b - a, 200 / n) for a, b in zip(lignes, lignes[1:]))

# Aucun lien symbolique, vers une page, un dossier ou le wiki entier, et pas de base sans page.
for lien, cible in (("wiki/roles/leak.md", "raw/secret.md"), ("wiki/leak", "raw"), ("wiki", "elsewhere")):
    copie = tmp / "copie"
    shutil.copytree(base, copie)
    if lien == "wiki":
        (copie / "wiki").rename(copie / "elsewhere")
    (copie / lien).symlink_to(copie / cible)
    try:
        ai_act(copie, extrait)
    except ValueError as erreur:
        assert "symbolic link" in str(erreur), erreur
    else:
        raise AssertionError(f"lien symbolique servi : {lien}")
    shutil.rmtree(copie)
(tmp / "sans-titre/wiki").mkdir(parents=True)
(tmp / "sans-titre/wiki/index.md").write_text("Sans frontmatter.\n", encoding="utf-8")
for vide in (tmp / "bin", tmp / "absent", tmp / "sans-titre"):
    try:
        ai_act(vide, extrait)
    except (OSError, ValueError):
        continue
    raise AssertionError(f"base sans wiki lisible acceptée : {vide}")

# Le titre se lit avec ou sans guillemets, comme pour le lint. Une base sans page de sujet est refusée, et dit pourquoi.
index = tmp / "sans-titre/wiki/index.md"
for titre in ("Index", "'Index'", '"Index"'):
    index.write_text(f"---\ntitle: {titre}\n---\nTexte.\n", encoding="utf-8")
    assert corpora["read_page"](index.parent.resolve(), "index")["title"] == "Index", titre
try:
    ai_act(tmp / "sans-titre", extrait)
except ValueError as erreur:
    assert "No page about a role" in str(erreur), erreur
else:
    raise AssertionError("base sans page de sujet acceptée")

journal = tmp / "journal.jsonl"


@contextmanager
def servir(*options):
    """L'adresse du serveur lancé avec ces options, depuis un autre dossier que le dépôt."""
    serveur = subprocess.Popen(
        [sys.executable, "-I", str(Path("docs/atlas-search/serve.py").resolve()), "--port", "0", *options], cwd=tmp,
        env={**os.environ, "PATH": f"{tmp / 'bin'}{os.pathsep}{os.environ['PATH']}", "DOUBLURE_JOURNAL": str(journal)},
        stdout=subprocess.PIPE, stderr=(tmp / "stderr").open("w"), text=True)
    try:
        hote = next((m[1] for m in (re.search(r"http://(127\.0\.0\.1:\d+)", ligne) for ligne in serveur.stdout) if m), None)
        assert hote, (tmp / "stderr").read_text()
        yield hote
    finally:
        serveur.terminate()
        serveur.wait()


# Sans chemin, le wiki publié dans le dépôt : ses pages, et l'accueil qui mène à celle du déployeur.
with servir("--ai-act") as hote:
    connexion = http.client.HTTPConnection(hote, timeout=20)
    connexion.request("GET", "/wiki")
    servies = set(json.loads(connexion.getresponse().read()))
    connexion.request("GET", "/")
    accueil = connexion.getresponse().read().decode("utf-8")
    connexion.close()
publiees = Path("docs/ai-act-ux/base/wiki")
assert servies == {p.relative_to(publiees).with_suffix("").as_posix() for p in publiees.rglob("*.md")}
assert 'href="#wiki/roles/deployer"' in accueil and "roles/deployer" in servies

# Le serveur, sur le vrai extrait et le wiki fictif.
journal.unlink()
with servir("--ai-act", str(base)) as hote:
    def appeler(methode, chemin, corps=None, **entetes):
        connexion = http.client.HTTPConnection(hote, timeout=20)
        connexion.request(methode, chemin, corps, {k.replace("_", "-"): v for k, v in entetes.items()})
        reponse = connexion.getresponse()
        texte = reponse.read().decode("utf-8")
        connexion.close()
        return reponse, texte

    reponse, accueil = appeler("GET", "/")
    assert reponse.status == 200
    assert "default-src 'self'" in reponse.headers["Content-Security-Policy"]
    lisible = " ".join(re.sub(r"<[^>]+>", " ", accueil).split())
    # Toujours visible : la version, l'extrait partiel, l'absence de relecture humaine. Le reste s'ouvre à la
    # demande, sans script. Dans le lecteur aussi, dont la fenêtre couvre l'en-tête.
    entete, lecteur = re.findall(r"<details[^>]*><summary>(.*?)</summary>(.*?)</details>", accueil, re.DOTALL)
    for resume, detail in (entete, lecteur):
        assert "Consolidated version of 27 July 2026" in resume and "Partial extract" in resume, resume
        assert "Articles 3, 6, 16, 26 and 27 and Annex III only" in detail and "Official Journal is authentic" in detail
    assert "not reviewed by a human" in entete[0] and "review" not in "".join(lecteur)
    assert "written by a language model" in entete[1] and "not legal advice" in entete[1]
    assert "linked wiki" in lisible
    assert "Atlas" not in accueil and 'lang="fr"' not in accueil

    for chemin in ("/app.js", "/wiki.js", "/network.js", "/previews.js", "/style.css", "/corpus.js"):
        assert appeler("GET", chemin)[0].status == 200, chemin
    assert set(json.loads(appeler("GET", "/wiki")[1])) == set(PAGES)
    assert "<script>" in json.loads(appeler("GET", "/wiki/roles/flyer")[1])
    for chemin in ("/wiki/roles/absent", "/wiki/../raw/secret", "/wiki/%2e%2e/raw/secret", "/raw/secret.md",
                   "/corpora.py", "/index.html"):
        reponse, texte = appeler("GET", chemin)
        assert reponse.status == 404 and "SECRET" not in texte, chemin
    assert appeler("GET", "/wiki", Host="exemple.invalid")[0].status == 403

    documents = json.loads(appeler("GET", "/documents")[1])
    titres = {s["id"]: s["title"].replace("\u00a0", " ") for d in documents for s in d["sections"]}
    assert len(titres) == 179
    assert titres["art_6.par_3.al_2.pt_a.md"] == "Article 6(3), second subparagraph, point (a)"

    json_, origine = "application/json", "http://" + hote
    for mode in ("hybrid", "semantic", "keyword"):
        reponse, texte = appeler("POST", "/search", json.dumps({"mode": mode, "query": "paper tail?"}),
                                 Content_Type=json_, Origin=origine)
        assert (reponse.status, json.loads(texte)) == (200, ["art_2.par_1.pt_a.md", "anx_I.pt_1.md"])
    assert appeler("POST", "/search", "{}", Content_Type=json_, Origin="http://exemple.invalid")[0].status == 403

    appels = [json.loads(ligne) for ligne in journal.read_text(encoding="utf-8").splitlines()]
    indexes = appels[0]["indexes"]
    assert set(indexes) == set(titres), "seuls les passages sont indexés"
    fin = ["-c", "ai-act", "-n", "10", "--files"]
    assert [a["args"] for a in appels[2:]] == [
        ["query", "lex: paper tail\nvec: paper tail?", "--no-rerank", *fin],
        ["query", "vec: paper tail?", "--no-rerank", *fin], ["search", "paper tail", *fin]]
print("AI Act dans l'interface Atlas : pages, passages, réseau, recherche et refus conformes")
PY
