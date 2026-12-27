#!/usr/bin/env python3
"""Vérifie la santé du wiki sourcé décrit dans AGENTS.md.

Appelé par scripts/lint-wiki.sh. Bibliothèque standard uniquement.

Une ligne par problème sur stdout, préfixée par sa catégorie :
  lien-mort          un [[lien]] de navigation ne résout vers aucune page
  orpheline          une page n'a aucun lien entrant (hors index et journal)
  hors-index         une page n'est pas listée dans index.md
  frontmatter        title, type, sources ou updated manque (ou type hors contrat, ou chemin de
                     sources à crochets ou accolades sans guillemets)
  source-sans-page   une conversion de raw/md/ n'a pas de page type: source (hors
                     sources exclues, copies et exports PDF listés dans inventaire.txt)
  source-disparue    une citation [[raw/md/...]], ou un chemin de sources: du frontmatter, pointe
                     vers une conversion absente (un chemin de sources: se lit à la lettre : un
                     fichier .md des conversions, extension écrite ou non)
  html-actif         une page contient du HTML que l'interface web exécuterait : <script>,
                     <iframe>, <object>, <embed>, attribut on…=, adresse javascript: ; le code
                     n'en est pas exempté (pour en parler, écrire « &lt; »)
  sections           une page type: source n'a pas les sections du gabarit, dans l'ordre
  lien-symbolique    lien symbolique sous le wiki, même cassé
  donnee-perso       adresse e-mail, téléphone, IBAN belge, numéro de registre national ou nom de
                     la liste locale (noms-connus.txt, sous les conversions) ; la valeur n'est
                     jamais réaffichée

--lot <préfixe> (répétable) limite source-sans-page et source-disparue aux conversions sous ces
dossiers ou fichiers de raw/md/ ; les autres contrôles restent sur tout le wiki.
--donnees-perso vérifie les données personnelles et refuse les liens symboliques sous le wiki.
Dans l'arbre extrait par les hooks git, seul wiki/ est soumis à ce refus ; d'un lien placé ailleurs, le
chemin et le texte de la cible sont vérifiés, pas le fichier visé.

Les liens se résolvent comme Quartz 5 en mode « chemin le plus court » : slugs
en minuscules, espaces remplacés par des tirets, un [[nom]] vaut pour n'importe
quelle page de ce nom (ou le dossier nom/index), un [[dossier/nom]] pour un
chemin qui finit par dossier/nom, avec priorité au dossier de la page liante.
Les parties #titre et |alias sont ignorées. Pour les liens, le contenu des blocs et
des segments de code est ignoré.
"""

from __future__ import annotations

import bisect
import datetime
import html
import json
import os
import re
import sys
import unicodedata
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))  # « python3 -I » ne l'ajoute pas
sys.dont_write_bytecode = True
from personnes import name_regex, read_known_names, strip_accents  # noqa: E402

USAGE = (
    "usage : scripts/lint-wiki.sh [--lot <préfixe>]… [--donnees-perso] "
    "[dossier_wiki] [dossier_conversions]"
)

# Les sections d'une page de synthèse : les titres « ## » de ce gabarit, seul endroit où les changer.
SOURCE_TEMPLATE = Path(__file__).resolve().parent / "templates" / "page-source.md"
HEADING_RE = re.compile(r"^## +(.+?)[ \t]*$", re.M)

# Liste locale, non versionnée, un nom complet par ligne ; alimentée par scripts/convert.sh.
KNOWN_NAMES = "noms-connus.txt"

# L'index et le journal n'ont ni frontmatter ni lien entrant, et l'index n'a pas
# à se lister lui-même : ils échappent aux règles de page. Leurs liens ne
# comptent pas non plus comme liens entrants, sinon toute page de l'index
# échapperait à la règle d'orphelin.
EXEMPT_SLUGS = {"index", "log"}

# Contrat de AGENTS.md, comparaison exacte.
ALLOWED_TYPES = {"projet", "acteur", "concept", "source", "synthese"}

# Préfixe des citations vers les sources converties, fixé par AGENTS.md :
# [[raw/md/chemin/fichier]]. Il désigne le dossier des conversions, quel que
# soit le chemin passé en argument (utile aux fixtures de test).
RAW_PREFIX = "raw/md"

DATE_RE = re.compile(r"^\d{4}-\d{2}-\d{2}$")

