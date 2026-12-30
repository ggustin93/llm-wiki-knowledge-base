"""Reconnaît les dispositions citées par leur numéro dans une recherche. Python 3.9+.

Règles fixes, sans qmd ni modèle : le classement des résultats n'en dépend pas.
"""
import re
import sys
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parents[1]))  # python3 -I n'y met pas ce dossier
from extraire import ORDINAUX

ROMAINS = ("I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII", "XIII", "XIV", "XV")
NUM = r"\d+(?:[a-z]\b)?"
LETTRE = r"(?:[ivx]{2,4}|[a-z])"
# Une lettre sans parenthèse ne vaut qu'en fin de référence : « point 5 a limit » n'a pas de point (a).
FIN = r"(?=\s*(?:$|[,;.?]|(?:of|in|annex)\b))"
SOUS_POINT = rf"(?:[ ,]*\(?(?P<sous_point>{LETTRE})(?:\)|{FIN}))?"
ALINEA = r"sub-?para(?:graph\b|\.|\b)"
ORDINAL = "|".join(ORDINAUX) + r"|\d+(?:st|nd|rd|th)"
ELEMENT = re.compile(
    rf"\b(?:article|art\.?) ?(?P<article>{NUM})"
    rf"|\bannex (?P<annexe>(?:{'|'.join(ROMAINS)}|\d+)\b(?!['’]))(?:[ ,.]+(?P<point_annexe>{NUM})\)?{SOUS_POINT})?"
    rf"|\b(?P<ordinal>{ORDINAL}) {ALINEA}|\b{ALINEA} ?(?P<alinea>\d+)"
    rf"|(?:\bpara(?:graph\b|\.|\b)|§) ?\(?(?P<paragraphe>{NUM})\)?"
    rf"|\b(?:point|pt)\b\.? ?(?:\(?(?P<point>{NUM})\)?{SOUS_POINT.replace('sous_point', 'sous_point_2')}"
    # Sauf « a » et « i », des mots, une lettre seule vaut aussi devant un autre mot : « point h CE marking ».
    rf"|\(?(?P<point_lettre>{LETTRE})(?:\)|{FIN}|(?<!\b[ai])\b(?!['’])))"
    rf"|\(?\b(?P<lettre>{LETTRE})\)"
    rf"|\(?\b(?P<numero>{NUM})\)|(?<=\d)\.(?P<decimale>\d+)", re.IGNORECASE)
LIAISON = re.compile(r"[ ,]*(?:(?:of|in) (?:the )?)?", re.IGNORECASE)

# Un autre acte nommé juste après la référence, ou juste avant : l'article 6 du RGPD n'est pas celui-ci.
SIGLE = (r"\b(?:(?:UK |EU )?GDPR|TFEU|TEU|ECHR|DSA|DMA|General Data Protection Regulation"
         r"|(?:Digital Services|Digital Markets|Data Governance|Data|Cyber Resilience) Act)\b")
NUMEROTE = (r"\b(?:regulation|directive|(?:framework )?decision|recommendation) (?:\([a-z]+\) )?(?:no\.? ?)?"
            r"\d+/\d+(?:/[a-z]+)?")
# « the Charter of Fundamental Rights », « national law » ; pas « the obligations under national law ».
NOMME = (r"(?:(?!(?:and|or|on|under|for|in|of|to|by|with|from|a|an|the|who|that|which)\b)[\w-]+ ){0,5}"
         r"(?:regulation|directive|decision|recommendation|treaty|charter|convention|constitution|act|law|code)\b"
         r"(?:(?! and | or )[^,;?])*")
ACTE_APRES = re.compile(rf",? (?:(?:(?:of|under|in) (?:the )?)?(?:{SIGLE}|{NUMEROTE})|of (?:the )?{NOMME})",
                        re.IGNORECASE)
ACTE_AVANT = re.compile(rf"(?:{SIGLE}|{NUMEROTE})(?:['’]s)?,? $", re.IGNORECASE)
# « Article 6(1) and (2) of … » : la suite d'une énumération, entre la référence et l'acte nommé.
ENUMERATION = re.compile(rf"(?:(?:,|,? (?:and|or)) (?:(?:paragraphs?|points?) )?"
                         rf"(?:(?:\((?:{NUM}|{LETTRE})\))+|{NUM}\b(?!/)))*", re.IGNORECASE)
# « the Regulation » sans autre précision désigne celui de l'extrait.
CE_REGLEMENT = re.compile(r"2024/1689|\bAI (?:act|regulation)\b|artificial intelligence act"
                          r"|regulation .*artificial intelligence"
                          r"|^,? of (?:the |this )?(?:regulation|act)\b(?! (?:on|concerning|laying|no|\(|\d))",
                          re.IGNORECASE)


