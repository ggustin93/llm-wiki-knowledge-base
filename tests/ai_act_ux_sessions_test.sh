#!/usr/bin/env bash
# Sessions fictives du lecteur. SANS_HTTP=1 omet seulement les essais sur port local.
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -d docs/ai-act-ux/lecteur ]]; then
  echo "ignoré : lecteur AI Act absent (docs/ai-act-ux/lecteur)"
  exit 0
fi
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ai-act-ux-sessions.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
export PATH="$tmp:$PATH" HOME="$tmp" JOURNAL="$tmp/appels"
cat >"$tmp/qmd" <<'PY'
#!/usr/bin/env python3
import os, sys, json
with open(os.environ["JOURNAL"], "a") as f:
    print(json.dumps(sys.argv[1:]), file=f)
if sys.argv[1] == "query":
    print('[{"file":"qmd://ai-act/art_6.par_3.md"}]')
PY
chmod +x "$tmp/qmd"

python3 -I - "$tmp" <<'PY'
import http.client
import io
import json
import os
import re
import stat
import subprocess
import sys
from functools import partial
from pathlib import Path
from types import SimpleNamespace
from urllib.parse import urlencode

sys.path.insert(0, str(Path("docs/ai-act-ux/lecteur").resolve()))
import serve
import sessions

tmp = Path(sys.argv[1]).resolve()
lecteur = Path(serve.__file__).parent

(tmp / "python3").symlink_to(sys.executable)
os.environ["PATH"] = str(tmp)  # Aucun repli sur le vrai qmd, même si la doublure est inexécutable.
extrait = serve.Extrait(serve.EXTRAIT)
index = tmp / "index"
index.mkdir()
recherche = serve.Recherche(index, extrait)
rendu = partial(serve.Rendu, extrait)
fichier = tmp / "exemples.md"
fichier.write_text("""## T-FAKE
Scénario : A fictitious <case>. Find the third paragraph of Article 6.
Question : Which
  passage?
## T-DEMO
Scénario : Another case.
Question : Enough evidence?
""", encoding="utf-8")
maintenant = 100
dossier = tmp / "traces"


def ouvrir(ids=("T-FAKE",), lieu=dossier, pages=rendu):
    return sessions.Session(lieu, sessions.taches(fichier, ids), 60, pages, recherche, lambda: maintenant)


def jeton(page):
    return re.search('name="jeton" value="([^"]+)"', page)[1]


def trace(lieu=dossier):
    chemin, = lieu.glob("session-*.json")
    return json.loads(chemin.read_text(encoding="utf-8"))


s = ouvrir()
avant = s.page("/")
assert "Start" in avant and "Which" not in avant
debut = dict(jeton=jeton(avant), action="debut")
maintenant = 120
code, adresse = s.agir(debut)
page = s.page(adresse)
assert code == 303 and "&lt;case&gt;" in page and "Which passage?" in page
maintenant = 126
assert s.page("/") == page
s.agir(debut)
remise = dict(jeton=jeton(page), action="remise", confiance="haute", conclusion="Article 6(3).",
              references="Article 6(3)\nart_6.par_3")
maintenant = 133.5
assert s.agir(remise)[0] == 303
maintenant = 190
s.agir(dict(remise, conclusion="Changed"))
obs, = trace()["observations"]
assert (obs["tache"], obs["issue"], obs["duree_s"], obs["confiance"]) == ("T-FAKE", "remise", 13.5, "haute")
assert obs["references"] == ["art_6.par_3"] and obs["conclusion"] == "Article 6(3)."
print("remise, chronométrage, rechargement et double envoi conformes")

def commencer(s):
    code, adresse = s.agir(dict(jeton=jeton(s.page("/")), action="debut"))
    assert code == 303
    return s.page(adresse)


lieu = tmp / "suite"
suite = ouvrir(("T-FAKE", "T-DEMO"), lieu)
j = jeton(commencer(suite))
maintenant += 1
for erreur in (dict(references="Article 6"), dict(references="/roles/page"), dict(confiance=""),
               dict(conclusion="http://127.0.0.1:8789/art_6?q=secret"), dict(conclusion="See (/roles/demo).")):
    assert suite.agir(dict(remise, jeton=j, **erreur))[0] == 400
