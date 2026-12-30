"""Sessions locales du lecteur AI Act et export pour notation aveugle. Python 3.9+."""
import argparse
import json
import os
import re
import secrets
import stat
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from threading import Lock
from html import escape, unescape
from urllib.parse import parse_qs, urlsplit
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parents[1]))
import sceller

TRACE = re.compile(r"session-[0-9a-f]{32}\.json")
EXPORTS = ("notation.json", "correspondance.json")
TEMPORAIRE = re.compile(r"\.session-[a-z0-9_]{8}\.tmp")


def taches(fichier, ids):
    """Ne lire que le fichier des questions. La trace en garde les identifiants seuls."""
    erreurs, fiches = [], {}
    lignes = fichier.read_text(encoding="utf-8-sig").splitlines()
    for ident, champs in sceller.decouper(fichier.name, lignes, erreurs):
        sceller.controler_champs(fichier.name, ident, champs, sceller.CHAMPS_TACHE, erreurs)
        if ident in fiches:
            erreurs.append("doublon")
        fiches[ident] = tuple(sceller.texte_de(champs, c) for c in sceller.CHAMPS_TACHE)
    if erreurs or not ids or len(ids) != len(set(ids)) or not set(ids) <= fiches.keys():
        raise ValueError("fichier de questions ou sélection de tâches invalide")
    return [(i, *fiches[i]) for i in ids]


def prive(dossier, creer=False):
    """Contrôler le chemin réel avant toute création, y compris dans un worktree ou un dépôt nu."""
    dossier = dossier.expanduser().resolve()
    for parent in (dossier, *dossier.parents):
        if (parent.name.casefold() == ".git" or os.path.lexists(parent / ".git")
                or ((parent / "HEAD").is_file() and (parent / "objects").is_dir())):
            raise ValueError("traces interdites dans un dépôt Git")
    if creer:
        dossier.mkdir(mode=0o700, exist_ok=True)
    info = dossier.stat()
    if info.st_uid != os.getuid() or stat.S_IMODE(info.st_mode) != 0o700:
        raise ValueError("dossier personnel de mode 0700 attendu")
    if creer and any(os.path.lexists(dossier / nom) for nom in EXPORTS):
        raise ValueError("export déjà présent, ouvrir un autre dossier de sessions")
    return dossier


def fichiers(dossier, temporaires=False):
    for f in dossier.iterdir():
        if f.name not in EXPORTS and not TRACE.fullmatch(f.name) and not (temporaires and TEMPORAIRE.fullmatch(f.name)):
            continue
        info = f.lstat()
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid()
                or stat.S_IMODE(info.st_mode) != 0o600 or info.st_nlink != 1):
            raise ValueError("fichier de session non privé")
        yield f


def effacer(dossier):
    traces = exports = temporaires = 0
    # Vérifier les droits de tous les fichiers reconnus avant la première suppression.
    for f in list(fichiers(dossier, temporaires=True)):
        f.unlink()
        if f.name in EXPORTS:
            exports += 1
        elif TRACE.fullmatch(f.name):
            traces += 1
        else:
            temporaires += 1
    print(f"Effacement : {traces} trace(s), {exports} export(s), {temporaires} temporaire(s).")
    restants = sum(1 for _ in dossier.iterdir())
    if restants:
        raise ValueError(f"{restants} fichier(s) non reconnu(s) laissé(s) en place")


@contextmanager
def preparer(chemin, donnees):
    """Écrire en privé et retirer le temporaire en cas d'échec."""
    prive(chemin.parent)
    f = tempfile.NamedTemporaryFile(dir=chemin.parent, prefix=".session-", suffix=".tmp",
                                    mode="w", encoding="utf-8", delete=False)
    try:
        with f:
            json.dump(donnees, f, ensure_ascii=False, indent=2)
        yield Path(f.name)
    finally:
        Path(f.name).unlink(missing_ok=True)


def ecrire(chemin, donnees):
    with preparer(chemin, donnees) as temporaire:
        temporaire.replace(chemin)


def champ(jeton):
    return f'<input type="hidden" name="jeton" value="{jeton}">'


# Seules les balises produites par Rendu sont concernées. Les textes sont déjà échappés.
LIEN = re.compile(r'<a ([^>]*?)href="(/[^"]*)"([^>]*)>(.*?)</a>')