LINK_RE = re.compile(r"!?\[\[([^\[\]]+)\]\]")
FENCE_RE = re.compile(r"```.*?```", re.S)
CODESPAN_RE = re.compile(r"`[^`\n]*`")
FRONTMATTER_KEY_RE = re.compile(r"^([A-Za-z0-9_-]+)\s*:\s*(.*)$")
# L'interface web rend le HTML des pages tel quel, et une page reprend du texte de documents reçus.
# ponytail: liste de refus, pas un nettoyeur HTML ; elle couvre les voies usuelles d'exécution, pas
# toutes (une feuille de style distante, un <meta> de redirection passent). La vraie barrière serait
# de nettoyer le HTML au rendu, dans l'interface web.
ACTIVE_TAGS = {"script", "iframe", "object", "embed"}
ACTIVE_TAG_RE = re.compile(r"<\s*(?:%s)\b" % "|".join(sorted(ACTIVE_TAGS)), re.I)
# Lecture de secours : un attribut on… dans une balise que l'analyseur ne reconnaît pas.
EVENT_ATTRIBUTE_RE = re.compile(r"<[a-z][^<>]*[\s/\"']on[a-z]+\s*=", re.I)
# Un navigateur retire tabulations et fins de ligne d'une adresse ; Markdown retire, en tête de la
# ligne suivante, l'indentation d'une liste et les « > » de citation.
# Chaque caractère ne s'y lit que d'une façon : pas de retour arrière en cascade sur une page piégée.
URL_BREAK = r"[\t\r]*(?:\n[ \t\r\n>]*)?"
JAVASCRIPT_RE = re.compile(URL_BREAK.join("javascript") + URL_BREAK + ":", re.I)
# « \: » : Markdown retire la barre oblique devant un signe de ponctuation.
MARKDOWN_ESCAPE_RE = re.compile(r"\\([!-/:-@\[-`{-~])")


# --- lecture des fichiers -------------------------------------------------


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace").replace("\r\n", "\n")


def markdown_files(root: Path) -> list[Path]:
    """Les .md sous root, dossiers et fichiers cachés exclus, triés."""
    found = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = sorted(d for d in dirnames if not d.startswith("."))
        for name in filenames:
            if name.startswith(".") or not name.endswith(".md"):
                continue
            found.append(Path(dirpath, name))
    return sorted(found)


def slug_of(path: Path, root: Path) -> str:
    return path.relative_to(root).as_posix()[:-3]


def strip_code(text: str) -> str:
    return CODESPAN_RE.sub("", FENCE_RE.sub("", text))


TAG_START_RE = re.compile(r"<(?=[a-z])", re.I)
QUOTE_PREFIX_RE = re.compile(r"^(?:[ \t]*>)+[ \t]?", re.M)


HTML_SPACE = "\t\n\f\r "  # les seuls blancs d'une balise : une espace insécable n'en est pas un


def tag_at(text: str, start: int) -> tuple[str, list[str], int]:
    """(nom, noms des attributs, fin) de la balise ouvrante dont le « < » est à la position start.

    Découpage d'un navigateur (WHATWG), et non celui de html.parser, qui a changé d'une version de
    Python à l'autre : une valeur n'est entre guillemets que si le guillemet suit le « = » et des
    blancs, sinon elle s'arrête au premier blanc ; un « = » en tête d'attribut fait partie du nom.
    Une balise non fermée est lue jusqu'au bout du texte.
    """
    def upto(i: int, stops: str) -> int:
        while i < len(text) and text[i] not in stops:
            i += 1
        return i

    def past_spaces(i: int) -> int:
        while i < len(text) and text[i] in HTML_SPACE:
            i += 1
        return i

    i = upto(start + 1, HTML_SPACE + "/>")
    tag, names = text[start + 1:i].lower(), []
    while i < len(text) and text[i] != ">":
        if text[i] in HTML_SPACE + "/":
            i += 1
            continue
        end = upto(i + 1, HTML_SPACE + "/>=")
        names.append(text[i:end].lower())
        i = past_spaces(end)
        if text[i:i + 1] != "=":
            continue
        i = past_spaces(i + 1)
        if text[i:i + 1] in ("\"", "'"):
            i = upto(i + 1, text[i]) + 1
        else:
            i = upto(i, HTML_SPACE + ">")
    return tag, names, i


def line_finder(text: str):
    """Donne la ligne d'une position du texte. Les débuts de ligne sont relevés une fois : recompter
    les retours à la ligne devant chaque trouvaille bloquerait le lint sur un fichier qui en a des milliers."""
    starts = [i + 1 for i, char in enumerate(text) if char == "\n"]
    return lambda position: bisect.bisect_right(starts, position) + 1


