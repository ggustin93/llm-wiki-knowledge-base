"""Extrait hors ligne les articles du pilote depuis l'archive HTML d'EUR-Lex. Python 3.9+.

L'archive reste hors dépôt, dans le dossier AI_ACT_UX_DIR (défaut : ~/orca/data/ai-act-ux).
Son nom et son empreinte sont lus dans manifeste.json.
"""
import argparse
import hashlib
import html
import itertools
import json
import os
import re
import sys
from collections import Counter
from html.parser import HTMLParser
from pathlib import Path

ICI = Path(__file__).resolve().parent
DONNEES = "~/orca/data/ai-act-ux"
NATURES = {"art": "article", "anx": "annex"}
UNITES = ("art_3", "art_6", "art_16", "art_26", "art_27", "anx_III")
VIDES = {"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "wbr"}
BLANCS = re.compile(r"[ \t\r\n\f]+")  # les blancs du HTML : l'espace insécable est du texte


class Noeud:
    def __init__(self, tag, attrs, debut):
        self.tag, self.attrs, self.debut, self.fin = tag, attrs, debut, debut
        self.enfants = []

    @property
    def classes(self):
        return (self.attrs.get("class") or "").split()

    def elements(self):
        return [e for e in self.enfants if isinstance(e, Noeud)]

    def brut(self):
        return "".join(e if isinstance(e, str) else e.brut() for e in self.enfants)

    def texte(self):
        return BLANCS.sub(" ", self.brut()).strip(" ")


class Arbre(HTMLParser):
    """Arbre du document, avec la position de chaque élément dans la chaîne."""

    def __init__(self, page):
        super().__init__()
        self.page = page
        self.lignes = [0] + [m.end() for m in re.finditer("\n", page)]
        # Le nombre d'octets avant chaque caractère : l'extrait publie des octets, pas des caractères.
        self.octets = list(itertools.accumulate((len(c.encode("utf-8")) for c in page), initial=0))
        self.pile = [Noeud("", {}, 0)]
        self.par_id = {}
        self.feed(page)
        self.close()

    def position(self):
        ligne, colonne = self.getpos()
        return self.lignes[ligne - 1] + colonne

    def octets_de(self, noeud):
        """Début et fin (exclue) d'un élément, en octets dans l'archive."""
        return [self.octets[noeud.debut], self.octets[noeud.fin]]

    def handle_starttag(self, tag, attrs):
        noeud = Noeud(tag, dict(attrs), self.position())
        self.pile[-1].enfants.append(noeud)
        if noeud.attrs.get("id"):
            self.par_id.setdefault(noeud.attrs["id"], []).append(noeud)
        if tag in VIDES:
            noeud.fin = noeud.debut + len(self.get_starttag_text())
        else:
            self.pile.append(noeud)

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)
        if tag not in VIDES:
            self.pile.pop().fin = self.position() + len(self.get_starttag_text())

    def handle_endtag(self, tag):
        for i in range(len(self.pile) - 1, 0, -1):
            if self.pile[i].tag == tag:
                self.pile[i].fin = self.page.index(">", self.position()) + 1
                del self.pile[i:]
                return

    def handle_data(self, data):
        self.pile[-1].enfants.append(data)


class Contexte:
    """Un paragraphe, un point ou une unité, et les alinéas qu'il a déjà reçus."""

    def __init__(self, prefixe, type_=None, numero=None, parent=None):
        self.prefixe, self.type, self.numero, self.parent = prefixe, type_, numero, parent
        self.alineas = 0

    def base_des_points(self):
        if self.alineas < 2:
            return self.prefixe
        return f"{self.prefixe}.al_{self.alineas}"


