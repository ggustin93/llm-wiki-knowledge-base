"""Contrôle, scelle et vérifie le jeu de test du pilote, hors ligne. Python 3.9+.

Le jeu reste hors dépôt, dans le dossier donné en argument ou par AI_ACT_UX_JEU
(défaut : jeu-de-test dans le dossier des données, voir extraire.py). Aucun contenu du jeu n'est affiché :
seulement des identifiants de tâche, des comptes et des empreintes.
"""
import argparse
import collections
import datetime
import hashlib
import itertools
import json
import os
import re
import sys
from pathlib import Path

sys.path.append(str(Path(__file__).resolve().parent))  # python3 -I n'y met pas ce dossier
from extraire import dossier_donnees

ICI = Path(__file__).resolve().parent
SCELLEMENT = "scellement.json"
FICHIERS = {"questions": "taches.md", "corrige": "corrige.md"}
EXEMPLES = "exemples-dev.md"
STATUTS = ("humain", "LLM")
CATEGORIES = ("definition", "rapprochement", "condition", "insuffisante")
CHAMPS_TACHE = ("Scénario", "Question")
CHAMPS_CORRIGE = ("Catégorie", "Décidable", "Faits requis", "Passages acceptés",
                  "Erreurs éliminatoires", "Abstention")
LISTES = ("Faits requis", "Erreurs éliminatoires")
SANS_PASSAGE = ("", "sans objet", "aucun")
CHAMP = re.compile(rf"\s*({'|'.join(CHAMPS_TACHE + CHAMPS_CORRIGE)})\s*:(.*)")
ELEMENT = re.compile(r"-\s+\S")
TITRE = re.compile(r"## +(T-[A-Za-z0-9]{4})\s*")
DATE = re.compile(r"\s*Date\s*:\s*(\d{4}-\d{2}-\d{2})\s*")
STATUT = re.compile(r"\s*Statut\s*:\s*(.*?)\s*")
EMPREINTE = re.compile(r"\s*SHA-256\s+(taches\.md|corrige\.md)\s*:\s*([0-9a-fA-F]{64})\s*")
VERIFIEE = re.compile(r"- +(T-[A-Za-z0-9]{4})\s*")


def empreinte(octets):
    return hashlib.sha256(octets).hexdigest()


class Refus(Exception):
    """Les problèmes à afficher, sans rien du contenu du jeu."""


def lire(nom, octets):
    try:
        return octets.decode("utf-8-sig").splitlines()
    except UnicodeDecodeError:
        raise Refus([f"{nom} : pas en UTF-8"]) from None


def scalaire(lignes):
    """Le chemin écrit en YAML sur une ou plusieurs lignes, sans guillemets ni commentaire ; vide s'il est illisible."""
    if lignes[0].startswith((">", "|")):
        return " ".join(filter(None, lignes[1:]))
    texte = " ".join(filter(None, lignes))
    if texte.startswith(('"', "'")):
        cite = re.match(r"""(["'])(.*?)\1\s*(?:#|$)""", texte)
        return cite[2].replace("''", "'") if cite else ""  # YAML double l'apostrophe entre apostrophes
    return re.split(r"(?:^|\s)#", texte)[0].strip()


def collections_qmd(dossier):
    """Les dossiers indexés que déclarent les configurations qmd : globales et locales."""
    conf = os.environ.get("QMD_CONFIG_DIR") or (
        Path(os.environ["XDG_CONFIG_HOME"], "qmd") if os.environ.get("XDG_CONFIG_HOME")
        else Path.home() / ".config" / "qmd")
    fichiers = [(f, Path.home()) for f in Path(conf).glob("*.y*ml")]
    for a in (dossier, *dossier.parents, ICI, *ICI.parents):
        fichiers += [(f, a) for f in (a / ".qmd").glob("index.y*ml")]
    for fichier, base in fichiers:
        lignes = fichier.read_text(encoding="utf-8").splitlines()
        for n, ligne in enumerate(lignes):
            cle = re.match(r"(\s*)path\s*:(.*)", ligne)
            if not cle:
                continue
            valeur = [cle[2].strip()]
            for suite in lignes[n + 1:]:  # qmd replie un chemin long sur les lignes suivantes
                if len(suite) - len(suite.lstrip()) <= len(cle[1]):
                    break
                valeur.append(suite.strip())
            chemin = scalaire(valeur)
            if not chemin:
                raise Refus([f"configuration qmd illisible : {fichier}, ligne {n + 1}"])
            yield base / Path(chemin).expanduser()


def contient(dossier, chemin):
    """Vrai si chemin est dossier ou s'y trouve, liens et casse du système compris."""
    return dossier.exists() and any(
        a.exists() and os.path.samefile(a, dossier) for a in (chemin, *chemin.parents))