maintenant += 2
assert suite.agir(dict(jeton=j, action="abstention", confiance="basse", conclusion="Missing facts."))[0] == 303
maintenant += 34
j2 = jeton(commencer(suite))
suite.agir(dict(remise, jeton=j))
maintenant += 5
suite.agir(dict(jeton=j2, action="abandon"))
a, b = trace(lieu)["observations"]
assert (a["issue"], a["confiance"], a["references"], a["duree_s"]) == ("abstention", "basse", [], 3)
assert (b["issue"], b["confiance"], b["duree_s"]) == ("abandon", None, 5)
for cas in ("absent", "tard", "arret"):
    lieu = tmp / cas
    essai = ouvrir(lieu=lieu)
    j = jeton(commencer(essai))
    maintenant += 62 if cas != "arret" else 4
    if cas == "absent":
        essai.expirer()
    if cas == "tard":
        essai.agir(dict(remise, jeton=j))
    if cas == "arret":
        essai.fermer()
    obs, = trace(lieu)["observations"]
    assert obs["conclusion"] is None and obs["references"] == []
    assert (obs["issue"], obs["duree_s"]) == (("abandon", 4) if cas == "arret" else ("depassement", 60))
print("abstention, abandon, arrêt et échéance sans retour conformes")


def commande(action, lieu):
    return subprocess.run([sys.executable, "-I", lecteur / "sessions.py", action, lieu],
                          capture_output=True, text=True)


assert stat.S_IMODE(dossier.stat().st_mode) == 0o700
f, = dossier.iterdir()
assert stat.S_IMODE(f.stat().st_mode) == 0o600
assert re.fullmatch(r"session-[0-9a-f]{32}\.json", f.name)
assert trace()["session"] != trace(tmp / "suite")["session"]
depot = tmp / "depot"
depot.mkdir()
(depot / ".git").touch()
(tmp / "alias").symlink_to(depot)
large = tmp / "large"
large.mkdir()
large.chmod(0o755)
for interdit in (depot / "essai", tmp / "alias" / "essai", large):
    try:
        ouvrir(lieu=interdit)
        raise AssertionError("emplacement accepté")
    except ValueError:
        pass
assert not (depot / "essai").exists()
assert commande("effacer", dossier).returncode == 0
assert not f.exists()
# Un export isolé et un temporaire interrompu doivent disparaître, même sans trace.
reste = tmp / "reste"
reste.mkdir(mode=0o700)
# Interrompre la première écriture juste avant le renommage, sans exécuter le nettoyage.
arret = subprocess.run([sys.executable, "-I", "-c", """
import os, sys
from pathlib import Path
sys.path.insert(0, sys.argv[1])
import sessions

def interrompre(evenement, arguments):
    if evenement == "os.rename":
        os._exit(17)

sys.addaudithook(interrompre)
sessions.ecrire(Path(sys.argv[2]) / "notation.json", ["Private answer"])
""", lecteur, reste])
assert arret.returncode == 17
temporaire, = reste.iterdir()
assert "Private answer" in temporaire.read_text()
for nom in ("notation.json", "tmpancien", "autre.json"):
    (reste / nom).touch(mode=0o600)
resultat = commande("effacer", reste)
assert sorted(f.name for f in reste.iterdir()) == ["autre.json", "tmpancien"]
assert resultat.returncode != 0 and "2 fichier(s) non reconnu(s)" in resultat.stderr
assert "0 trace(s), 1 export(s), 1 temporaire(s)" in resultat.stdout
assert commande("effacer", large).returncode != 0
# Une trace n'est jamais lue à travers un lien, même dans un dossier privé.
piege = tmp / "piege"
piege.mkdir(mode=0o700)
(piege / f.name).symlink_to(fichier)
assert commande("exporter", piege).returncode != 0 and not (piege / "notation.json").exists()
assert commande("effacer", piege).returncode != 0 and fichier.exists()
print("identifiants, droits, refus sous Git et effacement conformes")

def poster(s, page, **champs):
    code, adresse = s.agir(dict(jeton=jeton(page), **champs))
    assert code == 303, (code, adresse)
    return s.page(adresse.split("#")[0])