class Unite:
    def __init__(self, ident, noeud, arbre):
        self.ident, self.noeud, self.arbre = ident, noeud, arbre
        self.numero = self.titre = ""
        # La dernière marque avant l'unité vaut encore à son début ; ▼B est le texte d'origine.
        avant = re.findall(r"[▼►]([A-Z]\d*)</a>", arbre.page[:noeud.debut])
        self.marque = avant[-1] if avant else "B"
        self.passages = []
        racine = Contexte(ident)
        self.lire(noeud.elements(), racine)
        self.verifier_complet()

    def ajouter(self, noeud, contexte):
        contexte.alineas += 1
        premier = contexte.alineas == 1 and contexte.type
        passage = {
            "id": contexte.prefixe if premier else f"{contexte.prefixe}.al_{contexte.alineas}",
            "type": contexte.type if premier else "alinéa",
            "parent": contexte.parent if premier else contexte.prefixe,
        }
        if premier:
            passage["numero"] = contexte.numero
        passage["texte"] = noeud.texte()
        if self.marque != "B":
            passage["modification"] = self.marque
        passage["octets"] = self.arbre.octets_de(noeud)
        self.passages.append(passage)

    def lire(self, elements, contexte):
        """Alinéas, paragraphes et points contenus dans une unité, un paragraphe ou un point."""
        courant = contexte  # dans une unité, un alinéa suit le dernier paragraphe numéroté
        for e in elements:
            classes = e.classes
            if "modref" in classes:
                self.marque = e.texte().lstrip("▼►")
            elif "title-article-norm" in classes or "title-annex-1" in classes:
                self.numero = e.texte()
            elif "eli-title" in classes or "title-annex-2" in classes:
                self.titre = e.texte()
            elif e.tag == "div" and "norm" in classes and self.etiquette(e) is not None:
                courant = self.paragraphe(e, contexte)
            elif "grid-container" in classes:
                self.point(e, courant)
            elif e.tag == "p" and e.texte():
                self.ajouter(e, courant)
            elif e.texte():
                raise ValueError(f"{self.ident} : élément non reconnu <{e.tag} class={classes}>")

    @staticmethod
    def etiquette(noeud):
        for e in noeud.elements():
            if "no-parag" in e.classes:
                return e
        return None

    def paragraphe(self, noeud, unite):
        numero = self.etiquette(noeud).texte().strip()  # sans l'espacement de mise en page
        contexte = Contexte(f"{self.ident}.par_{re.sub(r'[^0-9a-z]', '', numero)}",
                            "paragraphe", numero, unite.prefixe)
        for corps in noeud.elements():
            if "no-parag" in corps.classes:
                continue
            if any(e.tag in ("p", "div") for e in corps.elements()):
                if any(isinstance(t, str) and t.strip() for t in corps.enfants):
                    raise ValueError(f"{contexte.prefixe} : texte hors alinéa")
                self.lire(corps.elements(), contexte)
            else:
                self.ajouter(corps, contexte)
        return contexte

    def point(self, noeud, contexte):
        etiquette, corps = noeud.elements()
        numero = etiquette.texte().strip()
        base = contexte.base_des_points()
        point = Contexte(f"{base}.pt_{re.sub(r'[^0-9a-z]', '', numero)}", "point", numero, base)
        if not corps.elements() or corps.elements()[0].tag != "p":
            raise ValueError(f"{point.prefixe} : point sans texte d'introduction")
        self.lire(corps.elements(), point)

    def verifier_complet(self):
        """Contrôle indépendant de l'arbre : aucun caractère de l'unité n'est perdu ni déplacé."""
        source = self.arbre.page[self.noeud.debut:self.noeud.fin]
        source = re.sub(r'<p class="modref">.*?</p>', "", source, flags=re.DOTALL)
        source = html.unescape(re.sub(r"<[^>]*>", "", source))
        lu = self.numero + self.titre + "".join(
            p.get("numero", "") + p["texte"] for p in self.passages)
        if re.sub(r"\s", "", source) != re.sub(r"\s", "", lu):
            raise ValueError(f"{self.ident} : le texte extrait diffère du texte de l'archive")


