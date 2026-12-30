"""Lecteur du pilote AI Act : lire et chercher l'extrait figé (parcours A), avec --base les synthèses d'une
base en plus (parcours B). Python 3.9+."""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from collections import Counter
from functools import partial
from html import escape
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Lock
from urllib.parse import parse_qs, quote, unquote, urlencode, urlsplit

sys.path += [str(Path(__file__).resolve().parent), str(Path(__file__).resolve().parents[1])]  # absents avec python3 -I
from extraire import ORDINAUX
from sessions import Session, taches, prive
from references import dispositions
from syntheses import LIMITES, Wiki

ICI = Path(__file__).resolve().parent
EXTRAIT = ICI.parent / "extrait.json"
MOIS = ("January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
        "November", "December")
# Version consolidée d'un règlement : 02024R1689-20260727.
CELEX = re.compile(r"0(\d{4})R0*(\d+)-(\d{4})(\d{2})(\d{2})")
# Un identifiant devient un nom de fichier de l'index et une ancre de la page.
IDENT = re.compile(r"(?:art_\d+|anx_[IVXL]+)(?:\.(?:par|al|pt)_[0-9a-z]+)*")
NOMBRE = 10
RANGS = {str(n) for n in range(1, NOMBRE + 1)}
REQUETE_MAX = 240
CSP = ("default-src 'none'; style-src 'self'; img-src data:; form-action 'self'; "
       "frame-ancestors 'none'; base-uri 'none'")
AVIS = """<aside id="avis" tabindex="-1" aria-label="Version and limits">
<p><strong>Consolidated version of {version}</strong> of Regulation (EU) {acte}, CELEX {celex},
<a href="{url}">on EUR-Lex</a>. Text collected on {date}.</p>
<p>The extract contains {perimetre}. <strong>Absence from the extract says nothing
about the rest of the law.</strong> It does not say when obligations start to apply. Consolidated text, for
documentation only: only the text published in the Official Journal is authentic.{modifications}</p>
</aside>"""
ORIGINE = """<p id="origine"><strong>Written by a language model. No human has reviewed this page.</strong>
The legal text prevails: open the passages cited.</p>"""
# Une recherche vectorielle rend toujours des voisins, même pour « apple pie recipe » (voir README.md).
PROCHES = "The search always returns the nearest passages, even when none of them answers the question."


def enumerer(elements):
    """« 3, 6 and 16 »."""
    return " and ".join(filter(None, [", ".join(elements[:-1]), elements[-1]]))


def en_toutes_lettres(annee, mois, jour):
    """« 1 February 2033 »."""
    return f"{int(jour)} {MOIS[int(mois) - 1]} {annee}"


def hors_extrait(texte):
    return f'<span class="hors">{escape(texte)} (outside the extract)</span>'


class Extrait:
    """Les passages figés, leur unité et leur désignation. Les textes ne sont jamais retouchés."""

    def __init__(self, chemin):
        donnees = json.loads(chemin.read_text(encoding="utf-8"))
        self.source = donnees["source"]
        celex = CELEX.fullmatch(self.source["celex"])
        if not celex:
            raise ValueError(f"CELEX {self.source['celex']} : version consolidée d'un règlement attendue")
        annee, numero, *date = celex.groups()
        self.acte = f"{annee}/{numero}"
        self.version = en_toutes_lettres(*date)
        for ident in (i["id"] for u in donnees["unites"] for i in (u, *u["passages"])):
            if not IDENT.fullmatch(str(ident)):
                raise ValueError(f"identifiant hors norme : {ident!r}")
        self.unites = {u["id"]: u for u in donnees["unites"]}
        self.passages, self.unite_de, self.libelles, self.niveaux = {}, {}, {}, {}
        for unite in donnees["unites"]:
            self.unite_de[unite["id"]] = unite["id"]
            self.libelles[unite["id"]] = unite["numero"]
            self.niveaux[unite["id"]] = -1
            for p in unite["passages"]:
                self.passages[p["id"]] = p
                self.unite_de[p["id"]] = unite["id"]
                self.libelles[p["id"]] = self.libelles[p["parent"]] + self.nom(p)
                self.niveaux[p["id"]] = self.niveaux[p["parent"]] + 1

    @staticmethod
    def nom(passage):
        """Ce que le passage ajoute à la désignation de son parent : « (1a) », « , point (a) », « , second subparagraph »."""
        if passage["type"] == "alinéa":
            rang = int(passage["id"].rsplit("_", 1)[1])
            return ", " + (ORDINAUX[rang - 1] if rang <= len(ORDINAUX) else f"{rang}th") + " subparagraph"
        numero = passage["numero"].rstrip(".")
        if passage["type"] == "paragraphe":
            return f"({numero})"
        if re.search(r"\.pt_[^.]+$", passage["parent"]):
            return numero  # « point 5(b) »
        return ", point\u00a0" + numero

    def perimetre(self):
        """« Articles 3 and 6 and Annex III », d'après les numéros des unités."""
        numeros = {}
        for unite in self.unites.values():
            nature, numero = unite["numero"].split(maxsplit=1)
            numeros.setdefault(nature.capitalize(), []).append(numero)
        pluriels = {"Article": "Articles", "Annex": "Annexes"}
        return enumerer([f"{pluriels[nature] if len(n) > 1 else nature} {enumerer(n)}" for nature, n in numeros.items()])

    def modifications(self):
        """La phrase de la notice sur les marques présentes dans l'extrait, vide s'il n'y en a pas."""
        marques = sorted({"▼" + p["modification"] for p in self.passages.values() if "modification" in p})
        if not marques:
            return ""
        return f" {enumerer(marques)} {'marks' if len(marques) == 1 else 'mark'} an amended passage, as on EUR-Lex."