def active_html(text: str) -> list[tuple[int, str]]:
    """(ligne, nature) de chaque HTML actif du texte.

    Le code n'est pas exempté : ce que ce script tiendrait pour un bloc ou un segment de code,
    l'interface web peut le rendre (accent grave échappé, bloc à l'intérieur d'un bloc HTML).
    """
    found: set[tuple[int, str]] = set()
    # Le texte est lu deux fois : tel quel, puis sans les « > » de citation en tête de ligne, que
    # Markdown retire avant de lire le HTML (une balise écrite sur plusieurs lignes d'une citation).
    for variant in (text, QUOTE_PREFIX_RE.sub("", text)):
        # Chaque « < » suivi d'une lettre est lu comme le début d'une balise, à neuf : ce qui
        # précède (commentaire ouvert, guillemet non fermé, <style> cité) ne peut pas la cacher.
        # Une balise se ferme en quelques caractères. Des « < » sans « > » font relire chaque fois
        # le texte jusqu'au bout : au-delà de ce budget de lecture, la page est refusée sans être
        # lue plus loin, plutôt que de bloquer le lint et les hooks.
        budget = 50 * len(variant) + 10_000
        line_of = line_finder(variant)
        for start in TAG_START_RE.finditer(variant):
            tag, attributes, end = tag_at(variant, start.start())
            if tag in ACTIVE_TAGS:
                found.add((line_of(start.start()), "balise active"))
            if any(name.startswith("on") for name in attributes):
                found.add((line_of(start.start()), "attribut on…"))
            budget -= end - start.start()
            if budget < 0:
                found.add((line_of(start.start()), "balises non fermées, trop nombreuses pour être lues"))
                break
        # Filet : une balise que la lecture ci-dessus découperait autrement.
        found |= {(line_of(m.start()), "balise active") for m in ACTIVE_TAG_RE.finditer(variant)}
        found |= {(line_of(m.start()), "attribut on…") for m in EVENT_ATTRIBUTE_RE.finditer(variant)}
        # Comme un navigateur la lirait : échappements Markdown retirés, entités décodées
        # (« javascript\: » et « java&#115;cript: » valent « javascript: »). Ligne par ligne : un
        # retour à la ligne écrit en entité (« &#10; ») devient un retour chariot, qu'un navigateur
        # retire de même d'une adresse, et les lignes signalées restent celles de la page.
        address = "\n".join(
            html.unescape(line).replace("\n", "\r")
            for line in MARKDOWN_ESCAPE_RE.sub(r"\1", variant).split("\n")
        )
        line_of = line_finder(address)
        found |= {(line_of(m.start()), "adresse javascript:") for m in JAVASCRIPT_RE.finditer(address)}
    return sorted(found)


# --- frontmatter ----------------------------------------------------------
#
# ponytail: parseur YAML maison, limité à ce que le contrat de page utilise :
# scalaires sur une ligne, listes à puces et listes en ligne (virgules entre
# guillemets acceptées). Ne gère ni les scalaires blocs (|, >), ni les maps
# imbriquées, ni les ancres/alias, ni les échappements exotiques. Le jour où une
# page en a besoin, remplacer ce parseur par un vrai YAML (PyYAML) : c'est le
# seul endroit à changer, parse_frontmatter garde la même sortie.


def parse_frontmatter(text: str) -> tuple[dict[str, object], str]:
    """Frontmatter YAML minimal : scalaires, listes en ligne et listes à puces."""
    lines = text.split("\n")
    if not lines or lines[0].strip() != "---":
        return {}, text
    end = None
    for index in range(1, len(lines)):
        if lines[index].strip() in ("---", "..."):
            end = index
            break
    if end is None:
        return {}, text

    meta: dict[str, object] = {}
    key = None
    for line in lines[1:end]:
        if not line.strip() or line.lstrip().startswith("#"):
            continue
        match = FRONTMATTER_KEY_RE.match(line)
        if match and not line[0].isspace():
            key = match.group(1)
            value = match.group(2).strip()
            meta[key] = [] if value == "" else unquote(value)
            continue
        if key is None:
            continue
        item = re.match(r"^\s*-\s+(.*)$", line)
        if item:
            if not isinstance(meta[key], list):
                meta[key] = []
            meta[key].append(unquote(item.group(1).strip()))
        elif isinstance(meta[key], str):
            meta[key] = f"{meta[key]} {line.strip()}".strip()
    return meta, "\n".join(lines[end + 1 :])


def unquote(value: str) -> str:
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        value = value[1:-1]
    return value.strip()


def unquoted_brackets(value: object) -> bool:
    """Un élément d'une liste en ligne qui contient [ ] { } sans guillemets : du YAML invalide pour Quartz."""
    text = str(value).strip()
    if isinstance(value, list) or not (text.startswith("[") and text.endswith("]")):
        return False
    return any(
        not item.strip().startswith(("\"", "'")) and any(c in item for c in "[]{}")
        for item in split_inline_list(text[1:-1], raw=True)
    )


def split_inline_list(text: str, raw: bool = False) -> list[str]:
    """Découpe le contenu d'une liste en ligne sur les virgules hors guillemets (raw : guillemets gardés)."""
    items: list[str] = []
    current: list[str] = []
    quote = ""
    escaped = False
    started = False  # l'élément en cours a déjà autre chose que des espaces
    for char in text:
        if escaped:
            current.append(char)
            escaped = False
        elif quote:
            current.append(char)
            if char == "\\":
                escaped = True
            elif char == quote:
                quote = ""
        elif char in "\"'" and not started:
            # Comme en YAML : un guillemet n'en est un qu'en tête d'élément (« l'annexe » n'en ouvre pas).
            quote = char
            current.append(char)
        elif char == ",":
            items.append("".join(current))
            current = []
            started = False
            continue
        else:
            current.append(char)
        started = started or not char.isspace()
    items.append("".join(current))
    return [item if raw else unquote(item) for item in items if item.strip()]