# Renvois. Un renvoi est une chaîne d'éléments, dans les deux sens de lecture : « Article 6(3), second
# subparagraph, point (a) » ou « point 2 of Annex III ». La grammaire couvre les formes des six unités ;
# toute autre forme numérotée, ou lue en partie seulement, ressort comme non résolue.
ORDINAUX = ("first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth")
NUM = r"\d+[a-z]?"
SEP = r"(?:, and |, or |, | and | or | to )"
ETIQUETTE = rf"\((?:{NUM}|[a-z]{{1,4}})\)"
NUMERO = rf"{NUM}(?:(?:{ETIQUETTE})+(?:{SEP}(?:{ETIQUETTE})+)*)?(?!\w)"  # « 6 », « 6(3)(a) », « 6(1) and (2) »
POINT = rf"(?:{NUM}\b|{ETIQUETTE})(?: ?\([a-z]{{1,4}}\))*"
NATURE_ACTE = "(?:Regulation|Directive|Framework Decision|Decision|Recommendation)"
NUMERO_ACTE = r"(?:\((?:EU|EC|EEC|JHA)\) )?(?:No )?\d+/\d+(?:/(?:EU|EC|EEC|JHA))?"
ELEMENT = re.compile(
    rf"(?<![\w-])(?:Articles? (?P<article>{NUMERO}(?:{SEP}{NUMERO})*)"
    r"|Annex (?P<annexe>[IVXL]+)\b"
    r"|Chapter (?P<chapitre>[IVXL]+)\b"
    r"|Section (?P<section>\d+)\b"
    rf"|[Pp]aragraphs? (?P<paragraphe>{NUMERO}(?:{SEP}{NUMERO})*)"
    rf"|(?P<alinea>{'|'.join(ORDINAUX)}) subparagraph\b"
    rf"|[Pp]oints? (?P<point>{POINT}(?:{SEP}{POINT})*)"
    rf"|(?P<acte>(?:Annex to )?(?:(?:Council|Commission|Delegated|Implementing) )*{NATURE_ACTE}s? "
    rf"{NUMERO_ACTE}(?:{SEP}{NUMERO_ACTE})*))")
NIVEAUX = {"acte": 0, "chapitre": 1, "article": 1, "annexe": 1, "section": 2, "paragraphe": 2, "alinea": 3,
           "point": 4}
VERS_LE_FIN = re.compile(r",? ")
VERS_LE_LARGE = re.compile(r",? (?:of|to|in) (?:the )?")
# Un autre texte nommé sans numéro.
ACTE_NOMME = re.compile(rf",? (?:of )?(?P<acte>TFEU|TEU|the (?:Treaty|Charter)|that {NATURE_ACTE})\b")
# Ce qui suit un renvoi et en change la cible sans être reconnu : un autre texte, ou d'autres numéros.
SUITE_PERDUE = re.compile(
    r",? (?:of (?:the |that )?[A-Z]\w*|thereof\b)"
    rf"|(?:{SEP}| )?(?:\([0-9a-z]{{1,4}}\)|\d+[a-z]?\b|[IVXL]+\b)")
RESTE = re.compile(
    r"(?<![\w-])(?:(?i:articles?|(?:sub)?paragraphs?|points?|sections?|chapters?|titles?|recitals?|annex(?:es)?)"
    r" (?:\d|\([0-9a-z]{1,4}\)|[IVXL]+\b)[^ ,;.]*"
    rf"|(?i:{'|'.join(ORDINAUX)}|last|preceding|previous|following|next) (?:sub)?paragraphs?\b)")