class Recherche:
    """Recherche hybride de qmd dans un index jetable qui ne contient que les passages."""

    def __init__(self, base, extrait):
        debut = time.monotonic()
        self.base = base
        self.env = {k: v for k, v in os.environ.items() if not k.startswith("QMD_")}
        self.env.update(QMD_CONFIG_DIR=str(base / "config"), INDEX_PATH=str(base / "ai-act.sqlite"))
        self.verrou = Lock()
        self.reinitialiser()
        dossier = base / "passages"
        dossier.mkdir()
        for ident, p in extrait.passages.items():
            (dossier / (ident + ".md")).write_text(p["texte"] + "\n", encoding="utf-8")
        self.qmd("collection", "add", str(dossier), "--name", "ai-act")
        self.qmd("embed", timeout=900)
        self.preparation = {"appels_qmd": self.appels_qmd, "duree_s": time.monotonic() - debut,
                            "appels_generation": 0, "appels_modeles": None, "encodages": None, "jetons": None}

    def reinitialiser(self):
        with self.verrou:
            self.deja = {}
            self.appels_qmd = 0

    def qmd(self, *args, timeout=60):
        try:
            sortie = subprocess.run(["qmd", *args], env=self.env, cwd=self.base, timeout=timeout,
                                    check=True, capture_output=True, encoding="utf-8")
        except subprocess.SubprocessError:
            self.appels_qmd += 1  # Échec ou délai dépassé après lancement. Un échec au lancement est un OSError.
            raise
        self.appels_qmd += 1
        return sortie.stdout

    def chercher(self, requete):
        """Les identifiants des passages, du premier au dernier. Aucune réponse n'est générée."""
        mots = " ".join(re.findall(r"[^\W_]+", requete))
        if not mots:
            return []
        with self.verrou:
            if requete not in self.deja:
                # Les lignes lex: et vec: sont écrites ici : qmd n'appelle ni expansion ni reclassement.
                # Il refuse une ligne vec: où un mot commence par un tiret, qu'il lit comme une exclusion.
                texte = re.sub(r"(?<!\S)-+", "", " ".join(requete.replace('"', " ").split()))
                sortie = self.qmd("query", "lex: " + mots + "\nvec: " + texte,
                                  "--no-rerank", "-c", "ai-act", "-n", str(NOMBRE), "--json")
                self.deja[requete] = [r["file"].rsplit("/", 1)[1][:-len(".md")] for r in json.loads(sortie)]
            return self.deja[requete]