def controler_emplacement(jeu):
    """Le jeu et ses fichiers, liens suivis, restent hors de tout dépôt, base et index."""
    chemins = {jeu, *(f.resolve() for f in jeu.glob("*.md"))}
    indexes = list(collections_qmd(jeu))
    problemes = []
    for chemin in sorted(chemins):
        for a in (chemin, *chemin.parents):
            if a.name.casefold() in ("wiki", "raw") and (a.parent / "kb.env").is_file():
                problemes.append(f"le jeu est sous {a.name.casefold()}/ d'une base : {chemin}")
            if (a / ".git").exists():
                problemes.append(f"le jeu est dans un dépôt git : {chemin}")
        if any(contient(i, chemin) or contient(chemin, i) for i in indexes):
            problemes.append(f"le jeu touche une collection qmd : {chemin}")
    if problemes:
        raise Refus(problemes)


def decouper(nom, lignes, problemes):
    """Les sections « ## T-XXXX » et leurs champs, dans l'ordre du fichier."""
    trouvees, champs, champ = [], None, None
    for n, ligne in enumerate(lignes, 1):
        if ligne.startswith("## "):
            titre = TITRE.fullmatch(ligne)
            champs, champ = {}, None
            if titre:
                trouvees.append((titre[1], champs))
            else:  # la ligne n'est pas réaffichée : elle peut contenir du texte du jeu
                problemes.append(f"{nom} : ligne {n} : titre de section invalide (« ## T-XXXX »)")
        elif champs is None or ligne.startswith("#"):
            continue
        elif etiquette := CHAMP.fullmatch(ligne):
            champ = etiquette[1]
            if champ in champs:
                problemes.append(f"{nom} : ligne {n} : {trouvees[-1][0]} : champ {champ} en double")
            champs[champ] = [etiquette[2].strip()]
        elif champ:
            champs[champ].append(ligne.strip())
    return trouvees


def texte_de(champs, nom_du_champ):
    return " ".join(filter(None, champs.get(nom_du_champ, []))).strip()


def controler_champs(nom, ident, champs, attendus, problemes):
    problemes += [f"{nom} : {ident} : champ {c} interdit ici" for c in champs if c not in attendus]
    for c in attendus:
        if c in LISTES:
            vide = not any(ELEMENT.match(ligne) for ligne in champs.get(c, []))
        else:  # Passages : une tâche indécidable peut n'en accepter aucun
            vide = c not in champs or (c != "Passages acceptés" and not texte_de(champs, c))
        if vide:
            problemes.append(f"{nom} : {ident} : champ {c} absent ou vide")


def controler_corrige(nom, ident, champs, passages, problemes):
    """La cohérence d'une fiche de corrigé ; rend sa catégorie."""
    def refuser(message):
        problemes.append(f"{nom} : {ident} : {message}")

    categorie, decidable = texte_de(champs, "Catégorie"), texte_de(champs, "Décidable")
    if categorie not in CATEGORIES:
        refuser(f"catégorie inconnue (attendue : {', '.join(CATEGORIES)})")
    elif decidable != ("non" if categorie == "insuffisante" else "oui"):
        refuser("Décidable ne correspond pas à la catégorie (« non » pour insuffisante seule)")
    liste = texte_de(champs, "Passages acceptés").rstrip(".")
    acceptes = [] if liste.casefold() in SANS_PASSAGE else [x.strip(" `") for x in liste.split(",")]
    for rang, passage in enumerate(acceptes, 1):
        if passage not in passages:
            refuser(f"passage accepté n° {rang} absent de l'extrait")
    if decidable == "oui" and not acceptes:
        refuser("champ Passages acceptés vide pour une tâche décidable")
    abstention = texte_de(champs, "Abstention").rstrip(".").casefold()
    if decidable == "oui" and abstention != "sans objet":
        refuser("Abstention doit valoir « sans objet » pour une tâche décidable")
    elif decidable == "non" and abstention == "sans objet":
        refuser("Abstention doit dire ce qui manque pour une tâche indécidable")
    return categorie


def question(champs):
    return " ".join(texte_de(champs, "Question").casefold().split())