def etiquettes(liste):
    """« 1, 3 to 5 » → [1], [3], [4], [5] ; « 5 (b) and (c) » → [5, b], [5, c]. None : plage non numérique."""
    morceaux = re.split(f"({SEP})", liste)
    lues = []
    for separateur, element in zip(["", *morceaux[1::2]], morceaux[::2]):
        lue = re.findall(r"\w+", element)
        if separateur == " to ":
            bornes = lues[-1] + lue
            if len(bornes) != 2 or not all(b.isdigit() for b in bornes) or int(bornes[0]) >= int(bornes[1]):
                return None
            lues += [[str(n)] for n in range(int(bornes[0]) + 1, int(bornes[1]) + 1)]
            continue
        if lues and element[0] == "(":  # (c) remplace (b), le dernier de même nature, et garde ce qui précède
            memes = [i for i, x in enumerate(lues[-1]) if x[0].isdigit() == lue[0][0].isdigit()]
            lue = lues[-1][:memes[-1] if memes else None] + lue
        lues.append(lue)
    return lues


def precise(m, large):
    """Vrai si un élément peut en préciser un autre : le point d'un paragraphe, ou d'un autre point."""
    niveau, niveau_large = NIVEAUX[m.lastgroup], NIVEAUX[large.lastgroup]
    return niveau > niveau_large or m.lastgroup == large.lastgroup == "point"


class Chaine:
    """Un renvoi : ses éléments, du plus large au plus fin, sa place dans le texte et s'il se tient."""

    def __init__(self, m):
        self.elements, self.debut, self.fin, self.coherente = [m], m.start(), m.end(), True

    def prolonger(self, m, texte):
        """Ajoute l'élément suivant s'il appartient au même renvoi, et dit s'il l'a fait."""
        if self.elements[0]["acte"]:
            return False
        if VERS_LE_LARGE.fullmatch(texte, self.fin, m.start()):
            self.coherente = self.coherente and precise(self.elements[0], m)
            self.elements.insert(0, m)
        elif VERS_LE_FIN.fullmatch(texte, self.fin, m.start()) and precise(m, self.elements[-1]):
            self.elements.append(m)
        else:
            return False
        self.fin = m.end()
        return True


def chaines(texte):
    trouvees = []
    for m in ELEMENT.finditer(texte):
        if not (trouvees and trouvees[-1].prolonger(m, texte)):
            trouvees.append(Chaine(m))
    return trouvees


def cibles(elements, unite, paragraphe):
    """Les identifiants visés par une chaîne sans autre acte ; [None] si une étiquette n'est pas lisible."""
    bases = [unite if elements[0].lastgroup == "paragraphe" else paragraphe]
    for m in elements:
        nature, valeur = m.lastgroup, m[m.lastgroup]
        if nature == "annexe":
            bases = ["anx_" + valeur]
        elif nature == "chapitre":
            bases = ["chap_" + valeur]
        elif nature == "section":
            bases = [f"{b}.sct_{valeur}" for b in bases] if m is not elements[0] else ["sct_" + valeur]
        elif nature == "alinea":
            rang = ORDINAUX.index(valeur) + 1
            # Le premier alinéa d'un paragraphe porte l'identifiant du paragraphe.
            bases = [b if rang == 1 and ".par_" in b else f"{b}.al_{rang}" for b in bases]
        else:
            lues = etiquettes(valeur)
            if lues is None:
                return [None]
            if nature == "point":
                bases = [b + "".join(".pt_" + x for x in lue) for b in bases for lue in lues]
            else:  # « 6(3)(a) » : article, paragraphe, point
                debuts = ["art_"] if nature == "article" else [b + ".par_" for b in bases]
                bases = [d + tete + "".join(f".{'par' if x[0].isdigit() else 'pt'}_{x}" for x in suite)
                         for d in debuts for tete, *suite in lues]
    return bases