class Rendu:
    """Les pages d'une requête HTTP. La recherche en cours et le rang ouvert suivent dans les liens."""

    styles = ("style.css",)
    entete = ""  # ce que le parcours B ajoute à l'en-tête

    def __init__(self, extrait, requete="", rang=None):
        self.extrait, self.requete, self.rang = extrait, requete, rang
        self.avis = AVIS.format(version=extrait.version, acte=extrait.acte, perimetre=escape(extrait.perimetre()),
                                modifications=escape(extrait.modifications()),
                                celex=escape(extrait.source["celex"]), url=escape(extrait.source["url"]),
                                date=en_toutes_lettres(*extrait.source["date_collecte"].split("-")))

    def lien(self, ident, rang=None):
        """L'adresse stable d'une unité ou d'un passage : /art_6#art_6.par_3, recherche en cours comprise."""
        return self.adresse(self.extrait.unite_de[ident], ident, rang or self.rang)

    def adresse(self, chemin, ancre, rang):
        adresse = "/" + chemin
        if self.requete:
            adresse += "?" + urlencode({"q": self.requete, "r": rang} if rang else {"q": self.requete})
        return escape(adresse + "#" + ancre)

    def retour(self, texte="Back to results"):
        """Le lien vers le résultat ouvert, vers la liste après un passage par la table, ou vers le champ."""
        if not self.requete:
            return '<a href="/#q">Search</a> '
        ancre = f"r{self.rang}" if self.rang else "resultats"
        adresse = escape("/?" + urlencode({"q": self.requete}) + "#" + ancre)
        return f'<a class="retour" href="{adresse}">{texte}</a> '

    def page(self, titre, contenu, courante=None):
        styles = "\n".join(f'<link rel="stylesheet" href="/{s}">' for s in self.styles)
        return f"""<!doctype html>
<html lang="en-GB">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{escape(titre)} · AI Act extract</title>
<link rel="icon" href="data:,">
{styles}
</head>
<body>
<header><a class="marque" href="/">AI Act<span>, extract</span></a> {self.retour("Results") if courante else ''}<a href="#sommaire">Table of contents</a>{self.entete}</header>
<div class="colonnes">
<main>
{self.avis}
{contenu}
</main>
{self.sommaire(courante)}
</div>
</body>
</html>
"""

    def sommaire(self, courante):
        blocs = []
        for u in self.extrait.unites.values():
            entrees = "\n".join(
                f'<li><a href="{self.lien(p["id"])}">{escape(self.debut(p))}</a></li>'
                for p in u["passages"] if p["parent"] == u["id"])
            blocs.append(f"""<li><a href="{self.lien(u['id'])}">{escape(u['numero'])}: {escape(u['titre'])}</a>
<details{' open' if u['id'] == courante else ''}><summary>Passages<span class="cache"> of {escape(u['numero'])}</span></summary>
<ul>
{entrees}
</ul></details></li>""")
        return ('<nav id="sommaire" tabindex="-1" aria-labelledby="titre-sommaire">\n'
                '<h2 id="titre-sommaire">Table of contents</h2>\n<ul>\n' + "\n".join(blocs) + "\n</ul></nav>")

    @staticmethod
    def debut(passage):
        texte = passage["texte"]
        if len(texte) > 60:
            texte = texte[:60].rsplit(" ", 1)[0] + "…"
        return (passage.get("numero", "") + " " + texte).strip()

    def formulaire(self):
        return f"""<h1>Search the extract</h1>
<form role="search" action="/#resultats">
<label for="q">Question, term or provision</label>
<input id="q" name="q" type="search" value="{escape(self.requete)}" maxlength="{REQUETE_MAX}" required autocomplete="off">
<button>Search</button>
</form>
"""

    def accueil(self):
        return self.page("Search", self.formulaire())

    def message(self, titre, texte):
        return self.page(titre, self.formulaire()
                         + f'<h2 id="resultats" tabindex="-1">{escape(titre)}</h2>\n{self.acces()}<p>{escape(texte)}</p>')

    def acces(self):
        """Les dispositions citées par leur numéro dans la requête, au-dessus des résultats de qmd."""
        entrees = []
        for texte, statut, cibles in dispositions(self.requete, self.extrait.unites, self.extrait.unite_de):
            if statut == "interne":
                entrees += [f'<a class="disposition" href="{self.lien(i)}">{escape(self.extrait.libelles[i])}</a>'
                            for i in cibles]
            elif statut == "hors_extrait":
                entrees.append(hors_extrait(texte))
            else:
                entrees.append(f'<span class="non-resolu">{escape(texte)} (not found in the extract)</span>')
        return f'<p id="acces">Provision cited: {"; ".join(dict.fromkeys(entrees))}</p>\n' if entrees else ""

    def resultats(self, trouves):
        if not trouves:
            return self.message("No passage found", "Try other terms, or browse the table of contents. "
                                "The answer may lie outside the extract.")
        nombre = "1 passage" if len(trouves) == 1 else f"{len(trouves)} passages"
        liste = "\n".join(
            f"""<li><a class="resultat" id="r{rang}" href="{self.lien(i, rang)}">{escape(self.extrait.libelles[i])}</a>
<p>{escape(self.extrait.passages[i]['texte'])}</p></li>""" for rang, i in enumerate(trouves, 1))
        return self.page(f"{self.requete}: {nombre}", self.formulaire()
                         + f'<h2 id="resultats" tabindex="-1">{nombre} for ‘{escape(self.requete)}’</h2>\n{self.acces()}'
                         f'<p class="proches">{PROCHES}</p>\n<ol>\n{liste}\n</ol>')

    def ouvrir(self, chemin):
        """La page à cette adresse, ou None."""
        return self.unite(chemin) if chemin in self.extrait.unites else None

    def unite(self, ident):
        u = self.extrait.unites[ident]
        titre = f'<h1 id="{ident}" tabindex="-1">{escape(u["numero"])}<br><span>{escape(u["titre"])}</span></h1>\n'
        passages = "\n".join(self.passage(p) for p in u["passages"])
        return self.page(u["numero"], titre + self.renvois(u) + passages, ident)

    def absente(self, ident):
        return self.page("Outside the extract", f"<h1>Outside the extract</h1>\n<p>‘{escape(ident)}’ is not in "
                         "the extract. The table of contents lists the articles and annexes available.</p>")

    def renvois(self, element):
        """Une ligne sous le texte, qui reste intact. Deux mentions du même renvoi n'en font qu'une."""
        entrees = []
        for r in element["renvois"]:
            if r["statut"] == "interne":
                entree = f'<a class="renvoi" href="{self.lien(r["cible"])}">{escape(self.extrait.libelles[r["cible"]])}</a>'
            elif r["statut"] == "hors_extrait":
                entree = hors_extrait(r["texte"])
            else:
                entree = f'<span class="non-resolu">{escape(r["texte"])} (unresolved reference)</span>'
            if entree not in entrees:
                entrees.append(entree)
        return f'<p class="renvois">Cross-references: {"; ".join(entrees)}</p>\n' if entrees else ""

    def passage(self, p):
        numero = f'<span class="numero">{escape(p["numero"])}</span> ' if "numero" in p else ""
        marque = f' <span class="marque-m">▼{escape(p["modification"])}</span>' if "modification" in p else ""
        libelle = escape(self.extrait.libelles[p["id"]])
        return f"""<div class="passage n{self.extrait.niveaux[p['id']]}" id="{p['id']}" tabindex="-1" role="group" aria-label="{libelle}">
<p>{numero}<span class="texte">{escape(p['texte'])}</span>{marque}
<a class="direct" href="{self.lien(p['id'])}" aria-label="Direct link: {libelle}">¶</a></p>
{self.renvois(p)}<p class="suite"><strong>{libelle}</strong> {self.retour()}<a href="#sommaire">Table of contents</a>
<a href="#avis">Version and limits</a></p>
</div>"""