lieu = tmp / "comptes"
s = ouvrir(("T-FAKE", "T-DEMO"), lieu)
p = commencer(s)
assert 'role="search"' in p and 'id="navigation" method="post"' in p
q = poster(s, p, q="secret fictif")
assert "Article 6(3)" in q and poster(s, p, q="secret fictif") == q
q = poster(s, q, q="secret fictif")
q = poster(s, q, q=" !? ")
q = poster(s, q, q="another")
poster(s, q, action="abandon")
poster(s, poster(s, commencer(s), q="another"), action="abandon")
donnees = trace(lieu)
assert donnees["parcours"] == "A" and "secret fictif" not in json.dumps(donnees)
assert donnees["preparation"]["appels_qmd"] == 2 and donnees["mise_a_jour"] is None
a, b = [o["consultation"] for o in donnees["observations"]]
assert (a["recherches"], a["reformulations"], a["encodages"], a["appels_generation"]) == (4, 2, 2, 0), a
assert a["jetons"] is None and b["encodages"] == 0 and b["recherches"] == 1
autre = ouvrir(lieu=tmp / "autre")
poster(autre, poster(autre, commencer(autre), q="another"), action="abandon")
appels = [json.loads(ligne) for ligne in (tmp / "appels").read_text().splitlines()]
assert [a[0] for a in appels] == ["collection", "embed", "query", "query", "query"], appels
assert all("--no-rerank" in a and a[1].startswith("lex: ") and "\nvec: " in a[1] for a in appels[2:])
assert a["appels_qmd"] == a["appels_modeles"] == 2 and b["appels_qmd"] == b["appels_modeles"] == 0
assert donnees["preparation"]["duree_s"] >= 0
lieu = tmp / "sans-qmd"
s = ouvrir(lieu=lieu)
(tmp / "qmd").chmod(0o600)
try:
    erreur = poster(s, commencer(s), q="unavailable")
    assert "Search unavailable" in erreur
    poster(s, erreur, action="abandon")
    compte = trace(lieu)["observations"][0]["consultation"]
    assert compte["encodages"] == 0 and compte["erreurs_qmd"] == 1
finally:
    (tmp / "qmd").chmod(0o700)
print("recherches, reformulations, cache par session et appels de qmd conformes")

base = tmp / "base"
roles = base / "wiki/roles"
roles.mkdir(parents=True)
(roles / "demo.md").write_text("# Example\n\n[[raw/md/article-6#art_6.par_2|Read again]]", encoding="utf-8")
avec = partial(serve.RenduB, serve.Wiki(base, extrait), extrait)


def bouton(page, texte):
    return re.search(r'name="ouvrir" value="(\d+)"[^>]*>' + re.escape(texte) + '</button>', page)[1]


for parcours, pages in (("A", rendu), ("B", avec)):
    lieu = tmp / parcours
    s = ouvrir(lieu=lieu, pages=pages)
    resultats = poster(s, commencer(s), q="hidden query")
    assert ('Syntheses' in resultats) == (parcours == "B")
    cible = bouton(resultats, "Article 6(3)")
    passage = poster(s, resultats, ouvrir=cible)
    assert 'id="art_6.par_3"' in passage and poster(s, resultats, ouvrir=cible) == passage
    assert "hidden query" not in passage
    if parcours == "B":
        wiki = poster(s, passage, ouvrir=bouton(passage, "Example"))
        passage = poster(s, wiki, ouvrir=bouton(wiki, "Read again"))
        assert "art_6.par_2" in passage
    else:
        assert not re.search(r"synthes[ie]s|/roles|/topics", passage, re.I)
    assert poster(s, passage, ouvrir=bouton(passage, "Back to results")) == resultats
    poster(s, passage, action="abandon")
    obs, = trace(lieu)["observations"]
    c = obs["consultation"]
    assert c["recherches"] == c["encodages"] == 1
    assert (c["passages"], c["retours_sources"]) == ((1, 0) if parcours == "A" else (2, 1))
