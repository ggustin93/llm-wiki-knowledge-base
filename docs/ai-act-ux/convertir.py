"""Convertit extrait.json en Markdown sous raw/md/ d'une base, un fichier par unité. Python 3.9+.

Tient lieu de conversion pour la base du pilote : rien d'autre n'écrit dans son dossier raw/.
Chaque passage garde son identifiant, que visent les citations : [[raw/md/article-6#art_6.par_3|Article 6(3)]].
"""
import argparse
import re
import sys
from pathlib import Path

sys.path += [str(Path(__file__).resolve().parent), str(Path(__file__).resolve().parent / "lecteur")]  # absents avec python3 -I
from extraire import ecarts, liste, note
from serve import EXTRAIT, Extrait

NATURES = {"art": "article", "anx": "annex"}
PASSAGE = re.compile(r"( *)- `([^`]+)` (.*?)( ⟦[^⟧]*⟧)?")


def nom_fichier(unite):
    """anx_III : annex-iii.md. L'identifiant, contrôlé par le lecteur, ne contient aucun chemin."""
    nature, numero = unite["id"].split("_", 1)
    return f"{NATURES[nature]}-{numero.lower()}.md"


def en_markdown(unite, extrait):
    marques = {}
    for p in unite["passages"]:
        if "modification" in p:
            marques.setdefault(p["modification"], []).append(f"`{p['id']}`")
    return "\n".join([
        "---", 'source: "docs/ai-act-ux/extrait.json"', f'unite: "{unite["id"]}"',
        f'celex: "{extrait.source["celex"]}"', f'url: "{unite["lien"]}"', "---",
        f"# {unite['numero']}: {unite['titre']}{note(unite)}", "",
        f"Regulation (EU) {extrait.acte}, consolidated version of {extrait.version}, [on EUR-Lex]({unite['lien']}). "
        "Only the text published in the Official Journal is authentic.",
        "Between ⟦ ⟧, outside the legal text: the cross-references that cannot be followed in the extract.",
        *(f"Marked ▼{marque} on EUR-Lex: {', '.join(idents)}." for marque, idents in marques.items()),
        "", *liste(unite)]) + "\n"


def lire(contenu, racine):
    """Les passages d'une conversion : identifiant → (parent d'après le retrait, texte, renvois hors extrait)."""
    lus, ancetres = {}, [racine]
    for ligne in contenu.splitlines():
        m = PASSAGE.fullmatch(ligne)
        if m:
            retrait, ident, texte, renvois = m.groups()
            niveau = len(retrait) // 2
            del ancetres[niveau + 1:]
            lus[ident] = (ancetres[-1], texte, renvois or "")
            ancetres.append(ident)
    return lus


def verifier(conversions, extrait):
    """Relit les fichiers et compare chaque passage à l'extrait, sans repasser par l'écriture."""
    attendus = {nom_fichier(u): u for u in extrait.unites.values()}
    presents = {p.name for p in conversions.glob("*.md")}
    problemes = [f"fichier inattendu : {nom}" for nom in sorted(presents - set(attendus))]
    for nom, unite in attendus.items():
        if nom not in presents:
            problemes.append(f"conversion absente : {nom}")
            continue
        contenu = (conversions / nom).read_bytes().decode("utf-8")
        lus = lire(contenu, unite["id"])
        voulus = {p["id"]: (p["parent"], " ".join(filter(None, [p.get("numero"), p["texte"]])), note(p))
                  for p in unite["passages"]}
        trouves = ecarts(lus, voulus)
        if not trouves and contenu != en_markdown(unite, extrait):
            trouves.append(f"{nom} : modifié hors des passages")
        problemes += trouves
    return problemes


def main():
    options = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    options.add_argument("base", type=Path, help="dossier de la base, créée par scripts/new-kb.sh")
    options.add_argument("--extrait", type=Path, default=EXTRAIT, help="défaut : celui du dépôt")
    options.add_argument("--verifier", action="store_true", help="contrôle les conversions sans les réécrire")
    args = options.parse_args()
    if not (args.base / "kb.env").is_file():
        sys.exit(f"erreur : {args.base} n'est pas une base (kb.env absent)")
    extrait = Extrait(args.extrait)
    conversions = args.base / "raw/md"
    if not args.verifier:
        conversions.mkdir(parents=True, exist_ok=True)
        for unite in extrait.unites.values():
            (conversions / nom_fichier(unite)).write_bytes(en_markdown(unite, extrait).encode("utf-8"))
    problemes = verifier(conversions, extrait)
    if problemes:
        sys.exit("\n".join(problemes))
    print(f"{len(extrait.unites)} unités, {len(extrait.passages)} passages, conformes à l'extrait")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as erreur:
        sys.exit(f"erreur : {erreur}")