class RenduB(Rendu):
    """Le parcours B : les pages de A, plus les synthèses et les liens dans les deux sens."""

    styles = ("style.css", "syntheses.css")
    entete = ' <a href="#syntheses">Syntheses</a>'

    def __init__(self, wiki, *args):
        super().__init__(*args)
        self.wiki = wiki

    def vers(self, page, ancre="titre"):
        """L'adresse d'une synthèse : /roles/deployer#titre, ou #c-art_26.par_2 pour une citation."""
        return self.adresse(quote(page.chemin), ancre, self.rang)

    def ouvrir(self, chemin):
        page = self.wiki.pages.get(unquote(chemin))
        return self.synthese(page) if page else super().ouvrir(chemin)

    def synthese(self, page):
        vues = Counter()

        def lien(cible, ancre, libelle):
            genre, ident = self.wiki.resoudre(cible, ancre)
            texte = escape(libelle or cible)
            if genre == "citation":
                vues[ident] += 1
                # La première citation d'un passage porte l'ancre que visent les liens retour.
                suffixe = f"-{vues[ident]}" if vues[ident] > 1 else ""
                return f'<a class="citation" id="c-{ident}{suffixe}" href="{self.lien(ident)}">{texte}</a>'
            if genre == "unite":
                return f'<a href="{self.lien(ident)}">{texte}</a>'
            if genre == "page":
                return f'<a href="{self.vers(self.wiki.pages[ident])}">{texte}</a>'
            return f'<span class="non-resolu">{texte} (not in the reader)</span>'

        return self.page(page.titre, f'<h1 id="titre" tabindex="-1">{escape(page.titre)}</h1>\n{ORIGINE}\n'
                         f'<div class="synthese">\n{page.html(lien)}\n</div>', page.chemin)

    def renvois(self, element):
        """Sous les renvois, chaque synthèse qui cite le passage, ou l'unité entière, et mène à la citation."""
        ident, ligne = element["id"], ""
        entiere = ident in self.extrait.unites
        liens = [f'<a href="{self.vers(p, "c-" + ident)}">{escape(p.titre)}</a>' for p in self.wiki.citees.get(ident, [])]
        if liens:
            quoi = f"{self.extrait.libelles[ident]} as a whole" if entiere else "this passage"
            ligne = f'<p class="citee">Syntheses citing {quoi}: {"; ".join(liens)}</p>\n'
        elif not entiere:
            ligne = '<p class="citee sans">No synthesis cites this passage.</p>\n'
        return super().renvois(element) + ligne

    def sommaire(self, courante):
        def entree(page):
            ici = ' aria-current="page"' if page.chemin == courante else ""
            return f'<li><a href="{self.vers(page)}"{ici}>{escape(page.titre)}</a></li>'

        def liste(pages):
            return "<ul>\n" + "\n".join(map(entree, pages)) + "\n</ul>"

        blocs = [f"<h3>{nom}</h3>\n{liste(pages)}" for nom, pages in self.wiki.groupes.items() if pages]
        if LIMITES in self.wiki.pages:
            blocs.append(liste([self.wiki.pages[LIMITES]]))
        blocs = "\n".join(blocs)
        return ('<div class="lateral">\n<nav id="syntheses" tabindex="-1" aria-labelledby="titre-syntheses">\n'
                f'<h2 id="titre-syntheses">Syntheses</h2>\n{blocs}\n</nav>\n{super().sommaire(courante)}\n</div>')