lieu = tmp / "sommaire"
s = ouvrir(lieu=lieu)
p = commencer(s)
entree = re.search(r'name="ouvrir" value="(\d+)"[^>]*>3\. ', p)[1]
p = poster(s, p, ouvrir=entree)
poster(s, p, action="abandon")
compte = trace(lieu)["observations"][0]["consultation"]
assert compte["passages"] == 1 and compte["retours_sources"] == 0
print("A et B, passages, retour à la source puis aux résultats conformes")

lieu = tmp / "aveugle"
for pages, issue in ((rendu, "remise"), (avec, "abstention")):
    s = ouvrir(lieu=lieu, pages=pages)
    j = jeton(commencer(s))
    maintenant += 12
    s.agir(dict(remise, jeton=j, action=issue, conclusion=issue+" fictive"))
s = ouvrir(lieu=lieu)
poster(s, commencer(s), action="abandon")
# Refuser la publication de la seconde sortie au niveau du système de fichiers.
avant = set(lieu.iterdir())
panne = subprocess.run([sys.executable, "-I", "-c", """
import runpy, sys
from pathlib import Path
sys.argv.pop(0)
sys.path.insert(0, str(Path(sys.argv[0]).parent))

def interrompre(evenement, arguments):
    if evenement == "os.rename" and Path(arguments[1]).name == "notation.json":
        raise OSError("panne simulée")

sys.addaudithook(interrompre)
runpy.run_path(sys.argv[0], run_name="__main__")
""", lecteur / "sessions.py", "exporter", lieu], capture_output=True, text=True)
assert panne.returncode != 0 and "panne simulée" in panne.stderr, panne.stderr
assert set(lieu.iterdir()) == avant, set(lieu.iterdir()) - avant
resultat = commande("exporter", lieu)
assert resultat.returncode == 0, resultat.stderr
notation, table = lieu / "notation.json", lieu / "correspondance.json"
for f in (notation, table):
    assert stat.S_IMODE(f.stat().st_mode) == 0o600
reponses = json.loads(notation.read_text())
cles = json.loads(table.read_text())
assert len(reponses) == len(cles) == 2
assert {c["parcours"] for c in cles} == {"A", "B"}
for n, (r, cle) in enumerate(zip(reponses, cles), 1):
    assert cle["ligne"] == n
    original = json.loads((lieu / ("session-" + cle["session"] + ".json")).read_text())
    obs, = original["observations"]
    assert r == dict(tache="T-FAKE", conclusion=obs["conclusion"], references=["art_6.par_3"])
assert commande("exporter", lieu).returncode != 0
try:
    ouvrir(lieu=lieu)
    raise AssertionError("session ajoutée après export")
except ValueError:
    pass
resultat = commande("effacer", lieu)
assert resultat.returncode == 0 and not list(lieu.iterdir())
assert "3 trace(s), 2 export(s), 0 temporaire(s)" in resultat.stdout
print("export aveugle, correspondance séparée et suppression conformes")


class Flux:
    """Transport en mémoire pour le même gestionnaire HTTP, sans ouvrir de port."""
    def __init__(self, requete):
        self.entree = io.BytesIO(requete)
        self.sortie = io.BytesIO()

    def settimeout(self, delai):
        pass

    def sendall(self, message):
        self.sortie.write(message)

    def makefile(self, mode, *args):
        return self.entree


def client_http(hote, envoyer):
    def demander(chemin="/", donnees=None, statut=200, **entetes):
        corps = urlencode(donnees) if donnees is not None else ""
        champs = {"Host": hote, "Origin": "http://" + hote, "Content-Type": "application/x-www-form-urlencoded",
                  "Content-Length": str(len(corps)), **entetes}
        r = envoyer("POST" if donnees is not None else "GET", chemin, corps, champs)
        texte = r.read().decode()
        assert r.status == statut, (r.status, statut, texte[:120])
        assert r.getheader("Content-Security-Policy") == serve.CSP
        assert r.getheader("Cache-Control") == "no-store"
        if statut == 303:
            adresse = r.getheader("Location").split("#")[0]
            assert re.fullmatch(r"/(?:v/[0-9a-f]+)?", adresse)
            page = demander(adresse)
            assert page == demander(adresse)
            return page
        return texte

    return demander


