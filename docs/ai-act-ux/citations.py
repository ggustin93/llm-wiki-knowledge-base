"""Contrôle les citations du wiki d'une base contre l'extrait figé. Python 3.9+.

Échoue si une citation [[raw/md/article-6#art_6.par_3|Article 6(3)]] vise un identifiant ou un fichier
inconnu, ou si son libellé ne désigne pas ce passage. Signale sans échouer les passages qu'aucune page
ne cite et les paragraphes sans citation. Il ne dit pas si une phrase résume bien le passage cité.
Comme le lint, il ne réaffiche ni un libellé, ni un chemin qui contient une donnée personnelle, et ne lit
la cible d'aucun lien symbolique.
"""
import argparse
import re
import sys
from pathlib import Path

sys.path += [str(Path(__file__).resolve().parents[n] / d)  # absents avec python3 -I
             for n, d in ((0, ""), (0, "lecteur"), (2, "scripts"))]
from convertir import nom_fichier
from lint_wiki import name_patterns, shown
from references import dispositions
from serve import EXTRAIT, Extrait

CITATION = re.compile(r"\[\[raw/md/([^\]|#]*)(#[^\]|]*)?(?:\|([^\]]*))?\]\]")
FRONTMATTER = re.compile(r"\A---\n.*?\n---\n", re.DOTALL)
COMMENTAIRE = re.compile(r"<!--.*?-->", re.DOTALL)
# Un bloc : un élément de liste, ou des lignes qui se suivent.
BLOC = re.compile(r"^[ \t]*\S.*(?:\n(?![ \t]*(?:[-*] |\d+\. |#|>|$)).*)*", re.MULTILINE)
SANS_FAIT = re.compile(r"[ \t]*(?:#|>|(?:[-*] )?(?:\[\[[^\]]*\]\][ ,.;]*)+$|(?:[-*] )?None\.?$)")


def defaut(fichier, ancre, libelle, extrait, fichiers):
    """Ce qui ne va pas dans une citation, ou None. Sans ancre, elle vise l'unité entière."""
    unite = fichiers.get(fichier.removesuffix(".md") + ".md")
    if not unite:
        return "fichier inconnu"
    cible = unite if ancre is None else ancre[1:]
    if cible not in extrait.unite_de:
        return "identifiant inconnu"
    if extrait.unite_de[cible] != unite:
        return "mauvais fichier"
    # « Article 16, introductory wording » : le README nomme ainsi ce que le lecteur lit comme le premier alinéa.
    lues = dispositions((libelle or "").replace("introductory wording", "first subparagraph"),
                        extrait.unites, extrait.unite_de)
    if [cibles for _, _, cibles in lues] != [[cible]]:
        return f"libellé inattendu, attendu {extrait.libelles[cible]}"
    return None


def blanchir(m):
    """Efface sans décaler les lignes."""
    return re.sub(r"[^\n]", "", m[0])


def sans_citation(texte):
    """Les lignes des paragraphes et éléments de liste sans citation. Un titre, une note en « > », une
    phrase qui ouvre une liste ou une simple liste de liens n'en demandent pas."""
    corps = COMMENTAIRE.sub(blanchir, FRONTMATTER.sub(blanchir, texte))
    return [corps.count("\n", 0, m.start()) + 1 for m in BLOC.finditer(corps)
            if not (CITATION.search(m[0]) or SANS_FAIT.match(m[0]) or m[0].rstrip().endswith(":"))]


def fautives(nom, texte, extrait, fichiers):
    """Une ligne par citation fautive d'un fichier."""
    lignes = []
    for m in CITATION.finditer(texte):
        probleme = defaut(m[1], m[2], m[3], extrait, fichiers)
        if probleme:
            numero = texte.count("\n", 0, m.start()) + 1
            lignes.append(f"citation fautive : {nom}:{numero} : {probleme}")
    return lignes


def main():
    options = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    options.add_argument("base", type=Path, help="dossier de la base")
    options.add_argument("--extrait", type=Path, default=EXTRAIT, help="défaut : celui du dépôt")
    args = options.parse_args()
    extrait = Extrait(args.extrait)
    fichiers = {nom_fichier(u): u["id"] for u in extrait.unites.values()}
    noms_connus = name_patterns(args.base / "raw/md")
    glossaire = args.base / "GLOSSARY.md"
    chemins = {c.relative_to(args.base).as_posix(): c for c in sorted((args.base / "wiki").rglob("*.md"))}
    liens = [nom for nom, c in {**chemins, glossaire.name: glossaire}.items() if c.is_symlink()]
    if liens:
        sys.exit("\n".join(f"lien symbolique refusé : {shown(nom, noms_connus)}" for nom in liens))
    pages = {nom: c.read_text(encoding="utf-8") for nom, c in chemins.items()}
    if not pages:
        sys.exit(f"erreur : aucune page dans {args.base / 'wiki'}")

    fautes, nues, nombre = [], [], 0
    cites, cites_hors_sources = set(), set()
    for nom, texte in pages.items():
        affiche = shown(nom, noms_connus)
        fautes += fautives(affiche, texte, extrait, fichiers)
        citations = CITATION.findall(texte)
        nombre += len(citations)
        passages = {ancre[1:] for _, ancre, _ in citations} & set(extrait.passages)
        cites |= passages
        if not nom.startswith("wiki/sources/"):
            cites_hors_sources |= passages
        if nom not in ("wiki/index.md", "wiki/log.md"):
            nues += [f"paragraphe sans citation : {affiche}:{ligne}" for ligne in sans_citation(texte)]
    # Le glossaire est contrôlé, mais ce n'est pas une page : ses citations ne comptent pas.
    if glossaire.is_file():
        fautes += fautives(glossaire.name, glossaire.read_text(encoding="utf-8"), extrait, fichiers)

    print(f"{len(pages)} page(s), {nombre} citations, {len(cites)} passages cités sur {len(extrait.passages)}, "
          f"dont {len(cites_hors_sources)} hors de wiki/sources/")
    for ligne in nues + [f"passage non cité : {i}" for i in extrait.passages if i not in cites]:
        print(ligne)
    if fautes:
        sys.exit("\n".join(fautes))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as erreur:
        sys.exit(f"erreur : {erreur}")