def list_value(meta: dict[str, object], key: str) -> list[str]:
    value = meta.get(key)
    if value is None:
        return []
    if isinstance(value, list):
        return [unquote(str(item)) for item in value]
    text = str(value).strip()
    if text in ("", "[]", "~", "null"):
        return []
    if text.startswith("[") and text.endswith("]"):
        return split_inline_list(text[1:-1])
    return [unquote(text)]


def scalar_value(meta: dict[str, object], key: str) -> str:
    value = meta.get(key)
    if value is None or isinstance(value, list):
        return ""
    return unquote(str(value))


# --- liens ----------------------------------------------------------------


def normalize_target(raw: str) -> str:
    """[[dossier/page#titre|alias]] -> dossier/page."""
    target = raw.strip()
    if target.startswith("![[") or target.startswith("[["):
        target = target[target.index("[[") + 2 :]
        if target.endswith("]]"):
            target = target[:-2]
    target = target.split("|", 1)[0].split("#", 1)[0].strip()
    target = target.replace("\\", "/")
    while target.startswith("./"):
        target = target[2:]
    target = target.lstrip("/")
    if target.lower().endswith(".md"):
        target = target[:-3]
    return target


def links(text: str) -> list[str]:
    return [match.group(1) for match in LINK_RE.finditer(strip_code(text))]


def quartz_slug(name: str) -> str:
    """Slug Quartz : minuscules, espaces remplacés par des tirets."""
    return name.strip().lower().replace(" ", "-")


def resolve_slug(
    target: str,
    slugs: list[str],
    norm: dict[str, str],
    from_slug: str,
) -> str | None:
    """Résolution « chemin le plus court » de Quartz 5 (_shortestMatch)."""
    name = quartz_slug(normalize_target(target))
    if name == "":
        return from_slug  # [[#titre]] : lien interne à la page

    if "/" in name:
        # Chemin : slug égal, suffixe de chemin, ou note de dossier dossier/index.
        folder_note = name + "/index"
        candidates = [
            slug
            for slug in slugs
            if norm[slug] == name
            or norm[slug].endswith("/" + name)
            or norm[slug] == folder_note
            or norm[slug].endswith("/" + folder_note)
        ]
    else:
        # Nom seul : dernière segment égal, sinon note de dossier nom/index.
        candidates = [slug for slug in slugs if norm[slug].rsplit("/", 1)[-1] == name]
        if not candidates:
            folder_note = name + "/index"
            candidates = [
                slug
                for slug in slugs
                if norm[slug] == folder_note or norm[slug].endswith("/" + folder_note)
            ]

    if not candidates:
        return None

    # Une égalité exacte gagne toujours.
    for slug in candidates:
        if norm[slug] == name:
            return slug

    # Sinon, priorité au dossier de la page liante, puis longueur, puis ordre.
    from_folder = from_slug.rsplit("/", 1)[0] if "/" in from_slug else ""

    def rank(slug: str) -> tuple[int, int, str]:
        local = 0 if from_folder and norm[slug].startswith(from_folder + "/") else 1
        return (local, len(norm[slug]), norm[slug])

    return min(candidates, key=rank)


# --- sources converties ---------------------------------------------------


def raw_relative(target: str) -> str | None:
    """Chemin relatif dans le dossier des conversions, ou None si ce n'est pas une citation."""
    name = normalize_target(target)
    if name == RAW_PREFIX:
        return ""
    if name.startswith(RAW_PREFIX + "/"):
        return name[len(RAW_PREFIX) + 1 :]
    return None


def conversion_key(reference: str) -> str:
    """Clé de conversion : chemin relatif dans raw/md, sans .md."""
    name = normalize_target(reference)
    relative = raw_relative(name)
    return relative if relative is not None else name


def conversion_exists(conversions: Path, relative: str) -> bool:
    if relative == "":
        return False
    base = conversions / relative
    return base.is_file() or base.with_name(base.name + ".md").is_file()


def declared_relative(declared: str) -> str:
    """Le chemin d'un élément de sources:, relatif au dossier des conversions."""
    prefix = RAW_PREFIX + "/"
    return declared[len(prefix):] if declared.startswith(prefix) else declared


def declared_exists(conversions: Path, relative: str) -> bool:
    """Un chemin de sources: se lit à la lettre, sans la souplesse d'un wikilink (« #titre », « |alias ») :
    un fichier .md des conversions, extension écrite ou non, sans sortir de leur dossier."""
    if not relative or relative.startswith("/") or ".." in relative.split("/"):
        return False
    candidates = [relative + ".md"]
    if relative.endswith(".md"):
        candidates.append(relative)
    return any((conversions / name).is_file() for name in candidates)


def ignored_sources(conversions: Path) -> set[str]:
    """Les sources que l'inventaire de la conversion dit exclues (.kbignore), en double ou exports PDF.

    Les lignes « exclu : », « copie : » et « export : » sont écrites par scripts/convert.sh : changer les deux ensemble.
    """
    inventory = conversions / "inventaire.txt"
    ignored = set()
    if inventory.is_file():
        for line in read(inventory).split("\n"):
            if line.startswith("exclu : "):
                ignored.add(line[len("exclu : ") :])
            elif line.startswith(("copie : ", "export : ")):
                ignored.add(line.split(" : ", 1)[1].rsplit("\t", 1)[0])
    return ignored