def essai_http(hote, envoyer, lieu, parcours):
    demander = client_http(hote, envoyer)
    j = jeton(demander())
    assert "/art_6" not in demander()
    assert "Task" in demander() and not list(lieu.glob("*.json"))
    debut = dict(action="debut", jeton=j)
    demander(Host="example.invalid", statut=403)
    demander(donnees=debut, Host="example.invalid", statut=403)
    demander(donnees=debut, Origin="https://example.invalid", statut=403)
    demander(donnees=debut, Origin="null", statut=403, **{"Sec-Fetch-Site":"cross-site"})
    demander(donnees={"action":"debut"}, statut=403)
    assert "Which passage?" not in demander()
    p = demander(donnees=debut, statut=303, Origin="null", **{"Sec-Fetch-Site":"same-origin"})
    assert p == demander() == demander(donnees=debut, statut=303)
    assert "Which passage?" in p and "script>" not in p
    assert ("Syntheses" in p) == (parcours == "B")
    style = demander("/session.css")
    assert "button" in style and "synthes" not in style.lower()
    demander("/?q=hidden", statut=404)
    if parcours == "A":
        demander("/syntheses.css", statut=404)
    brouillon = dict(conclusion="Check <this> & that", references="Article 6(3)\nArticle 6(2)", confiance="moyenne")

    def naviguer(page, **action):
        destination = demander(donnees=dict(jeton=jeton(page), **brouillon, **action), statut=303)
        assert ">\nCheck &lt;this&gt; &amp; that</textarea>" in destination
        assert ">\nArticle 6(3)\nArticle 6(2)</textarea>" in destination
        assert '<option value="moyenne" selected>' in destination
        assert not list(lieu.iterdir())
        return destination

    q = naviguer(p, action="chercher", q="hidden required")
    assert 'value="hidden required"' in q
    for page in (p, q):
        # Entrée active le premier bouton du formulaire dans l'ordre du document.
        assert page.count("<form ") == 1
        premier = re.search(r"<button\b[^>]*>.*?</button>", page)[0]
        assert 'name="action" value="chercher"' in premier and ">Search</button>" in premier
        assert "formnovalidate" in premier
        formulaire = page.split("<form ", 1)[1].split("</form>", 1)[0]
        for nom in ("q", "conclusion", "references", "confiance"):
            assert f'name="{nom}"' in formulaire
    cible = bouton(q, "Article 6(3)")
    assert re.search(fr'<button [^>]*form="navigation"[^>]*name="ouvrir" value="{cible}"[^>]*formnovalidate', q)
    a = naviguer(q, ouvrir=cible, q="hidden required")
    assert "art_6.par_3" in a
    if parcours == "B":
        wiki = naviguer(a, ouvrir=bouton(a, "Example"))
        a = naviguer(wiki, ouvrir=bouton(wiki, "Read again"))
    retour = naviguer(a, ouvrir=bouton(a, "Back to results"))
    assert jeton(retour) == jeton(q)
    assert naviguer(retour, ouvrir=cible, q="hidden required") == naviguer(q, ouvrir=cible, q="hidden required")
    assert "Check &lt;this&gt;" in demander()
    refus = demander(donnees=dict(jeton=jeton(retour), action="chercher", q="", **brouillon), statut=400)
    assert 'href="#q"' in refus and "Check &lt;this&gt;" in refus
    # Le navigateur retire le premier saut de ligne juste après la balise textarea.
    retour = demander(donnees=dict(brouillon, jeton=jeton(retour), action="chercher", q="hidden required",
                                   conclusion="\r\nNew draft"), statut=303)
    assert ">\n\r\nNew draft</textarea>" in retour
    fin = dict(remise, jeton=jeton(retour), q="hidden required")
    refus = demander(donnees=dict(fin, conclusion="A < B & C", references="Article 6(3)\n<invalid>"), statut=400)
    assert '<link rel="stylesheet" href="/session.css">' in refus and "Which passage?" in refus
    assert 'href="#references"' in refus and 'id="references"' in refus
    assert "Unknown passage: &lt;invalid&gt;" in refus and "timer is still running" in refus
    assert ">\nA &lt; B &amp; C</textarea>" in refus and ">\nArticle 6(3)\n&lt;invalid&gt;</textarea>" in refus
    assert '<option value="haute" selected>' in refus and "<invalid>" not in refus
    for champ, valeur, message in (("conclusion", "", "Enter a conclusion"),
                                   ("conclusion", "See /roles/demo", "Remove links"),
                                   ("references", "", "Enter at least one passage"),
                                   ("confiance", "", "Choose your confidence")):
        refus = demander(donnees=dict(fin, **{champ: valeur}), statut=400)
        assert f'href="#{champ}"' in refus and message in refus and jeton(refus) == jeton(retour)
    assert not list(lieu.iterdir())
    fin["jeton"] = jeton(refus)
    assert "Session complete" in demander(donnees=fin, statut=303)
    demander(donnees=fin, statut=409)
    obs, = trace(lieu)["observations"]
    assert obs["consultation"]["passages"] == (2 if parcours == "B" else 1)
    assert obs["consultation"]["recherches"] == 2 and obs["issue"] == "remise"
    assert "Check <this>" not in json.dumps(obs)