class Serveur(ThreadingHTTPServer):
    daemon_threads = True
    session = None

    def service_actions(self):
        if self.session and self.session.verrou.acquire(blocking=False):
            try:
                self.session.expirer()
            finally:
                self.session.verrou.release()


class Requete(BaseHTTPRequestHandler):
    timeout = 10
    cache = "no-cache"

    def envoyer(self, corps, statut=200, mime="text/html"):
        donnees = corps.encode("utf-8")
        self.send_response(statut)
        self.send_header("Content-Type", mime + "; charset=utf-8")
        self.send_header("Content-Length", str(len(donnees)))
        self.send_header("Cache-Control", self.cache)
        if statut == 303:
            self.send_header("Location", corps)
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy", CSP)
        self.end_headers()
        try:
            self.wfile.write(donnees)
        except (BrokenPipeError, ConnectionResetError):
            pass  # Le lecteur a déjà ouvert une autre page.

    def do_GET(self):
        if self.headers.get("Host") != self.server.hote:
            return self.envoyer("", 403)
        url = urlsplit(self.path)
        chemin = url.path
        # split() réduit aussi les espaces insécables, qu'un copier-coller du texte apporte.
        champs = parse_qs(url.query)
        requete = " ".join(champs.get("q", [""])[0].split())
        rang = champs.get("r", [""])[0]
        rang = int(rang) if rang in RANGS else None
        rendu = self.server.rendu(requete, rang)
        if len(requete) > REQUETE_MAX or not requete.isprintable():
            rendu = self.server.rendu()
            return self.envoyer(rendu.message("Request refused", f"At most {REQUETE_MAX} characters, "
                                              "with no control characters."), 400)
        if chemin == "/":
            return self.rechercher(rendu) if requete else self.envoyer(rendu.accueil())
        if chemin[1:] in rendu.styles:
            return self.envoyer((ICI / chemin[1:]).read_text(encoding="utf-8"), mime="text/css")
        page = rendu.ouvrir(chemin[1:])
        return self.envoyer(page or rendu.absente(unquote(chemin[1:])), 200 if page else 404)

    def rechercher(self, rendu):
        try:
            trouves = self.server.recherche.chercher(rendu.requete)
        except (subprocess.SubprocessError, ValueError, KeyError) as erreur:
            self.log_error("qmd : %s", getattr(erreur, "stderr", None) or erreur)
            return self.envoyer(rendu.message("Search unavailable", "The table of contents and the text "
                                              "are still available. Search again, or restart the server."), 503)
        return self.envoyer(rendu.resultats(trouves))