def is_ignored(path: Path, ignored: set[str]) -> bool:
    """Compare la ligne source: de la conversion, elle ou un zip qui la contient."""
    match = re.search(r'^source: (".*")$', read(path), re.M)
    if not ignored or not match:
        return False
    try:
        source = json.loads(match.group(1))
    except ValueError:
        return False
    parts = source.split("/")
    return source in ignored or any(
        part.lower().endswith(".zip") and "/".join(parts[: i + 1]) in ignored
        for i, part in enumerate(parts)
    )


def covered_by(covered: set[str], key: str) -> bool:
    """Une page peut citer la conversion par son chemin complet ou son nom seul."""
    if key in covered:
        return True
    return any(key.endswith("/" + reference) for reference in covered)


# --- données personnelles -------------------------------------------------

_SEP = r"[ \u00a0\u202f./-]?"
# « logo@2x.png » a la forme d'une adresse : son dernier segment est une extension de fichier.
FILE_EXTENSIONS = set("png jpg jpeg gif webp svg bmp tif tiff ico avif heic css js json pdf html docx xlsx pptx".split())
# Devant un numéro à 10 chiffres : un numéro d'entreprise (TVA, BCE, KBO), pas un téléphone.
COMPANY_BEFORE = re.compile(
    # « BE » en capitales seulement : « be » est un mot anglais et néerlandais.
    r"(?:(?<![^\W\d_])(?:BE|(?i:tva|btw|bce|kbo))|(?i:ondernemingsnummer|num[ée]ro d['’]entreprise))"
    r"(?:[\s:.()-]|(?i:n[°ºor]r?\.?))*$")
# Devant un « 00… » : une référence.
REFERENCE_BEFORE = re.compile(r"(?:(?<![^\W\d_])r[ée]f(?:[ée]rence)?|n[°º])[\s.:#-]*$", re.I)


def file_name(match: re.Match, before: str) -> bool:
    return match.group().rsplit(".", 1)[1].lower() in FILE_EXTENSIONS


def company_number(match: re.Match, before: str) -> bool:
    digits = re.sub(r"\D", "", match.group())
    return len(digits) == 10 and digits[0] == "0" and bool(COMPANY_BEFORE.search(before))


def reference(match: re.Match, before: str) -> bool:
    return bool(REFERENCE_BEFORE.search(before))


# (catégorie, motif, exception d'après la trouvaille et le début de sa ligne). Dans l'ordre : chaque
# motif est effacé avant le suivant, pour qu'un IBAN ne passe pas pour un numéro de téléphone.
# ponytail: formes écrites usuelles seulement (pas d'adresse « nom (at) domaine ») ; un numéro
# d'entreprise en 045 à 049 écrit sans « BE », « TVA », « BCE » ni « KBO » devant passe pour un mobile.
PERSONAL_PATTERNS = [
    # « {1,64} », la longueur maximale de ce qui précède « @ » : sans borne, un long mot sans « @ »
    # serait relu en entier depuis chacune de ses lettres. Pas de « (?<!…) » pour n'essayer qu'en tête
    # de mot : l'adresse collée à un nom de fichier (« logo@2x.png%20nom@… ») ne serait plus vue.
    ("adresse e-mail", re.compile(r"[\w.+%-]{1,64}@(?:[\w-]+\.)+[^\W\d_]{2,}(?![\w-]|\.\w)"), file_name),
    ("IBAN belge", re.compile(r"(?<![^\W_])BE[ \u00a0]?\d{2}(?:[ \u00a0.-]?\d{4}){3}(?!\d)", re.I), None),
    ("numéro de registre national",
     re.compile(r"(?<!\d)\d{2}\.\d{2}\.\d{2}-\d{3}\.\d{2}(?!\d)"), None),
    # International : « + », indicatif, au moins 8 chiffres en tout.
    ("numéro de téléphone",
     re.compile(r"(?<![\w+])\+[1-9](?:[ \u00a0\u202f./()-]{0,3}\d){7,13}(?!\d)"), None),
    # En « 00 » : indicatif puis au moins 8 chiffres, soit 9 ou plus après « 00 ».
    ("numéro de téléphone",
     re.compile(r"(?<![\w+])00[1-9](?:[ \u00a0\u202f./()-]{0,3}\d){8,13}(?!\d)"), reference),
    # Belgique : mobile 04xx, puis fixe à zone de 2 chiffres (02, 03, 04, 09) ou de 3.
    ("numéro de téléphone", re.compile(
        r"(?<![\w+])\(?(?:"
        rf"04[5-9]\d\)?{_SEP}(?:\d\d{_SEP}\d\d{_SEP}\d\d|\d{{3}}{_SEP}\d{{3}})"
        rf"|0[2349]\)?{_SEP}\d{{3}}{_SEP}\d\d{_SEP}\d\d"
        rf"|0[15-8]\d\)?{_SEP}\d\d{_SEP}\d\d{_SEP}\d\d"
        r")(?!\d)"), company_number),
]
# Sans ponctuation, un numéro de registre national ne se reconnaît qu'à sa clé de contrôle.
BARE_NRN_RE = re.compile(r"(?<!\d)(\d{2})[ .-]?(\d{2})[ .-]?(\d{2})[ .-]?(\d{3})[ .-]?(\d{2})(?!\d)")


