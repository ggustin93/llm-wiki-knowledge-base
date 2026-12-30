"""Les synthèses du parcours B : les pages wiki/roles/ et wiki/topics/ d'une base, lues une fois. Python 3.9+.

Une page est une donnée. Seul le Markdown que ces pages emploient est mis en forme : titres, paragraphes,
listes sans imbrication, remarques en « > », gras et [[liens]]. Tout le reste s'affiche tel quel.
"""
import re
import sys
from html import escape
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parents[1]))  # python3 -I n'y met pas ce dossier
from extraire import nom_fichier

GROUPES = {"roles": "Roles", "topics": "Topics"}
# Liée depuis chaque synthèse, elle s'ouvre comme elles, mais n'en est pas une : aucun passage n'y renvoie.
LIMITES = "extract-and-limits"
FRONTMATTER = re.compile(r"\A---\n.*?\n---\n", re.DOTALL)
LIGNE = re.compile(r"(##|###|-|\d+\.|>) +(.+)")
GENRES = {"##": "h2", "###": "h3", "-": "ul", ">": "blockquote"}
LIEN_OU_GRAS = re.compile(r"\[\[([^\[\]|#]+)(?:#([^\[\]|]*))?(?:\|([^\[\]]*))?\]\]|\*\*(?=\S)(.+?)\*\*")


def decouper(corps):
    """Les blocs d'une page : [balise, premier numéro, textes]."""
    blocs, suite = [], False
    for ligne in corps.splitlines():
        m = LIGNE.fullmatch(ligne)
        genre = GENRES.get(m[1], "ol") if m else "p"
        dernier = blocs[-1] if blocs else [None]
        if not ligne.strip():
            suite = False
        elif suite and (genre == "p" or genre == dernier[0] == "blockquote"):
            dernier[2][-1] += "\n" + (m[2] if m else ligne)
        elif genre in ("ul", "ol") and genre == dernier[0]:
            dernier[2].append(m[2])
            suite = True
        else:
            blocs.append([genre, m[1][:-1] if genre == "ol" else None, [m[2] if m else ligne]])
            suite = genre not in ("h2", "h3")
    return blocs


def en_ligne(texte, lien):
    """Le HTML d'un texte. lien(cible, ancre, libellé) rend celui d'un [[lien]]."""
    morceaux, fin = [], 0
    for m in LIEN_OU_GRAS.finditer(texte):
        cible, ancre, libelle, gras = m.groups()
        morceaux += [escape(texte[fin:m.start()]),
                     f"<strong>{en_ligne(gras, lien)}</strong>" if gras else lien(cible, ancre, libelle)]
        fin = m.end()
    return "".join(morceaux) + escape(texte[fin:])


class Page:
    def __init__(self, chemin, texte):
        self.chemin = chemin  # « roles/deployer »
        titre, _, corps = FRONTMATTER.sub("", texte).lstrip().partition("\n")
        if not titre.startswith("# "):
            raise ValueError(f"{chemin}.md : titre « # … » attendu en tête")
        self.titre = titre[2:].strip()
        self.blocs = decouper(corps)

    def html(self, lien):
        sortie = []
        for genre, numero, textes in self.blocs:
            contenus = [en_ligne(t, lien) for t in textes]
            if genre in ("ul", "ol"):
                contenus = ["\n" + "".join(f"<li>{c}</li>\n" for c in contenus)]
            debut = f' start="{numero}"' if numero else ""
            sortie.append(f"<{genre}{debut}>{contenus[0]}</{genre}>")
        return "\n".join(sortie)


class Wiki:
    """Les pages servies, les synthèses par groupe, et celles qui citent chaque passage ou unité."""

    def __init__(self, base, extrait):
        self.extrait = extrait
        self.unites = {nom_fichier(u)[:-len(".md")]: u["id"] for u in extrait.unites.values()}
        racine = base / "wiki"
        fichiers = [f for groupe in GROUPES for f in sorted((racine / groupe).glob("*.md"))]
        if not fichiers:
            raise ValueError(f"aucune synthèse dans {racine}/roles ou {racine}/topics")
        limites = racine / (LIMITES + ".md")
        for chemin in [*(racine / groupe for groupe in GROUPES), *fichiers, limites]:
            if chemin.is_symlink():
                raise ValueError(f"lien symbolique refusé : {chemin.relative_to(racine)}")
        self.pages = {}
        for f in [*fichiers, *([limites] if limites.is_file() else [])]:
            chemin = f.relative_to(racine).as_posix()[:-len(".md")]
            self.pages[chemin] = Page(chemin, f.read_text(encoding="utf-8"))
        self.groupes = {nom: [p for c, p in self.pages.items() if c.startswith(groupe + "/")]
                        for groupe, nom in GROUPES.items()}
        self.citees = {}
        for pages in self.groupes.values():
            for page in pages:
                self.relever(page)

    def relever(self, page):
        """Note les passages que cite une synthèse. Le rendu lui-même les donne : un lien retour a toujours son ancre."""
        def noter(cible, ancre, _):
            genre, ident = self.resoudre(cible, ancre)
            if genre == "citation" and page not in self.citees.setdefault(ident, []):
                self.citees[ident].append(page)
            return ""

        page.html(noter)

    def resoudre(self, cible, ancre):
        """Ce que vise un [[lien]] : une citation du texte, une unité, une page servie, ou (None, None)."""
        cible = cible[:-len(".md")] if cible.endswith(".md") else cible
        dossier, _, nom = cible.rpartition("/")
        unite = self.unites.get(nom)
        if dossier == "raw/md" and unite:
            ident = unite if ancre is None else ancre
            if self.extrait.unite_de.get(ident) == unite:
                return "citation", ident
        # Une page de source résume une unité que le lecteur affiche en entier : le lien ouvre l'unité.
        elif dossier == "sources" and unite:
            return "unite", unite
        elif cible in self.pages:
            return "page", cible
        return None, None