class RequeteSession(Requete):
    """Les GET relisent une page déjà produite. Seuls les formulaires du lecteur modifient la session."""

    cache = "no-store"

    def log_message(self, *args):
        pass  # Ne pas journaliser les adresses, requêtes ni erreurs de qmd.

    def do_GET(self):
        if self.headers.get_all("Host") != [self.server.hote]:
            return self.envoyer("", 403)
        if self.path in ["/session.css", *("/" + s for s in self.server.rendu().styles)]:
            return self.envoyer((ICI / self.path[1:]).read_text(encoding="utf-8"), mime="text/css")
        session = self.server.session
        with session.verrou:
            html = session.page(self.path)
        self.envoyer(html or "", 200 if html else 404)

    def do_POST(self):
        hote = self.server.hote
        # Avec no-referrer, le navigateur peut transmettre Origin: null. Le jeton reste obligatoire.
        if (self.path != "/" or self.headers.get_all("Host") != [hote]
                or self.headers.get("Origin") not in (None, "null", "http://" + hote)
                or self.headers.get("Sec-Fetch-Site") not in (None, "same-origin")):
            return self.envoyer("", 403)
        try:
            taille = int(self.headers.get("Content-Length", "0"))
            if (not 0 < taille <= 65536 or self.headers.get("Transfer-Encoding")
                    or self.headers.get_content_type() != "application/x-www-form-urlencoded"):
                return self.envoyer("", 400)
            corps = self.rfile.read(taille)
            params = parse_qs(corps.decode("ascii"), keep_blank_values=True, strict_parsing=True,
                              errors="strict", max_num_fields=8)
            if len(corps) != taille or any(len(v) != 1 for v in params.values()):
                return self.envoyer("", 400)
        except ValueError:
            return self.envoyer("", 400)
        session = self.server.session
        with session.verrou:
            code, page = session.agir({k: v[0] for k, v in params.items()})
        self.envoyer(page, code)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=8789)
    parser.add_argument("--extrait", type=Path, default=EXTRAIT, help="extrait à lire (défaut : celui du pilote)")
    parser.add_argument("--base", type=Path, help="base dont le wiki ouvre le parcours B (défaut : parcours A, sans wiki)")
    parser.add_argument("--session", type=Path, help="dossier privé des traces, hors Git")
    parser.add_argument("--taches", type=Path, help="fichier des questions fictives")
    parser.add_argument("--ids", nargs="+", help="identifiants des tâches dans l'ordre de présentation")
    parser.add_argument("--delai", type=int, help="secondes par tâche")
    args = parser.parse_args()
    if any(v is not None for v in (args.session, args.taches, args.ids, args.delai)):
        if not (args.session and args.taches and args.ids and args.delai and args.delai > 0):
            parser.error("--session, --taches, --ids et --delai positif sont requis ensemble")
        try:
            fiches = taches(args.taches, args.ids)
            prive(args.session, creer=True)
        except (OSError, ValueError) as erreur:
            parser.error(str(erreur))
    if not shutil.which("qmd"):
        parser.error("installer d'abord qmd (essayé avec la version 2.9.0)")
    try:
        extrait = Extrait(args.extrait)
    except (OSError, ValueError) as erreur:
        parser.error(f"extrait illisible : {erreur}")
    rendu = partial(Rendu, extrait)
    if args.base:
        try:
            rendu = partial(RenduB, Wiki(args.base, extrait), extrait)
        except (OSError, ValueError) as erreur:
            parser.error(f"wiki illisible : {erreur}")
    gestionnaire = RequeteSession if args.session else Requete
    with tempfile.TemporaryDirectory() as base, Serveur(("127.0.0.1", args.port), gestionnaire) as serveur:
        serveur.hote = "127.0.0.1:" + str(serveur.server_port)
        serveur.rendu = rendu
        print("Indexation des passages avec qmd. La première fois, le modèle peut se télécharger…", flush=True)
        try:
            serveur.recherche = Recherche(Path(base), extrait)
        except subprocess.CalledProcessError as erreur:
            parser.error(erreur.stderr or "indexation impossible")
        if args.session:
            serveur.session = Session(args.session, fiches, args.delai, rendu, serveur.recherche)
        print(f"Ouvrir http://{serveur.hote}   (Ctrl+C pour arrêter)", flush=True)
        try:
            serveur.serve_forever()
        finally:
            if serveur.session:
                with serveur.session.verrou:
                    serveur.session.fermer()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