def valid_nrn(match: re.Match) -> bool:
    year, month, day, serial, key = match.groups()
    if int(month) > 12 or int(day) > 31:  # 00 est admis : date de naissance inconnue
        return False
    number = year + month + day + serial
    # « 2 » devant pour les naissances à partir de 2000.
    return any(97 - int(n) % 97 == int(key) for n in (number, "2" + number))


# Ce qui se lit devant une trouvaille pour y reconnaître une exception (« TVA », « Réf. »).
BEFORE_LENGTH = 200


def name_patterns(conversions: Path) -> list[re.Pattern]:
    names, _ = read_known_names(conversions / KNOWN_NAMES)
    return [p for p in map(name_regex, names) if p]


def personal_data(text: str, names: list[re.Pattern]) -> list[tuple[int, str]]:
    """(ligne, catégorie) de chaque donnée personnelle du texte."""
    found = []
    # Effacer une trouvaille garde ses retours à la ligne : les lignes sont celles du texte.
    line_of = line_finder(text)

    rest = text
    for kind, pattern, ignored in PERSONAL_PATTERNS:
        def note(match: re.Match) -> str:
            """Relève la trouvaille, sauf exception, et l'efface pour les motifs suivants."""
            # Le début de sa ligne, borné : une exception se lit dans les mots juste devant.
            start = max(match.start() - BEFORE_LENGTH, 0)
            before = match.string[start : match.start()].rpartition("\n")[2]
            if not (ignored and ignored(match, before)):
                found.append((line_of(match.start()), kind))
            return re.sub(r"[^\n]", " ", match.group())

        rest = pattern.sub(note, rest)
    found += [
        (line_of(m.start()), "numéro de registre national")
        for m in BARE_NRN_RE.finditer(rest) if valid_nrn(m)
    ]
    folded = strip_accents(text)
    line_of = line_finder(folded)
    for pattern in names:
        found += [(line_of(m.start()), "nom connu") for m in pattern.finditer(folded)]
    return sorted(set(found))


MASKED = "[chemin masqué]"
MASKED_VALUE = "[valeur masquée]"


def shown(text: str, names: list[re.Pattern], masked: str = MASKED) -> str:
    """Le chemin, la cible ou la valeur à afficher : masqué s'il contient une donnée personnelle, que
    ce script ne réaffiche jamais, dans aucune catégorie."""
    return masked if personal_data(text, names) else text


IMAGE_MAGIC = (b"\x89PNG\r\n\x1a\n", b"\xff\xd8\xff", b"GIF87a", b"GIF89a")


def is_image(data: bytes) -> bool:
    """Une image, reconnue à sa signature : son extension ne prouve rien."""
    return data.startswith(IMAGE_MAGIC) or (data[:4] == b"RIFF" and data[8:12] == b"WEBP")


def decodings(data: bytes) -> list[str]:
    """Les lectures possibles du fichier : UTF-8, et, s'il a des octets nuls, UTF-8 sans eux, puis avec
    une espace à leur place (les retirer colle deux champs : « Appel+32… » n'a plus la forme d'un
    numéro), et UTF-16 dans les deux sens.

    ponytail: toutes sont cherchées, plutôt que de deviner le codage ; l'UTF-32 n'est pas lu.
    """
    texts = [data.replace(b"\0", b"").decode("utf-8", errors="replace")]
    if b"\0" in data:
        texts.append(data.replace(b"\0", b" ").decode("utf-8", errors="replace"))
        texts += [data.decode(codec, errors="replace").lstrip("\ufeff") for codec in ("utf-16-le", "utf-16-be")]
    return texts