def renvois(texte, unite, paragraphe, connus):
    plat = texte.replace("\xa0", " ")  # même longueur : les positions restent celles du texte
    trouves, reste = [], plat
    for chaine in chaines(plat):
        elements, debut, fin = chaine.elements, chaine.debut, chaine.fin
        acte = elements[0]["acte"]
        ids = [None]  # un autre acte n'a jamais un identifiant de ce règlement
        if not acte:
            nomme, suite = ACTE_NOMME.match(plat, fin), SUITE_PERDUE.match(plat, fin)
            if nomme:
                acte, fin = nomme["acte"], nomme.end()
            elif suite:
                fin = suite.end()
            elif chaine.coherente:
                ids = cibles(elements, unite, paragraphe)
        for cible in ids:
            if acte or cible and cible.split(".")[0] not in UNITES:
                statut = "hors_extrait"
            else:
                statut = "interne" if cible in connus else "non_resolu"
            renvoi = {"texte": texte[debut:fin], "cible": cible, "statut": statut}
            if acte:
                renvoi["acte"] = acte
            trouves.append(renvoi)
        reste = reste[:debut] + " " * (fin - debut) + reste[fin:]
    trouves += [{"texte": texte[m.start():m.end()], "cible": None, "statut": "non_resolu"}
                for m in RESTE.finditer(reste)]
    return trouves


def relier(unites):
    connus = {u["id"] for u in unites} | {p["id"] for u in unites for p in u["passages"]}
    for u in unites:
        u["renvois"] = renvois(u["titre"], u["id"], u["id"], connus)
        for p in u["passages"]:
            paragraphe = re.match(r"[^.]+(?:\.par_[^.]+)?", p["id"])[0]
            p["renvois"] = renvois(p["texte"], u["id"], paragraphe, connus)


def extraire(archive, manifeste):
    arbre = Arbre(archive.decode("utf-8"))
    unites = []
    for ident in UNITES:
        noeuds = arbre.par_id.get(ident, [])
        if len(noeuds) != 1:
            raise ValueError(f"{ident} : {len(noeuds)} élément(s) dans l'archive, 1 attendu")
        u = Unite(ident, noeuds[0], arbre)
        unites.append({"id": ident, "numero": u.numero, "titre": u.titre,
                       "lien": f"{manifeste['url']}#{ident}",
                       "octets": arbre.octets_de(u.noeud), "passages": u.passages})
    relier(unites)
    source = {cle: manifeste[cle] for cle in ("url", "celex", "date_collecte", "langue", "sha256")}
    return {"source": source, "unites": unites}


def dossier_donnees():
    """Le dossier hors dépôt : l'archive, et par défaut le jeu de test (sceller.py)."""
    return Path(os.environ.get("AI_ACT_UX_DIR") or DONNEES).expanduser()


def chemin_archive(manifeste):
    return dossier_donnees() / manifeste["fichier"]


def lire_archive(manifeste):
    archive = chemin_archive(manifeste).read_bytes()
    empreinte = hashlib.sha256(archive).hexdigest()
    if empreinte != manifeste["sha256"]:
        raise ValueError(f"SHA-256 de l'archive {empreinte}, différent du manifeste")
    return archive


def note(element):
    """Les renvois d'un titre ou d'un passage qui sortent de l'extrait ou restent sans cible."""
    groupes = []
    for statut, libelle in (("hors_extrait", "outside the extract"), ("non_resolu", "unresolved")):
        vises = [r["cible"] or r["texte"]
                 for r in element["renvois"] if r["statut"] == statut]
        if vises:
            groupes.append(f"{libelle}: {'; '.join(dict.fromkeys(vises))}")
    return f" ⟦{' | '.join(groupes)}⟧" if groupes else ""


def nom_fichier(unite):
    """anx_III : annex-iii.md, le nom de sa conversion. L'identifiant, contrôlé par le lecteur, ne contient aucun chemin."""
    nature, numero = unite["id"].split("_", 1)
    return f"{NATURES[nature]}-{numero.lower()}.md"


def liste(unite):
    """Une ligne par passage, imbriquée sous son parent, avec son identifiant."""
    lignes = []
    niveaux = {unite["id"]: -1}
    for p in unite["passages"]:
        niveau = niveaux[p["id"]] = niveaux[p["parent"]] + 1
        texte = f"{p['numero']} {p['texte']}" if "numero" in p else p["texte"]
        lignes.append(f"{'  ' * niveau}- `{p['id']}` {texte}{note(p)}")
    return lignes


