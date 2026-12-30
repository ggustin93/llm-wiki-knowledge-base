#!/usr/bin/env bash
# Contrôle et scellement du jeu de test du pilote AI Act, sur un jeu fictif, sans réseau ni qmd.
set -euo pipefail
cd "$(dirname "$0")/.."

# Une base créée par new-kb.sh reçoit les tests sans le pilote.
if [[ ! -d docs/ai-act-ux ]]; then
  echo "ignoré : pilote AI Act absent (docs/ai-act-ux)"
  exit 0
fi

tmp=$(mktemp -d "${TMPDIR:-/tmp}/ai-act-ux-scellement.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

python3 -I - "$tmp" <<'PY'
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

tmp = Path(sys.argv[1]).resolve()
fixture = Path("tests/fixtures/ai-act-ux-scellement").resolve()
script = Path("docs/ai-act-ux/sceller.py").resolve()
(tmp / "qmd").mkdir()
ENV = {k: v for k, v in os.environ.items() if k not in ("AI_ACT_UX_JEU", "AI_ACT_UX_DIR")}
ENV["QMD_CONFIG_DIR"] = str(tmp / "qmd")
SECRETS = ("gardienne", "FIXTURE,", "secret", "erreur inventée", "lanterne")


def neuf(nom):
    """Un jeu et un dossier de dépôt neufs."""
    base = tmp / nom
    shutil.copytree(fixture, base)
    return base / "jeu", base / "depot"


def lancer(commande, jeu, depot, attendu=0, env=ENV, options=()):
    args = [sys.executable, "-I", str(script), commande, "--depot", str(depot), *options]
    r = subprocess.run(args + ([str(jeu)] if jeu else []), env=env, capture_output=True, text=True)
    sortie = r.stdout + r.stderr
    assert r.returncode == attendu, f"code {r.returncode}, attendu {attendu}\n{sortie}"
    for secret in SECRETS:
        assert secret not in sortie, f"contenu affiché : {secret}\n{sortie}"
    assert "Traceback" not in sortie, sortie
    return sortie


def empreinte(chemin):
    return hashlib.sha256(chemin.read_bytes()).hexdigest()


IDS = ["T-" + c for c in "QZ1A M4TB 7KPC R2VD H8WE 3NXF 9DLG B5YH C6JJ V7MK X3SL N4FM".split()]

# Un jeu valide passe le contrôle, se scelle, puis se vérifie.
jeu, depot = neuf("valide")
sortie = lancer("controler", jeu, depot)
assert "12 tâches" in sortie
for nom in ("taches.md", "corrige.md"):
    assert f"SHA-256 {nom} : {empreinte(jeu / nom)}\n" in sortie, sortie
assert not (depot / "scellement.json").exists()
lancer("sceller", jeu, depot)
m = json.loads((depot / "scellement.json").read_text(encoding="utf-8"))
assert set(m) == {"date", "questions", "corrige", "corpus", "extrait", "verification", "statut",
                  "taches"}, m
assert m["taches"] == IDS
assert m["questions"] == {"fichier": "taches.md", "sha256": empreinte(jeu / "taches.md")}
assert m["corrige"] == {"fichier": "corrige.md", "sha256": empreinte(jeu / "corrige.md")}
assert m["corpus"] == {"fichier": "manifeste.json", "sha256": empreinte(depot / "manifeste.json")}
assert m["extrait"] == {"fichier": "extrait.json", "sha256": empreinte(depot / "extrait.json")}
assert m["verification"] == {"fichier": "verification.md",
                             "sha256": empreinte(jeu / "verification.md")}
assert m["statut"] == "humain"
assert m["date"].startswith("20") and m["date"].endswith("+00:00"), m["date"]
brut = (depot / "scellement.json").read_text(encoding="utf-8")
assert "art_" not in brut and not any(s in brut for s in SECRETS), brut
assert "conformes" in lancer("verifier", jeu, depot)
# Le dossier du jeu vient aussi de la variable d'environnement.
lancer("verifier", None, depot, env={**ENV, "AI_ACT_UX_JEU": str(jeu)})
# Par défaut, il est dans le dossier des données, que AI_ACT_UX_DIR déplace ; AI_ACT_UX_JEU l'emporte.
donnees = tmp / "donnees"
shutil.copytree(jeu, donnees / "jeu-de-test")
lancer("verifier", None, depot, env={**ENV, "AI_ACT_UX_DIR": str(donnees)})
lancer("verifier", None, depot, env={**ENV, "AI_ACT_UX_DIR": str(tmp / "nulle-part"),
                                     "AI_ACT_UX_JEU": str(jeu)})
# Un scellement existant n'est jamais réécrit.
assert "déjà scellé" in lancer("sceller", jeu, depot, attendu=1)
assert (depot / "scellement.json").read_text(encoding="utf-8") == brut
print("scellement : jeu valide scellé, manifeste sans contenu")

# Le scellement dit qui a vérifié : un jeu relu par des modèles seuls ne passe pas pour relu.
HUMAIN = ["--exiger-humain"]
assert "vérification : humain" in lancer("verifier", jeu, depot, options=HUMAIN)
jeu, depot = neuf("relu-par-llm")
fiche = jeu / "verification.md"
fiche.write_text(fiche.read_text(encoding="utf-8").replace("Statut : humain", "Statut : LLM"),
                 encoding="utf-8")
assert "vérification : LLM" in lancer("sceller", jeu, depot)
assert json.loads((depot / "scellement.json").read_text(encoding="utf-8"))["statut"] == "LLM"
assert "vérification : LLM" in lancer("verifier", jeu, depot)
sortie = lancer("verifier", jeu, depot, attendu=1, options=HUMAIN)
assert "vérification humaine absente" in sortie and "conformes" not in sortie, sortie
# Changer le statut après coup ne suffit pas : l'attestation est scellée elle aussi.
fiche.write_text(fiche.read_text(encoding="utf-8").replace("Statut : LLM", "Statut : humain"),
                 encoding="utf-8")
sortie = lancer("verifier", jeu, depot, attendu=1, options=HUMAIN)
assert "modifié : verification.md" in sortie and "humaine absente" in sortie, sortie
# Ni changer le seul statut du scellement : il doit être celui de l'attestation.
jeu, depot = neuf("statut-reecrit")
fiche = jeu / "verification.md"
fiche.write_text(fiche.read_text(encoding="utf-8").replace("Statut : humain", "Statut : LLM"),
                 encoding="utf-8")
lancer("sceller", jeu, depot)
scellement = depot / "scellement.json"
scellement.write_text(scellement.read_text(encoding="utf-8").replace('"LLM"', '"humain"'), encoding="utf-8")
for options in ([], HUMAIN):
    sortie = lancer("verifier", jeu, depot, attendu=1, options=options)
    assert "statut du scellement" in sortie and "conformes" not in sortie, sortie
# L'option ne vaut que pour la vérification : ailleurs, elle serait ignorée sans le dire.
assert "--exiger-humain" in lancer("controler", jeu, depot, attendu=2, options=HUMAIN)
print("statut : humain ou LLM, scellé et exigible")

# Un octet de plus dans un fichier scellé, et la vérification le nomme.
for nom in ("taches.md", "corrige.md"):
    jeu, depot = neuf("modifie-" + nom)
    lancer("sceller", jeu, depot)
    with (jeu / nom).open("ab") as f:
        f.write(b" ")
    sortie = lancer("verifier", jeu, depot, attendu=1)
    autre = "corrige.md" if nom == "taches.md" else "taches.md"
    assert f"modifié : {nom}" in sortie and autre not in sortie, sortie
    (jeu / nom).unlink()
    assert f"absent : {nom}" in lancer("verifier", jeu, depot, attendu=1)
jeu, depot = neuf("corpus-change")
lancer("sceller", jeu, depot)
with (depot / "manifeste.json").open("ab") as f:
    f.write(b" ")
assert "modifié : manifeste.json" in lancer("verifier", jeu, depot, attendu=1)
# L'extrait valide les passages acceptés : un texte retouché après le scellement se voit.
jeu, depot = neuf("extrait-change")
lancer("sceller", jeu, depot)
extrait = (depot / "extrait.json").read_text(encoding="utf-8")
(depot / "extrait.json").write_text(extrait.replace("inventé art_1.par_1", "retouché art_1.par_1"),
                                    encoding="utf-8")
sortie = lancer("verifier", jeu, depot, attendu=1)
assert "modifié : extrait.json" in sortie and "manifeste.json" not in sortie, sortie
# Les exemples de développement ne sont pas scellés, mais ne reprennent jamais une des douze tâches.
jeu, depot = neuf("exemple-repris")
lancer("sceller", jeu, depot)
exemples = jeu / "exemples-dev.md"
exemples.write_text(exemples.read_text(encoding="utf-8").replace(
    "quel est l'exemple T-D1AA", "que dit la consigne sur la lampe " + IDS[0]), encoding="utf-8")
assert "T-D1AA : question d'une des douze tâches" in lancer("verifier", jeu, depot, attendu=1)
jeu, depot = neuf("jamais-scelle")
assert "aucun scellement" in lancer("verifier", jeu, depot, attendu=1)
print("vérification : toute modification invalide le scellement")

# Sans vérification attestée des douze tâches, rien n'est scellé.


def refus(nom, fichier, modifier, message, commande="sceller"):
    """Retouche un fichier d'un jeu neuf : la commande le refuse et n'écrit rien."""
    jeu, depot = neuf(nom)
    texte = (jeu / fichier).read_text(encoding="utf-8")
    nouveau = modifier(texte)
    assert nouveau != texte, f"{nom} : la retouche ne change rien"
    (jeu / fichier).write_text(nouveau, encoding="utf-8")
    sortie = lancer(commande, jeu, depot, attendu=1)
    assert message in sortie, f"{nom} : « {message} » attendu\n{sortie}"
    assert not (depot / "scellement.json").exists(), nom


jeu, depot = neuf("sans-verification")
(jeu / "verification.md").unlink()
assert "verification.md absent" in lancer("sceller", jeu, depot, attendu=1)
assert not (depot / "scellement.json").exists()
refus("sans-date", "verification.md", lambda t: t.replace("Date : 2026-01-15", ""), "date")
refus("date-fausse", "verification.md", lambda t: t.replace("2026-01-15", "2026-13-45"), "date")
refus("date-future", "verification.md", lambda t: t.replace("2026-01-15", "2999-01-01"), "date")
for nom, statut in (("sans-statut", ""), ("statut-inconnu", "Statut : relu\n"),
                    ("statut-double", "Statut : humain\nStatut : LLM\n")):
    refus(nom, "verification.md", lambda t: t.replace("Statut : humain\n", statut), "Statut")
refus("tache-non-verifiee", "verification.md", lambda t: t.replace("- T-7KPC\n", ""),
      "non vérifiée : T-7KPC")
refus("tache-inconnue", "verification.md", lambda t: t + "- T-ZZZZ\n", "inconnue : T-ZZZZ")
# La vérification porte sur un contenu : un fichier retouché depuis n'est pas scellé.
for nom in ("taches.md", "corrige.md"):
    jeu, depot = neuf("retouche-apres-" + nom)
    with (jeu / nom).open("ab") as f:
        f.write(b"\n")
    sortie = lancer("sceller", jeu, depot, attendu=1)
    autre = "corrige.md" if nom == "taches.md" else "taches.md"
    assert f"{nom} modifié depuis la vérification" in sortie and autre not in sortie, sortie
    assert not (depot / "scellement.json").exists()
    refus("sans-empreinte-" + nom, "verification.md",
          lambda t: re.sub(rf"SHA-256 {nom} : .*\n", "", t), f"empreinte de {nom}")
print("attestation : exigée avant scellement, liée au contenu vérifié")

# Chaque défaut de structure est refusé, au contrôle comme au scellement.

def section(texte, t):
    return re.search(rf"^## {t}\n.*?(?=^## |\Z)", texte, re.M | re.S)[0]


def dans(t, avant, apres):
    """Retouche la seule section de la tâche t."""
    def modifier(texte):
        bloc = section(texte, t)
        return texte.replace(bloc, bloc.replace(avant, apres, 1))
    return modifier


def remplacer(avant, apres):
    return lambda texte: texte.replace(avant, apres)


def echanger(a, b):
    def modifier(texte):
        x, y = section(texte, a), section(texte, b)
        return texte.replace(x, "\0").replace(y, x).replace("\0", y)
    return modifier


def grouper(texte):
    """Range les sections par catégorie, dans les deux fichiers."""
    return texte[:texte.index("## ")] + "".join(section(texte, t) for t in GROUPES)


CORRIGE = (fixture / "jeu" / "corrige.md").read_text(encoding="utf-8")
CATEGORIE = {t: re.search(r"Catégorie : (\w+)", section(CORRIGE, t))[1] for t in IDS}
GROUPES = sorted(IDS, key=CATEGORIE.get)
DEF = [t for t in IDS if CATEGORIE[t] == "definition"][0]
INS = [t for t in IDS if CATEGORIE[t] == "insuffisante"][0]
passages = re.search(r"Passages acceptés : (.*)", section(CORRIGE, DEF))[1]
absence = re.search(r"Abstention : (.*)", section(CORRIGE, INS))[1]

CAS = [
    ("onze", "taches.md", lambda x: x.replace(section(x, IDS[3]), ""), "11 tâche(s), 12 attendues"),
    ("onze-corrige", "corrige.md", lambda x: x.replace(section(x, IDS[3]), ""),
     "11 tâche(s), 12 attendues"),
    ("autre-id", "corrige.md", remplacer("## T-7KPC", "## T-ZZZZ"), "identifiants différents"),
    ("ordre", "corrige.md", echanger(IDS[0], IDS[1]), "ordre différent"),
    ("double", "taches.md", remplacer("## T-7KPC", "## " + IDS[0]), "en double : " + IDS[0]),
    ("titre", "taches.md", remplacer("## T-7KPC", "## La gardienne secret"), "titre de section"),
    ("sans-question", "taches.md", dans(DEF, "Question :", "Demande :"), f"{DEF} : champ Question"),
    ("cle-visible", "taches.md", dans(DEF, "Question :", "Catégorie : definition\nQuestion :"),
     f"{DEF} : champ Catégorie interdit"),
    ("champ-double", "corrige.md", dans(DEF, "Abstention :", "Abstention : sans objet\nAbstention :"),
     f"{DEF} : champ Abstention en double"),
    ("categorie", "corrige.md", dans(DEF, ": definition", ": secret"), f"{DEF} : catégorie inconnue"),
    ("repartition", "corrige.md", dans(DEF, ": definition", ": condition"),
     "definition : 2 tâche(s), 3 attendues"),
    ("decidable", "corrige.md", dans(DEF, "Décidable : oui", "Décidable : non"),
     f"{DEF} : Décidable"),
    ("indecidable", "corrige.md", dans(INS, "Décidable : non", "Décidable : oui"),
     f"{INS} : Décidable"),
    ("sans-faits", "corrige.md", dans(DEF, f"- fait inventé secret {DEF}\n", ""),
     f"{DEF} : champ Faits requis"),
    ("sans-erreurs", "corrige.md", dans(DEF, f"- erreur inventée {DEF}\n", ""),
     f"{DEF} : champ Erreurs éliminatoires"),
    ("sans-passage", "corrige.md", dans(DEF, passages, ""), f"{DEF} : champ Passages acceptés"),
    ("passage-inconnu", "corrige.md", dans(DEF, passages, "art_1.par_1, art_99.secret"),
     f"{DEF} : passage accepté n° 2 absent de l'extrait"),
    ("abstention-vide", "corrige.md", dans(INS, absence, "sans objet"), f"{INS} : Abstention"),
    ("abstention-en-trop", "corrige.md", dans(DEF, "sans objet", "la lanterne"), f"{DEF} : Abstention"),
    ("dev-meme-id", "exemples-dev.md", remplacer("T-D1AA", IDS[0]),
     "identifiant d'une des douze tâches : " + IDS[0]),
    ("dev-meme-question", "exemples-dev.md",
     remplacer("quel est l'exemple T-D1AA", "que dit la consigne sur la lampe " + IDS[0]),
     "T-D1AA : question d'une des douze tâches"),
    ("dev-quatre", "exemples-dev.md",
     lambda x: x[:x.index("## T-E5EE")], "4 exemple(s), 5 attendus"),
    ("dev-sans-corrige", "exemples-dev.md",
     lambda x: x[:x.rindex("## T-E5EE")], "T-E5EE : champ Catégorie"),
    ("dev-categorie", "exemples-dev.md", remplacer("Catégorie : definition", "Catégorie : condition"),
     "aucun exemple de catégorie definition"),
]
for nom, fichier, modifier, message in CAS:
    refus(nom, fichier, modifier, message, "controler")
    refus(nom + "-sceller", fichier, modifier, message)
jeu, depot = neuf("groupees")
for nom in ("taches.md", "corrige.md"):
    (jeu / nom).write_text(grouper((jeu / nom).read_text(encoding="utf-8")), encoding="utf-8")
assert "regroupées par catégorie" in lancer("controler", jeu, depot, attendu=1)
jeu, depot = neuf("latin1")
(jeu / "corrige.md").write_bytes("Catégorie".encode("latin-1"))
assert "corrige.md : pas en UTF-8" in lancer("controler", jeu, depot, attendu=1)
for nom in ("taches.md", "corrige.md", "exemples-dev.md"):
    jeu, depot = neuf("sans-" + nom)
    (jeu / nom).unlink()
    assert f"{nom} absent" in lancer("controler", jeu, depot, attendu=1)
# Fins de ligne Windows, BOM et espaces insécables devant les deux-points sont acceptés.
jeu, depot = neuf("windows")
for f in jeu.glob("*.md"):
    f.write_bytes(b"\xef\xbb\xbf" + f.read_bytes().replace(b" : ", b"\xc2\xa0: ").replace(b"\n", b"\r\n"))
fiche = jeu / "verification.md"
texte = fiche.read_bytes()
for nom in ("taches.md", "corrige.md"):
    texte = texte.replace(empreinte(fixture / "jeu" / nom).encode(), empreinte(jeu / nom).encode())
fiche.write_bytes(texte)
lancer("sceller", jeu, depot)
print("structure : chaque défaut refusé sans afficher de contenu")

# Un jeu lisible depuis un dépôt, une base ou un index est refusé par les trois commandes.


def expose(nom, jeu_dans, preparer, message, env=ENV):
    """Scelle un jeu hors de tout, le déplace dans un lieu exposé : tout est refusé."""
    jeu, depot = neuf("lieu-" + nom)
    lancer("sceller", jeu, depot)
    cible = tmp / ("lieu-" + nom) / jeu_dans
    cible.parent.mkdir(parents=True, exist_ok=True)
    preparer(tmp / ("lieu-" + nom))
    shutil.move(jeu, cible)
    for commande in ("controler", "verifier", "sceller"):
        sortie = lancer(commande, cible, depot, attendu=1, env=env)
        assert message in sortie, f"{nom} {commande} : « {message} » attendu\n{sortie}"


def ecrire(chemin, texte=""):
    chemin.parent.mkdir(parents=True, exist_ok=True)
    chemin.write_text(texte, encoding="utf-8")


expose("git", "clone/sous/jeu", lambda b: (b / "clone" / ".git").mkdir(parents=True), "dépôt git")
expose("worktree", "arbre/jeu", lambda b: ecrire(b / "arbre" / ".git", "gitdir: x"), "dépôt git")
for nom, dossier in (("wiki", "wiki"), ("raw", "raw"), ("casse", "Wiki")):
    expose("base-" + nom, f"base/{dossier}/jeu",
           lambda b: ecrire(b / "base" / "kb.env"), f"{dossier.lower()}/ d'une base")

QMD = 'collections:\n  essai:\n    path: {}\n    pattern: "**/*.md"\n'
for nom, ecrit in (("simple", "{}"), ("guillemets", '"{}"'), ("replie", ">-\n      {}"),
                    ("commentaire", "{} # notes"), ("guillemets-commentaire", '"{}" # notes'),
                    ("apostrophes", "'{}'  # l'index")):
    conf = tmp / ("conf-" + nom)
    ecrire(conf / "index.yml", QMD.format(ecrit.format(tmp / ("lieu-qmd-" + nom) / "col")))
    expose("qmd-" + nom, "col/jeu", lambda b: None, "collection qmd",
           env={**ENV, "QMD_CONFIG_DIR": str(conf)})
# Un index nommé, sous XDG_CONFIG_HOME, et une collection contenue dans le dossier du jeu.
ecrire(tmp / "xdg/qmd/autre.yml", QMD.format(tmp / "lieu-qmd-dedans/x/jeu/sous"))
sans = {k: v for k, v in ENV.items() if k != "QMD_CONFIG_DIR"}
expose("qmd-dedans", "x/jeu", lambda b: None, "collection qmd",
       env={**sans, "XDG_CONFIG_HOME": str(tmp / "xdg")})
# Un index local à un projet, aux chemins relatifs.
expose("qmd-local", "projet/docs/jeu",
       lambda b: ecrire(b / "projet/.qmd/index.yml", QMD.format("docs")), "collection qmd")
ecrire(tmp / "conf-illisible/index.yml", QMD.format(""))
jeu, depot = neuf("conf-illisible-jeu")
assert "configuration qmd" in lancer("controler", jeu, depot, attendu=1,
                                     env={**ENV, "QMD_CONFIG_DIR": str(tmp / "conf-illisible")})

# Ni un lien vers le dossier, ni un fichier du jeu qui pointe ailleurs ne contournent le refus.
jeu, depot = neuf("lien")
(tmp / "lien/clone/.git").mkdir(parents=True)
shutil.move(jeu / "corrige.md", tmp / "lien/clone/corrige.md")
(jeu / "corrige.md").symlink_to(tmp / "lien/clone/corrige.md")
assert "dépôt git" in lancer("controler", jeu, depot, attendu=1)
(tmp / "lien/raccourci").symlink_to(tmp / "lien/clone")
assert "dépôt git" in lancer("controler", tmp / "lien/raccourci", depot, attendu=1)
print("emplacement : dépôt, base et index refusés")
PY