class Vue:
    """Un formulaire de navigation par page. Un double envoi retrouve la même destination."""

    def __init__(self, source, jeton):
        self.jeton = jeton
        self.source = source
        self.liens = []
        self.deja = {}

    def bouton(self, m):
        avant, url, apres, texte = m.groups()
        if url == "/" and self.recherche:
            # Aucun bouton avant Search, même dans l'en-tête (soumission implicite par Entrée).
            return m[0].replace('href="/"', 'href="#q"')
        self.liens.append(urlsplit(unescape(url)))
        return (f'<button {avant}form="navigation" name="ouvrir" value="{len(self.liens)}"'
                f' formnovalidate{apres}>{texte}</button>')


class Session:
    def __init__(self, dossier, fiches, delai, rendu, recherche, horloge=time.monotonic):
        self.verrou = Lock()
        self.fiches, self.rendu, self.recherche = fiches, rendu, recherche
        self.extrait = rendu().extrait
        self.horloge, self.delai = horloge, delai
        self.debut = None
        self.bilan = ""
        self.jeton = secrets.token_hex(24)
        ident = secrets.token_hex(16)
        self.chemin = prive(dossier, creer=True) / f"session-{ident}.json"
        self.trace = {"session": ident, "delai_s": delai, "observations": [],
                      "parcours": "B" if hasattr(rendu(), "wiki") else "A",
                      "preparation": recherche.preparation,
                      "mise_a_jour": None}
        recherche.reinitialiser()

    def page(self, chemin):
        self.expirer()  # Un GET peut précéder le prochain contrôle périodique du serveur.
        if chemin != "/" and self.debut is None:
            return None
        if self.debut is not None:
            vue = self.pages.get(chemin)
            return self.afficher(vue) if vue else None
        contenu = "<h1>Session complete</h1>"
        if self.fiches:
            contenu = f"""<h1>Ready?</h1>
<p>You have {self.delai} seconds for this task.</p>
<form method="post" action="/">{champ(self.jeton)}
<button name="action" value="debut">Start task</button></form>"""
        return f"""<!doctype html>
<html lang="en-GB"><head><meta charset="utf-8"><title>Task · AI Act extract</title>
<meta name="viewport" content="width=device-width, initial-scale=1">
<link rel="stylesheet" href="/style.css"></head><body>
<div class="colonnes"><main>{self.bilan}{contenu}{self.rendu().avis}</main></div></body></html>"""

    def nouvelle_page(self, html, adresse, source=False):
        jeton = secrets.token_hex(24)
        vue = self.formulaires[jeton] = Vue(source, jeton)
        # Réunir la recherche et la réponse dans le même formulaire, recherche en premier.
        debut, separateur, suite = html.partition('<h1>Search the extract</h1>\n<form role="search" action="/#resultats">')
        vue.recherche = ""
        if separateur:
            recherche, _, fin = suite.partition("</form>")
            recherche = recherche.replace(' required autocomplete="off">', ' autocomplete="off">')
            recherche = recherche.replace("<button>", '<button name="action" value="chercher" formnovalidate>')
            vue.recherche = '<div role="search">' + recherche + "</div>"
            html = debut + fin
        html = LIEN.sub(vue.bouton, html)
        html = html.replace("</header>", '<a href="#tache">Task</a></header>')
        html = html.replace("</head>", '<link rel="stylesheet" href="/session.css"></head>')
        vue.html = html
        self.pages[adresse] = vue

    def afficher(self, vue, erreur=""):
        champs = self.brouillon
        jeton = vue.jeton
        options = "".join(
            f'<option value="{cle}"{" selected" if champs.get("confiance") == cle else ""}>{texte}</option>'
            for cle, texte in (("basse", "Low"), ("moyenne", "Medium"), ("haute", "High")))
        # HTML ignore le premier saut de ligne après <textarea>. Garder ceux du brouillon.
        panneau = f"""<section id="tache" tabindex="-1"><h2>Task</h2>{erreur}
<p>{escape(self.scenario)} <strong>{escape(self.question)}</strong></p>
<form id="navigation" method="post" action="/" autocomplete="off">{champ(jeton)}{vue.recherche}
<p>Time limit: {self.delai} seconds. Do not include names or links.
If the extract is insufficient, explain what is missing.</p>
<label>Conclusion or explanation<br><textarea id="conclusion" name="conclusion" required>
{escape(champs.get("conclusion", ""))}</textarea></label>
<label>Passages (e.g. Article 6(3)), one per line. Optional if abstaining.<br>
<textarea id="references" name="references">
{escape(champs.get("references", ""))}</textarea></label>
<label>Confidence <select id="confiance" name="confiance" required><option value="">Choose</option>
{options}</select></label>
<button name="action" value="remise">Submit answer</button>
<button name="action" value="abstention">Insufficient information</button>
<button name="action" value="abandon" formnovalidate>Abandon task</button></form></section>"""
        titre = "<h1>Search the extract</h1>" if vue.recherche else ""
        return vue.html.replace("<main>", "<main>" + titre + panneau, 1)

    def commencer(self):
        ident, self.scenario, self.question = self.fiches[0]
        self.pages, self.formulaires, self.resultats = {}, {}, {}
        self.brouillon = {}
        self.derniere = None
        self.source_vue = False
        self.compteurs = {"recherches": 0, "reformulations": 0, "passages": 0,
                          "retours_sources": 0, "appels_generation": 0,
                          "appels_qmd": 0, "erreurs_qmd": 0, "encodages": 0, "jetons": None}
        self.obs = {"tache": ident, "consultation": self.compteurs}
        self.nouvelle_page(self.rendu().accueil(), "/")
        self.debut = self.horloge()
        return 303, "/"

    def chercher(self, q, deja):
        if q in deja:
            return 303, deja[q]
        self.compteurs["recherches"] += 1
        if self.derniere is not None and q != self.derniere:
            self.compteurs["reformulations"] += 1
        self.derniere = q
        rendu = self.rendu(q)
        avant = self.recherche.appels_qmd
        try:
            page = rendu.resultats(self.recherche.chercher(q))
        except (OSError, subprocess.SubprocessError, ValueError, KeyError):
            self.compteurs["erreurs_qmd"] += 1
            page = rendu.message("Search unavailable", "You can still browse the table of contents.")
        # Chaque appel de consultation porte exactement une ligne vec:, même en cas d'échec.
        appels = self.recherche.appels_qmd - avant
        self.compteurs["appels_qmd"] += appels
        self.compteurs["encodages"] += appels
        adresse = "/v/" + secrets.token_hex(12)
        self.nouvelle_page(page, adresse)
        self.resultats[q] = adresse
        deja[q] = adresse + "#resultats"
        return 303, deja[q]

    def ouvrir(self, numero, vue):
        if not re.fullmatch(r"[1-9][0-9]{0,5}", numero) or int(numero) > len(vue.liens):
            return 400, "Unknown link."
        i = int(numero)
        if i in vue.deja:
            return 303, vue.deja[i]
        url = vue.liens[i - 1]
        params = dict((k, v[0]) for k, v in parse_qs(url.query).items())
        q, rang = params.get("q", ""), params.get("r")
        if url.path == "/":
            adresse = self.resultats[q] if q else "/"
        else:
            html = self.rendu(q, rang).ouvrir(url.path[1:])
            if not html:
                return 404, "Page not found."
            source = url.path[1:] in self.extrait.unites
            if url.fragment in self.extrait.passages:
                self.compteurs["passages"] += 1
            if source and (vue.source is None or (not vue.source and self.source_vue)):
                self.compteurs["retours_sources"] += 1
            self.source_vue |= source
            adresse = "/v/" + secrets.token_hex(12)
            # True pour le texte, False pour la recherche, None pour une page du wiki.
            self.nouvelle_page(html, adresse, True if source else None)
        vue.deja[i] = adresse + "#" + url.fragment
        return 303, vue.deja[i]

    def agir(self, champs):
        jeton, action = champs.get("jeton"), champs.get("action")
        if not jeton:
            return 403, ""
        if action == "debut" and jeton == self.jeton and self.fiches:
            return self.commencer() if self.debut is None else (303, "/")
        if self.debut is None or jeton not in self.formulaires:
            return 409, 'This form is out of date. <a href="/">Continue</a>'
        duree = self.horloge() - self.debut
        if duree >= self.delai:
            return self.terminer("depassement", self.delai)
        vue = self.formulaires[jeton]
        if action == "abandon":
            return self.terminer(action, duree)
        self.brouillon = {cle: champs.get(cle, "") for cle in ("conclusion", "references", "confiance")}

        def refuser(champ, message):
            erreur = (f'<p role="alert" tabindex="-1" autofocus><a href="#{champ}">{escape(message)}</a> '
                      'The timer is still running.</p>')
            return 400, self.afficher(vue, erreur)

        if "ouvrir" in champs:
            return self.ouvrir(champs["ouvrir"], vue)
        if action == "chercher" or (not action and "q" in champs):
            q = " ".join(champs.get("q", "").split())
            if not q or len(q) > 240 or not q.isprintable():
                return refuser("q", "Enter a search term of up to 240 printable characters.")
            return self.chercher(q, vue.deja)
        if action not in ("remise", "abstention"):
            return 400, ""

        conclusion = champs.get("conclusion", "").strip()
        if not conclusion:
            return refuser("conclusion", "Enter a conclusion or explanation.")
        if re.search(r"https?://|localhost|127\.0\.0\.1|(?<!\w)/\S|/(?:roles/|topics/|art_|anx_|v/)", conclusion, re.I):
            return refuser("conclusion", "Remove links from your conclusion.")
        refs = {" ".join(self.extrait.libelles[i].split()): i for i in self.extrait.passages}
        passages = set()
        for ligne in champs.get("references", "").splitlines():
            p = " ".join(ligne.split())
            if not p:
                continue
            ident = refs.get(p, p)
            if ident not in self.extrait.passages:
                return refuser("references", f"Unknown passage: {p}. Enter a passage label or identifier.")
            passages.add(ident)
        if action == "remise" and not passages:
            return refuser("references", "Enter at least one passage.")
        confiance = champs.get("confiance")
        if confiance not in ("basse", "moyenne", "haute"):
            return refuser("confiance", "Choose your confidence level.")
        return self.terminer(action, duree, confiance, conclusion, passages)

    def expirer(self):
        """Le serveur appelle cette méthode même en l'absence de requêtes."""
        if self.debut is not None and self.horloge() - self.debut >= self.delai:
            self.terminer("depassement", self.delai)

    def fermer(self):
        self.expirer()
        if self.debut is not None:
            self.terminer("abandon", self.horloge() - self.debut)

    def terminer(self, action, duree, confiance=None, conclusion=None, passages=()):
        self.compteurs["appels_modeles"] = self.compteurs["encodages"] + self.compteurs["appels_generation"]
        observation = dict(self.obs, issue=action, duree_s=duree, confiance=confiance,
                           conclusion=conclusion, references=sorted(passages))
        trace = dict(self.trace, observations=[*self.trace["observations"], observation])
        ecrire(self.chemin, trace)
        self.trace = trace
        self.brouillon.clear()
        self.pages.clear()
        self.formulaires.clear()
        self.fiches.pop(0)
        message = {"depassement": "Time is up.", "abandon": "Task abandoned."}.get(action, "Answer recorded.")
        self.bilan = f"<p>{message}</p>"
        self.jeton = secrets.token_hex(24)
        self.debut = None
        return 303, "/"