for parcours, pages in (("A", rendu), ("B", avec)):
    lieu = tmp / ("memoire" + parcours)
    serveur = SimpleNamespace(hote="127.0.0.1:8789", session=ouvrir(lieu=lieu, pages=pages), rendu=pages)

    def envoyer(methode, chemin, corps, entetes):
        lignes = [f"{methode} {chemin} HTTP/1.0", *(f"{k}: {v}" for k, v in entetes.items()), "", corps]
        flux = Flux("\r\n".join(lignes).encode())
        serve.RequeteSession(flux, ("127.0.0.1", 1), serveur)
        r = http.client.HTTPResponse(Flux(flux.sortie.getvalue()))
        r.begin()
        return r

    essai_http(serveur.hote, envoyer, lieu, parcours)
for issue in ("abandon", "depassement", "sans-retour"):
    lieu = tmp / issue
    serveur.session = ouvrir(("T-FAKE", "T-DEMO"), lieu, avec)

    demander = client_http(serveur.hote, envoyer)

    def requete(**champs):
        return demander(donnees=champs, statut=303) if champs else demander()

    requete(action="debut", jeton=jeton(requete()))
    brouillon = dict(jeton=jeton(requete()), conclusion="Private draft", references="Article 6(2)", confiance="basse")
    requete(action="chercher", q="draft", **brouillon)
    assert "Private draft" in requete() and not list(lieu.iterdir())
    if issue == "abandon":
        requete(action="abandon", q="draft", **brouillon)
    else:
        maintenant += 60
        if issue == "sans-retour":
            serve.Serveur.service_actions(serveur)
            serve.Serveur.service_actions(serveur)
        assert "Time is up" in requete()
    obs, = trace(lieu)["observations"]
    assert obs["issue"] == ("abandon" if issue == "abandon" else "depassement")
    assert obs["conclusion"] is None and not obs["references"] and obs["confiance"] is None
    requete(action="debut", jeton=jeton(requete()))
    suite = requete()
    assert "Enough evidence?" in suite and "Private draft" not in suite and " selected" not in suite
print("gestionnaire HTTP en mémoire, Host, origine, jeton et CSP conformes")

if os.getenv("SANS_HTTP") == "1":
    print("ignoré : serveur HTTP sur port local")
    sys.exit()

for parcours in ("A", "B"):
    lieu = tmp / ("http" + parcours)
    args = [sys.executable, "-I", lecteur / "serve.py", "--port", "0", "--session", lieu,
            "--taches", fichier, "--ids", "T-FAKE", "--delai", "60"]
    if parcours == "B":
        args += ["--base", base]
    with subprocess.Popen(args, stdout=subprocess.PIPE, text=True) as processus:
        try:
            hote = next(ligne.split("http://")[1].split()[0] for ligne in processus.stdout if "http://" in ligne)

            def envoyer(methode, chemin, corps, entetes):
                c = http.client.HTTPConnection(hote, timeout=10)
                c.request(methode, chemin, corps, entetes)
                r = c.getresponse()
                c.close()
                return r

            essai_http(hote, envoyer, lieu, parcours)
        finally:
            processus.terminate()
print("sessions A et B sur port local conformes")
PY