def controler(jeu, depot):
    """Les octets contrôlés, extrait compris, et les identifiants des tâches, dans leur ordre."""
    absents = [f"{n} absent" for n in (*FICHIERS.values(), EXEMPLES) if not (jeu / n).is_file()]
    if absents:
        raise Refus(absents)
    octets = {cle: (jeu / nom).read_bytes() for cle, nom in FICHIERS.items()}
    octets["extrait"] = (depot / "extrait.json").read_bytes()
    extrait = json.loads(octets["extrait"].decode("utf-8"))
    passages = {p["id"] for u in extrait["unites"] for p in u["passages"]}
    problemes, fiches = [], {}
    for cle, nom in FICHIERS.items():
        trouvees = decouper(nom, lire(nom, octets[cle]), problemes)
        fiches[cle] = dict(trouvees)
        if len(trouvees) != 12:
            problemes.append(f"{nom} : {len(trouvees)} tâche(s), 12 attendues")
        comptes = collections.Counter(i for i, _ in trouvees)
        problemes += [f"{nom} : identifiant en double : {i}" for i, n in comptes.items() if n > 1]

    taches, corriges = fiches["questions"], fiches["corrige"]
    ecart = sorted(set(taches) ^ set(corriges))
    if ecart:
        problemes.append(f"identifiants différents entre taches.md et corrige.md : {', '.join(ecart)}")
    elif list(taches) != list(corriges):
        problemes.append("ordre différent entre taches.md et corrige.md")
    for ident, champs in taches.items():
        controler_champs("taches.md", ident, champs, CHAMPS_TACHE, problemes)
    categories = {}
    for ident, champs in corriges.items():
        controler_champs("corrige.md", ident, champs, CHAMPS_CORRIGE, problemes)
        categories[ident] = controler_corrige("corrige.md", ident, champs, passages, problemes)
    comptes = collections.Counter(categories.values())
    problemes += [f"corrige.md : {c} : {comptes[c]} tâche(s), 3 attendues"
                  for c in CATEGORIES if comptes[c] != 3]
    suite = [categories.get(i) for i in taches]
    if len(suite) == 12 and len(list(itertools.groupby(suite))) == len(CATEGORIES):
        problemes.append("taches.md : les sections sont regroupées par catégorie")

    controler_exemples(jeu, taches, passages, problemes)
    if problemes:
        raise Refus(problemes)
    return octets, list(taches)


def controler_exemples(jeu, taches, passages, problemes):
    """Exemples de développement : tâche et corrigé, sous un titre ou deux au même identifiant."""
    exemples = {}
    lignes = lire(EXEMPLES, (jeu / EXEMPLES).read_bytes())
    for ident, champs in decouper(EXEMPLES, lignes, problemes):
        fiche = exemples.setdefault(ident, {})
        problemes += [f"{EXEMPLES} : {ident} : champ {c} en double" for c in champs if c in fiche]
        fiche.update(champs)
    if len(exemples) != 5:
        problemes.append(f"{EXEMPLES} : {len(exemples)} exemple(s), 5 attendus")
    questions = {question(c) for c in taches.values()}
    categories = set()
    for ident, champs in exemples.items():
        if ident in taches:
            problemes.append(f"{EXEMPLES} : identifiant d'une des douze tâches : {ident}")
        if question(champs) in questions:
            problemes.append(f"{EXEMPLES} : {ident} : question d'une des douze tâches")
        controler_champs(EXEMPLES, ident, champs, CHAMPS_TACHE + CHAMPS_CORRIGE, problemes)
        categories.add(controler_corrige(EXEMPLES, ident, champs, passages, problemes))
    problemes += [f"{EXEMPLES} : aucun exemple de catégorie {c}"
                  for c in CATEGORIES if c not in categories]


def controler_verification(jeu, ids, octets):
    """verification.md : date, statut, empreintes des fichiers vérifiés, une ligne par tâche.

    Rend ses octets et son statut : « humain », ou « LLM » si seuls des modèles ont relu le jeu.
    """
    fiche = jeu / "verification.md"
    if not fiche.is_file():
        raise Refus(["verification.md absent : le jeu doit être vérifié avant scellement"])
    attestation = fiche.read_bytes()
    lignes = lire(fiche.name, attestation)
    dates = [m[1] for m in map(DATE.fullmatch, lignes) if m]
    try:
        valide = len(dates) == 1 and datetime.date.fromisoformat(dates[0]) <= datetime.date.today()
    except ValueError:
        valide = False
    vus = {m[1] for m in map(VERIFIEE.fullmatch, lignes) if m}
    problemes = [] if valide else [
        "verification.md : une seule date « Date : AAAA-MM-JJ », pas dans le futur"]
    statuts = [m[1] for m in map(STATUT.fullmatch, lignes) if m]
    if len(statuts) != 1 or statuts[0] not in STATUTS:
        problemes.append("verification.md : une seule ligne « Statut : humain » ou « Statut : LLM »")
    notees = [m.groups() for m in map(EMPREINTE.fullmatch, lignes) if m]
    for cle, nom in FICHIERS.items():
        valeurs = [valeur.lower() for fichier, valeur in notees if fichier == nom]
        if len(valeurs) != 1:
            problemes.append(f"verification.md : une seule ligne d'empreinte de {nom} attendue "
                             f"(« SHA-256 {nom} : … »)")
        elif valeurs[0] != empreinte(octets[cle]):
            problemes.append(f"{nom} modifié depuis la vérification (empreinte différente)")
    problemes += [f"verification.md : tâche non vérifiée : {i}" for i in ids if i not in vus]
    problemes += [f"verification.md : tâche inconnue : {i}" for i in sorted(vus - set(ids))]
    if problemes:
        raise Refus(problemes)
    return attestation, statuts[0]