def check_personal_data(
    wiki: Path, conversions: Path, names: list[re.Pattern] | None = None, *, git_tree: bool = False
) -> list[str]:
    """Tous les fichiers texte du dossier (le wiki, ou l'arbre extrait par les hooks), cachés compris, et
    leurs chemins."""
    if not (conversions / KNOWN_NAMES).is_file():
        print(f"note : pas de liste de noms connus ({MASKED}/{KNOWN_NAMES}), "
              "les noms complets ne sont pas cherchés", file=sys.stderr)
    if names is None:
        names = name_patterns(conversions)
    wiki_label = shown(str(wiki).rstrip("/"), names)
    problems = []
    for path in sorted(wiki.rglob("*")):
        relative = path.relative_to(wiki).as_posix()
        link = path.is_symlink()
        # Dans l'arbre des hooks, wiki/ lui-même compris, et sans égard à la casse, qu'un disque peut ignorer.
        if link and (not git_tree or relative.split("/")[0].casefold() == "wiki"):
            problems.append(f"lien-symbolique: {wiki_label}/{shown(relative, names)}")
            continue
        if not (link or path.is_file()):
            continue
        in_path = personal_data(relative, names)
        # Le chemin d'un fichier fautif n'est pas réaffiché non plus.
        label = f"{wiki_label}/{MASKED if in_path else relative}"
        problems += [f"donnee-perso: {label} ({kind} dans le chemin)" for _, kind in in_path]
        # Ce que git versionne d'un lien est le texte de sa cible, qui peut manquer ou être un dossier.
        data = os.fsencode(os.readlink(path)) if link else path.read_bytes()
        # ponytail: une image n'est pas lue (ni ses métadonnées, ni le texte qu'elle montre). Tout
        # autre fichier l'est : un octet nul glissé dans une page ne la sort plus du contrôle. Un
        # autre binaire peut donner une fausse alerte : elle se lève en le sortant du dépôt.
        if is_image(data):
            continue
        # Le texte brut en entier : frontmatter, blocs de code et chemins cités compris.
        found: set[tuple[int, str]] = set()
        for text in decodings(data):
            found |= set(personal_data(text.replace("\r\n", "\n"), names))
        problems += [f"donnee-perso: {label}:{line} ({kind})" for line, kind in sorted(found)]
    return problems


# --- sections et lots -----------------------------------------------------


def section_problem(text: str, expected: list[str]) -> str | None:
    headings = HEADING_RE.findall(FENCE_RE.sub("", text))
    missing = [title for title in expected if title not in headings]
    if missing:
        return f"section absente : {', '.join(missing)}"
    remaining = iter(headings)
    if not all(title in remaining for title in expected):
        return f"sections hors ordre, attendu : {', '.join(expected)}"
    return None


def lot_prefix(value: str) -> str:
    name = value.strip().rstrip("/")
    relative = raw_relative(name)
    return unicodedata.normalize("NFC", relative if relative is not None else name)


def in_lots(key: str, lots: list[str]) -> bool:
    """La conversion est un des lots (fichier) ou se trouve dessous (dossier). Sans lot : toutes."""
    if not lots:
        return True
    # Les noms synchronisés peuvent être en NFC ou en NFD.
    key = unicodedata.normalize("NFC", key)
    return any(key == lot or key.startswith(lot + "/") for lot in lots)


# --- vérification ---------------------------------------------------------