def rang(ordinal):
    chiffres = re.match(r"\d+", ordinal)
    return int(chiffres[0]) if chiffres else ORDINAUX.index(ordinal.lower()) + 1


class Reference:
    """Une disposition citée : son article ou son annexe, et ce qui la précise, dans l'ordre de lecture."""

    def __init__(self, debut):
        self.debut = self.fin = debut
        self.racine = self.paragraphe = self.alinea = self.numero = None
        self.points = []

    def accepte(self, m):
        """Un second article, paragraphe ou alinéa ouvre une autre référence."""
        return not (self.racine and (m["article"] or m["annexe"])
                    or self.paragraphe and m["paragraphe"]
                    or self.alinea and (m["ordinal"] or m["alinea"]))

    def ajouter(self, m):
        self.fin = m.end()
        if m["article"]:
            self.racine = "art_" + m["article"].lower()
        elif m["annexe"]:
            annexe = m["annexe"].upper()
            if annexe.isdigit() and 0 < int(annexe) <= len(ROMAINS):
                annexe = ROMAINS[int(annexe) - 1]
            self.racine = "anx_" + annexe
        elif m["paragraphe"]:
            self.paragraphe = m["paragraphe"].lower()
        elif m["ordinal"] or m["alinea"]:
            self.alinea = rang(m["ordinal"] or m["alinea"])
        elif m["numero"] or m["decimale"]:
            self.numero = (m["numero"] or m["decimale"]).lower()
        self.points += [m[g].lower() for g in ("point_annexe", "sous_point", "point", "sous_point_2",
                                                  "point_lettre", "lettre") if m[g]]

    def lectures(self):
        """Paragraphe et points. « 6(3) » vise un paragraphe, « 3(4) » un point ; « (b) of point 5 » s'inverse."""
        lectures = [(self.paragraphe, self.points)]
        if self.numero:
            lectures = [(self.paragraphe, [self.numero, *self.points])]
            if not self.paragraphe:
                lectures.append((self.numero, self.points))
        lectures += [(paragraphe, points[::-1]) for paragraphe, points in lectures]
        # « point 5b » : le point (b) du point 5, faute d'un point 5b.
        return lectures + [(paragraphe, re.findall(r"\d+|[a-z]+", " ".join(points)))
                           for paragraphe, points in lectures]

    def cibles(self, connus):
        """Les identifiants de l'extrait que la référence désigne."""
        exactes, sans_alinea = [], []
        for paragraphe, points in self.lectures():
            base = self.racine + (f".par_{paragraphe}" if paragraphe else "")
            suite = "".join(f".pt_{p}" for p in points)
            if self.alinea:
                exactes += [f"{base}.al_{self.alinea}{suite}", f"{base}{suite}.al_{self.alinea}"]
            # Le premier alinéa d'un paragraphe ou d'un point porte l'identifiant de celui-ci.
            if not self.alinea or (self.alinea == 1 and (paragraphe or points)):
                exactes.append(base + suite)
            if not self.alinea:
                sans_alinea.append(base + suite)
        trouvees = [i for i in dict.fromkeys(exactes) if i in connus]
        # « paragraph 3, point (a) » : l'alinéa qui porte la liste est souvent omis.
        return trouvees or [i for i in connus if re.sub(r"\.al_\d+", "", i) in sans_alinea]


def reperer(requete):
    """Les références de la requête qui nomment un article ou une annexe."""
    references = []
    for m in ELEMENT.finditer(requete):
        derniere = references[-1] if references else None
        if not (derniere and LIAISON.fullmatch(requete, derniere.fin, m.start()) and derniere.accepte(m)):
            derniere = Reference(m.start())
            references.append(derniere)
        derniere.ajouter(m)
    return [r for r in references if r.racine]


def dispositions(requete, unites, connus):
    """Pour chaque référence, son texte, son statut et ses cibles : interne, hors_extrait ou introuvable."""
    trouvees = []
    for reference in reperer(requete):
        debut, fin = reference.debut, reference.fin
        apres = ACTE_APRES.match(requete, ENUMERATION.match(requete, fin).end())
        avant = ACTE_AVANT.search(requete[:debut])
        acte = apres or avant
        autre_acte = bool(acte) and not CE_REGLEMENT.search(acte[0])
        if autre_acte and apres:
            fin = apres.end()
        elif autre_acte:
            debut = avant.start()
        cibles = []
        if autre_acte or reference.racine not in unites:
            statut = "hors_extrait"
        else:
            cibles = reference.cibles(connus)
            statut = "interne" if cibles else "introuvable"
        trouvees.append((requete[debut:fin].strip(), statut, cibles))
    return trouvees