def sceller(jeu, depot):
    manifeste = depot / SCELLEMENT
    if manifeste.exists():
        raise Refus([f"jeu déjà scellé ({manifeste}). Il n'est jamais réécrit."])
    octets, ids = controler(jeu, depot)
    attestation, statut = controler_verification(jeu, ids, octets)
    contenu = {"date": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds")}
    for cle, nom in FICHIERS.items():
        contenu[cle] = {"fichier": nom, "sha256": empreinte(octets[cle])}
    contenu["corpus"] = {"fichier": "manifeste.json",
                         "sha256": empreinte((depot / "manifeste.json").read_bytes())}
    contenu["extrait"] = {"fichier": "extrait.json", "sha256": empreinte(octets["extrait"])}
    contenu["verification"] = {"fichier": "verification.md", "sha256": empreinte(attestation)}
    contenu["statut"] = statut
    contenu["taches"] = ids
    manifeste.write_text(json.dumps(contenu, indent=1) + "\n", encoding="utf-8")
    print(f"scellé : {len(ids)} tâches, {manifeste}")
    afficher(contenu)


def afficher(scellement):
    for cle in ("questions", "corrige", "corpus", "extrait", "verification"):
        print(f"{scellement[cle]['fichier']} : SHA-256 {scellement[cle]['sha256']}")
    print(f"vérification : {scellement['statut']}")


def verifier(jeu, depot, exiger_humain):
    manifeste = depot / SCELLEMENT
    if not manifeste.is_file():
        sys.exit(f"erreur : aucun scellement ({manifeste})")
    scellement = json.loads(manifeste.read_text(encoding="utf-8"))
    problemes = []
    for cle, dossier in (("questions", jeu), ("corrige", jeu), ("corpus", depot),
                         ("extrait", depot), ("verification", jeu)):
        fichier = dossier / scellement[cle]["fichier"]
        if not fichier.is_file():
            problemes.append(f"absent : {fichier.name}")
        elif empreinte(fichier.read_bytes()) != scellement[cle]["sha256"]:
            problemes.append(f"modifié : {fichier.name}")
    if exiger_humain and scellement["statut"] != "humain":
        problemes.append(f"vérification humaine absente : jeu scellé avec le statut {scellement['statut']}")
    if not problemes:
        # Ce que les empreintes ne couvrent pas : les exemples de développement et le statut du scellement.
        octets, ids = controler(jeu, depot)
        if controler_verification(jeu, ids, octets)[1] != scellement["statut"]:
            problemes.append("statut du scellement différent de celui de verification.md")
    if problemes:
        sys.exit("\n".join(problemes))
    print(f"conformes au scellement du {scellement['date']}")
    afficher(scellement)


def main():
    options = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    options.add_argument("commande", choices=("controler", "sceller", "verifier"))
    options.add_argument("jeu", nargs="?", help="dossier du jeu de test (hors dépôt)")
    options.add_argument("--depot", type=Path, default=ICI,
                         help="dossier du scellement et du corpus (défaut : celui du script)")
    options.add_argument("--exiger-humain", action="store_true",
                         help="avec verifier : échoue si aucune personne n'a vérifié le jeu")
    args = options.parse_intermixed_args()  # parse_args de 3.9 refuse « --depot X jeu »
    if args.exiger_humain and args.commande != "verifier":
        options.error("--exiger-humain ne vaut que pour verifier")
    jeu = Path(args.jeu or os.environ.get("AI_ACT_UX_JEU")
               or dossier_donnees() / "jeu-de-test").expanduser().resolve()
    if not jeu.is_dir():
        raise Refus([f"dossier du jeu absent : {jeu}"])
    controler_emplacement(jeu)
    if args.commande == "controler":
        octets, ids = controler(jeu, args.depot)
        print(f"structure conforme : {len(ids)} tâches")
        for cle, nom in FICHIERS.items():  # à recopier dans verification.md
            print(f"SHA-256 {nom} : {empreinte(octets[cle])}")
    elif args.commande == "sceller":
        sceller(jeu, args.depot)
    else:
        verifier(jeu, args.depot, args.exiger_humain)


if __name__ == "__main__":
    try:
        main()
    except Refus as refus:
        sys.exit("\n".join(f"refusé : {p}" for p in refus.args[0]))
    except (OSError, ValueError, KeyError) as erreur:  # fichiers du dépôt et système
        sys.exit(f"erreur : {erreur}")