def check(wiki: Path, conversions: Path, lots: list[str]) -> list[str]:
    problems: list[str] = []
    names = name_patterns(conversions)
    wiki_label = shown(str(wiki).rstrip("/"), names)
    conversions_label = shown(str(conversions).rstrip("/"), names)

    def label(slug: str) -> str:
        return f"{wiki_label}/{shown(slug + '.md', names)}"

    # Les liens, même cassés, sont signalés par check_personal_data sans lire leur cible.
    pages = [page for page in markdown_files(wiki) if not page.is_symlink()]
    slugs = [slug_of(page, wiki) for page in pages]
    norm = {slug: quartz_slug(slug) for slug in slugs}

    texts: dict[str, str] = {}
    metas: dict[str, dict[str, object]] = {}
    for page, slug in zip(pages, slugs):
        text = read(page)
        texts[slug] = text
        metas[slug] = parse_frontmatter(text)[0]

    conversions_present = conversions.is_dir()
    conversion_keys: list[str] = []
    if conversions_present:
        conversion_keys = [slug_of(path, conversions) for path in markdown_files(conversions)]

    expected_sections = HEADING_RE.findall(read(SOURCE_TEMPLATE))

    # Liens de navigation et citations, page par page.
    inbound: dict[str, set[str]] = {slug: set() for slug in slugs}
    index_targets: set[str] = set()
    cited: dict[str, list[str]] = {}

    for slug in slugs:
        for raw in links(texts[slug]):
            if raw_relative(raw) is not None:
                cited.setdefault(slug, []).append(raw)
                continue
            resolved = resolve_slug(raw, slugs, norm, slug)
            if resolved is None:
                problems.append(f"lien-mort: {label(slug)} -> [[{shown(normalize_target(raw), names)}]]")
                continue
            if resolved and resolved != slug and slug not in EXEMPT_SLUGS:
                inbound[resolved].add(slug)
            if slug == "index" and resolved:
                index_targets.add(resolved)

    for slug in slugs:
        problems += [
            f"html-actif: {label(slug)}:{line} ({kind})" for line, kind in active_html(texts[slug])
        ]

    # Règles de page.
    for slug in slugs:
        if slug in EXEMPT_SLUGS:
            continue
        meta = metas[slug]
        page_label = label(slug)

        if not inbound[slug]:
            problems.append(f"orpheline: {page_label}")
        if slug not in index_targets:
            problems.append(f"hors-index: {page_label}")

        if scalar_value(meta, "type") == "source":
            wrong = section_problem(texts[slug], expected_sections)
            if wrong:
                problems.append(f"sections: {page_label} ({wrong})")

        missing = []
        page_type = scalar_value(meta, "type")
        if not page_type:
            missing.append("type")
        elif page_type not in ALLOWED_TYPES:
            problems.append(
                f"frontmatter: {page_label} (type hors contrat : {shown(page_type, names, MASKED_VALUE)})"
            )
        if not scalar_value(meta, "title"):
            missing.append("title")
        if "sources" not in meta:
            missing.append("sources")
        elif unquoted_brackets(meta["sources"]):
            problems.append(
                f"frontmatter: {page_label} (chemin de sources avec [ ou {{ sans guillemets doubles :"
                " il casse le YAML de l'interface web)"
            )
        updated = scalar_value(meta, "updated")
        if not updated:
            missing.append("updated")
        elif not valid_date(updated):
            problems.append(
                f"frontmatter: {page_label} (updated n'est pas une date AAAA-MM-JJ :"
                f" {shown(updated, names, MASKED_VALUE)})"
            )
        if missing:
            problems.append(
                f"frontmatter: {page_label} ({', '.join(missing)} manquant(s))"
            )

    # Une page type: source couvre les conversions qu'elle cite (frontmatter ou corps).
    covered: set[str] = set()
    for slug in slugs:
        if scalar_value(metas[slug], "type") != "source":
            continue
        references = list_value(metas[slug], "sources") + cited.get(slug, [])
        for reference in references:
            covered.add(conversion_key(reference))

    ignored = ignored_sources(conversions)
    for key in sorted(set(conversion_keys)):
        if in_lots(key, lots) and not covered_by(covered, key) and not is_ignored(conversions / f"{key}.md", ignored):
            problems.append(f"source-sans-page: {conversions_label}/{shown(key + '.md', names)}")

    # Citations, et chemins de sources: du frontmatter, vers une conversion absente.
    for slug in slugs:
        for raw in sorted(set(cited.get(slug, []))):
            relative = raw_relative(raw) or ""
            if not in_lots(relative, lots):
                continue
            if conversions_present and conversion_exists(conversions, relative):
                continue
            problems.append(f"source-disparue: {label(slug)} -> [[{shown(normalize_target(raw), names)}]]")
        for declared in sorted(set(list_value(metas[slug], "sources"))):
            relative = declared_relative(declared)
            if not in_lots(relative.removesuffix(".md"), lots):
                continue
            if conversions_present and declared_exists(conversions, relative):
                continue
            problems.append(f"source-disparue: {label(slug)} -> sources: {shown(declared, names)}")

    return sorted(set(problems + check_personal_data(wiki, conversions, names)))


def valid_date(value: str) -> bool:
    if not DATE_RE.match(value):
        return False
    try:
        datetime.date.fromisoformat(value)
    except ValueError:
        return False
    return True


def main(argv: list[str]) -> int:
    lots: list[str] = []
    positional: list[str] = []
    personal_only = False
    arguments = iter(argv[1:])
    for arg in arguments:
        if arg in ("-h", "--help"):
            print(USAGE)
            return 0
        if arg == "--donnees-perso":
            personal_only = True
        elif arg == "--lot" or arg.startswith("--lot="):
            value = arg[len("--lot="):] if "=" in arg else next(arguments, "")
            lots.append(lot_prefix(value))
        else:
            positional.append(arg)
    if len(positional) > 2 or "" in lots or (lots and personal_only):
        print(USAGE, file=sys.stderr)
        return 2

    wiki = Path(positional[0] if positional else "wiki")
    conversions = Path(positional[1] if len(positional) > 1 else "raw/md")

    if not wiki.is_dir():
        print(f"dossier wiki introuvable : {MASKED}", file=sys.stderr)
        print(USAGE, file=sys.stderr)
        return 2
    if not conversions.is_dir() and not personal_only:
        print(
            f"note : dossier des conversions absent ({MASKED}), "
            "aucune source convertie à vérifier",
            file=sys.stderr,
        )
    # Un lot mal écrit ne vérifierait rien et passerait pour sain.
    if lots:
        keys = [slug_of(path, conversions) for path in markdown_files(conversions)]
        for rank, lot in enumerate(lots, start=1):
            if not any(in_lots(key, [lot]) for key in keys):
                print(f"--lot n° {rank} : aucune conversion pour {MASKED}", file=sys.stderr)
                return 2

    if personal_only:
        # Les hooks appellent directement ce script avec « --donnees-perso . » à la racine
        # de l'arbre extrait. lint-wiki.sh résout « . » en chemin absolu avant l'appel.
        problems = check_personal_data(wiki, conversions, git_tree=wiki == Path("."))
    else:
        problems = check(wiki, conversions, lots)
    if problems:
        for problem in problems:
            print(problem)
        print(f"{len(problems)} problème(s) : le wiki n'est pas sain", file=sys.stderr)
        return 1

    pages = len(markdown_files(wiki))
    print(f"wiki sain : {pages} page(s) vérifiée(s), aucun problème", file=sys.stderr)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