def en_markdown(extrait):
    s = extrait["source"]
    lignes = [f"# Extract {s['celex']} ({s['langue']})", "",
              f"Produced by extraire.py from the archive collected on {s['date_collecte']}. Same version [on EUR-Lex]({s['url']}).",
              "Scope and limits: README.md. Only the text published in the Official Journal is authentic.",
              "Between ⟦ ⟧, outside the legal text: the cross-references that cannot be followed in the extract."]
    for u in extrait["unites"]:
        lignes += ["", f"## {u['numero']}: {u['titre']}{note(u)}", "",
                   f"[On EUR-Lex]({u['lien']})", "", *liste(u)]
    return "\n".join(lignes) + "\n"


def fichiers(extrait):
    return {"extrait.json": json.dumps(extrait, ensure_ascii=False, indent=1) + "\n",
            "extrait.md": en_markdown(extrait)}


def passages(extrait):
    return [p for u in extrait["unites"] for p in u["passages"]]


def controler(extrait):
    """Ce qui se voit sans l'archive."""
    presentes = {u["id"] for u in extrait["unites"] if u["passages"]}
    problemes = [f"unité manquante : {i}" for i in UNITES if i not in presentes]
    comptes = Counter([u["id"] for u in extrait["unites"]] + [p["id"] for p in passages(extrait)])
    problemes += [f"identifiant dupliqué : {i}" for i, n in comptes.items() if n > 1]
    problemes += [f"renvoi non résolu : {e['id']} → {r['cible'] or r['texte']}"
                  for e in extrait["unites"] + passages(extrait)
                  for r in e.get("renvois", []) if r["statut"] == "non_resolu"]
    return problemes


def ecarts(lus, voulus):
    """Les passages, par identifiant, qui manquent, sont en trop ou diffèrent."""
    return ([f"passage manquant : {i}" for i in voulus if i not in lus]
            + [f"passage en trop : {i}" for i in lus if i not in voulus]
            + [f"passage différent : {i}" for i in voulus if i in lus and lus[i] != voulus[i]])


def comparer(dossier, extrait, attendu):
    problemes = ecarts({p["id"]: p for p in passages(extrait)}, {p["id"]: p for p in passages(attendu)})
    for nom, contenu in fichiers(attendu).items():
        fichier = dossier / nom
        if not fichier.is_file() or fichier.read_bytes() != contenu.encode("utf-8"):
            problemes.append(f"{nom} diffère d'une nouvelle extraction")
    return problemes


def verifier(dossier, manifeste):
    extrait = json.loads((dossier / "extrait.json").read_text(encoding="utf-8"))
    problemes = controler(extrait)
    if chemin_archive(manifeste).is_file():
        problemes += comparer(dossier, extrait, extraire(lire_archive(manifeste), manifeste))
        etat = "conforme à l'archive"
    else:
        etat = f"non comparé à l'archive (absente : {chemin_archive(manifeste)})"
    if problemes:
        sys.exit("\n".join(problemes))
    print(f"{len(passages(extrait))} passages, {etat}")


def main():
    options = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    options.add_argument("--dossier", type=Path, default=ICI,
                         help="dossier du manifeste et de l'extrait (défaut : celui du script)")
    options.add_argument("--verifier", action="store_true",
                         help="contrôle l'extrait en place sans le réécrire")
    args = options.parse_args()
    manifeste = json.loads((args.dossier / "manifeste.json").read_text(encoding="utf-8"))
    if args.verifier:
        verifier(args.dossier, manifeste)
        return
    extrait = extraire(lire_archive(manifeste), manifeste)
    for nom, contenu in fichiers(extrait).items():
        (args.dossier / nom).write_bytes(contenu.encode("utf-8"))
    print(f"{len(extrait['unites'])} unités, {len(passages(extrait))} passages")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as erreur:
        sys.exit(f"erreur : {erreur}")