def exporter(dossier, traces):
    if any(f.name in EXPORTS for f in traces):
        raise ValueError("export déjà présent")
    lignes = []
    for f in traces:
        trace = json.loads(f.read_text(encoding="utf-8"))
        for obs in trace["observations"]:
            if obs["issue"] in ("remise", "abstention"):
                reponse = {cle: obs[cle] for cle in ("tache", "conclusion", "references")}
                lien = {"session": trace["session"], "parcours": trace["parcours"], "tache": obs["tache"]}
                lignes.append((reponse, lien))
    if not lignes:
        raise ValueError("aucune réponse à noter")
    secrets.SystemRandom().shuffle(lignes)
    table, notation = dossier / "correspondance.json", dossier / "notation.json"
    liens = [dict(lien, ligne=n) for n, (_, lien) in enumerate(lignes, 1)]
    # Écrire les deux fichiers avant de publier le premier. Annuler si le second renommage échoue.
    with preparer(table, liens) as correspondance, preparer(notation, [r for r, _ in lignes]) as reponses:
        correspondance.replace(table)
        try:
            reponses.replace(notation)
        except BaseException:
            table.unlink()
            raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("commande", choices=["exporter", "effacer"])
    parser.add_argument("dossier", type=Path)
    args = parser.parse_args()
    try:
        dossier = prive(args.dossier)
        if args.commande == "exporter":
            exporter(dossier, list(fichiers(dossier)))
        else:
            effacer(dossier)
    except (OSError, ValueError) as erreur:
        parser.error(str(erreur))


if __name__ == "__main__":
    main()
