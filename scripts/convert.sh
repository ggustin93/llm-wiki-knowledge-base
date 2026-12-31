#!/usr/bin/env bash
# Convertit raw/originals/** en Markdown dans raw/md/** (même arborescence).
# Usage : convert.sh [<dossier source> <dossier destination>] ; par défaut ceux du repo.
# HTML local -> Crawl4AI. Sans arguments, raw/urls.txt (facultatif, hors des originaux) ajoute
# une page web publique par ligne. Avec deux dossiers, seule WEB_URLS peut désigner une liste.
# WEB_JS=1 : rendu Chromium des URL ; FORCE=1 : nouvelle collecte, sinon reprise de la copie locale.
# Saute un fichier dont l'original n'est pas plus récent que la conversion ; une sortie pdf, docx, pptx
# ou xlsx écrite par ce script sans JSON de docling à côté (anciens outils) est refaite. FORCE=1 refait tout.
# pdf/docx/pptx/xlsx -> docling (via uvx, rien d'installé) : Markdown, JSON à côté, images sous
# <destination>/media/<chemin>_images/ ; si docling échoue sur un fichier Office, repli sur pandoc.
# odt -> pandoc ; eml et bpmn -> python3 (stdlib) ; zip -> extrait sous <destination>/.zips/, puis converti.
# jpg/png -> copiés sous <destination>/media/.seules/. Les images sont ensuite triées par sort_images.py, et
# pages.py pose « <!-- page N --> » dans les conversions PDF et pptx.
# Le dossier source n'est jamais modifié (il peut être synchronisé avec la bibliothèque d'origine par OneDrive).
# Noms tirés des en-têtes des e-mails -> <destination>/noms-connus.txt (gardé d'un passage à l'autre).
# Un PDF ne passe par l'OCR que s'il manque de texte extractible. Un PDF de même dossier et de même nom
# qu'un docx, pptx ou xlsx est tenu pour son export : seul le document source est converti.
# Les sorties d'une source désormais exclue, disparue ou tenue pour un export sont retirées de la
# destination, sauf si elles sont plus de PURGE_MAX % (sources exclues ou disparues).
# Autres formats, fichiers exclus (.kbignore à la racine de la base), copies, exports et retraits
# -> <destination>/inventaire.txt.
# Variables : FORCE, OCR_LANG, MIN_PAGE_CHARS, MIN_PDF_CHARS, DOCLING_TIMEOUT, DOCLING_TIMEOUT_PAGE,
# DOCLING_TIMEOUT_MIN, PDF_FULL_PAGE, PURGE_MAX, KBIGNORE (voir ci-dessous).
set -euo pipefail
# -h, --help : l'en-tête de ce fichier, et rien d'autre.
case ${1:-} in -h | --help) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac
scripts=$(cd "$(dirname "$0")" && pwd)
kbignore=${KBIGNORE:-$scripts/../.kbignore}
# Langues d'OCR, propres à la base : OCR_LANG dans son kb.env (codes d'ocrmac, séparés par des
# virgules) ; une variable d'environnement, même vide, l'emporte. Vide : réglage par défaut de docling.
if [[ -z ${OCR_LANG+x} && -f $scripts/../kb.env ]]; then
  OCR_LANG=$(source "$scripts/../kb.env" && printf '%s' "${OCR_LANG:-}")
fi
ocr_lang=${OCR_LANG:-}
force=${FORCE:-}
urls=${WEB_URLS:-}
case $# in
  0) cd "$scripts/.."; src=raw/originals dst=raw/md
     if [[ -z $urls && ( -e raw/urls.txt || -L raw/urls.txt ) ]]; then urls=raw/urls.txt; fi ;;
  2) src=${1%/} dst=${2%/} ;;
  *) echo "usage : $0 [<source> <destination>]" >&2; exit 2 ;;
esac
[[ -d "$src" || ( -n $urls && $src == raw/originals && ! -e $src ) ]] || { echo "dossier source introuvable : $src" >&2; exit 2; }

# Sous ce nombre de caractères visibles, un PDF est considéré comme scanné.
# ponytail: seuil par fichier et non par page ; à ajuster si des scans avec en-têtes passent au travers.
min_pdf_chars=${MIN_PDF_CHARS:-200}
# L'OCR n'est lancé que si la couche texte du PDF donne, en moyenne, moins de caractères visibles par
# page. ponytail: une moyenne sur le fichier ; un PDF mixte (texte et pages scannées) n'est pas traité
# page par page : ses pages scannées restent sans texte, ou tout le fichier passe par l'OCR.
min_page_chars=${MIN_PAGE_CHARS:-100}
# ponytail: version épinglée, car sort_images.py dépend de pictures[].meta.classification.predictions et
# de l'étiquette de classe que docling écrit sous chaque image du Markdown. La monter demande de relancer
# les tests, partie « vrai docling » comprise.
docling_spec='docling[ocrmac]==2.155.0'
# Délai par appel à docling, en secondes : un fichier qui bloque est signalé, les autres passent. Il est
# noté sous <destination>/.delais/ et n'est plus retenté tant que sa date de modification ne change pas.
# Pour un PDF : DOCLING_TIMEOUT_PAGE par page, au moins DOCLING_TIMEOUT_MIN, au plus DOCLING_TIMEOUT.
# Office, et PDF dont les pages n'ont pas pu être comptées : DOCLING_TIMEOUT.
# ponytail: un gros PDF n'est pas découpé par paquets de pages : au-delà de DOCLING_TIMEOUT il est sauté
# en entier. Le minimum couvre aussi le téléchargement des modèles à la première conversion ; le
# monter si la connexion est lente (celui de docling est couvert par la mesure du PDF).
docling_timeout=${DOCLING_TIMEOUT:-1800}
timeout_page=${DOCLING_TIMEOUT_PAGE:-60}
timeout_min=${DOCLING_TIMEOUT_MIN:-180}
# PDF_FULL_PAGE=1 : un PDF presque sans texte repasse en OCR pleine page (--ocr-mode full_page).
# ponytail: désactivé par défaut, ce mode a bloqué à l'essai ; l'OCR par défaut lit déjà les zones en image.
pdf_full_page=${PDF_FULL_PAGE:-}
# Part (en %) des sources converties que la purge peut retirer sans qu'on l'autorise.
# ponytail: une part et non un nombre ; dans un petit corpus, supprimer une seule source la dépasse.
purge_max=${PURGE_MAX:-20}

# sources <dossier> : ses fichiers, hors fichiers et dossiers cachés et verrous Office (~$x.docx) de la synchro OneDrive.
sources() {
  find "$1" -mindepth 1 \( -name '.*' -o -name '~$*' \) -prune -o -type f -print0
}

# eml2md <fichier> <liste de noms connus> : objet, date et corps seulement. Les personnes des en-têtes
# deviennent « initiales (domaine) » ; dans l'objet et le corps, leurs noms complets deviennent des
# initiales (un prénom ou un nom seul : après une formule d'appel ou en signature), et les adresses et
# numéros sont masqués. Leurs noms complets s'ajoutent à la liste, que lint-wiki.sh lit.
eml2md() {
  python3 -I - "$1" "$2" "$scripts" <<'PY'
import email, re, subprocess, sys, unicodedata
from email import policy
from pathlib import Path

sys.path.insert(0, sys.argv[3])
sys.dont_write_bytecode = True
from personnes import fold_in_place, given_name_first, initials, name_key, read_known_names

with open(sys.argv[1], "rb") as f:
    msg = email.message_from_binary_file(f, policy=policy.default)

def scrub(text):
    text = re.sub(r"[^\s<>()\[\],;:\"']+@[^\s<>()\[\],;:\"']+", "[adresse]", text)
    return re.sub(r"(?<!\w)\+?\(?\d(?:[   ./()-]*\d){8,}(?!\w)", "[numéro]", text)

def display(a):
    # Nom affiché sans parenthèses, adresses ni suffixe « - Service » ou « via … ».
    # Un en-tête en UTF-8 brut, non encodé, arrive en « surrogates » : on le redécode.
    name = a.display_name.encode("utf-8", "surrogateescape").decode("utf-8", "replace")
    name = re.sub(r"\(.*?\)|\[.*?\]|<.*?>|\S+@\S+", " ", name)
    return re.split(r"\s(?:[-–|/]|via)\s", name)[0]

def person(a):
    name = display(a)  # sans nom affiché, la partie locale
    if not re.search(r"[^\W\d_]", name):
        name = " ".join(re.findall(r"[^\W\d_]+", a.username))
    return f"{initials(name)} ({a.domain.lower()})" if a.domain else initials(name)

# Une personne : au moins deux mots de nom, et une boîte à son nom. Au moindre doute, ce n'en est pas
# une : une organisation prise pour une personne mutile le texte et fait refuser chaque page qui la
# nomme. ponytail: listes de mots ; une organisation dont la boîte reprend un de ses mots, sans mot
# listé ni domaine à son nom, passe encore (l'exclure par une ligne « - Nom » dans la liste), et une
# personne à boîte en initiales seules n'est pas reconnue (l'ajouter à la main).
ROLES = set("""info infos contact noreply no-reply donotreply reply admin support helpdesk newsletter
notification notifications news mail mailbox office hello bonjour service services team equipe
secretariat secretariaat communication communications direction directie accueil onthaal reception
greffe compta comptabilite facturation invoice billing finance hr rh jobs recrutement presse press
sales marketing webmaster postmaster events event projet project""".split())
ORG_WORDS = ROLES | set("""cellule departement dienst afdeling cabinet asbl vzw sa srl sprl nv bv bvba
inc ltd gmbh group groupe consulting atelier agence agentschap administration administratie
association vereniging commune gemeente ville stad region gewest province provincie ministere
ministerie institut instituut universite universiteit ecole school bureau centre center centrum
college comite committee conseil raad fondation stichting societe company reseau network guichet
desk""".split())
PARTICLES = set("van von de den der des du da di le la les el al ten ter vander mr mme dr ir".split())
# Jamais remplacés seuls : un mois, en toutes lettres ou abrégé (FR, NL, EN).
MONTHS = set("""janvier fevrier mars avril mai juin juillet aout septembre octobre novembre decembre
janv fevr avr juil sept januari februari maart april mei juni juli augustus oktober januar january
february march may june july august september october november december jan feb fev mar mrt apr jun
jul aug sep oct okt nov dec""".split())
# Devant un prénom ou un nom seul : une formule d'appel, ou de fin sur la même ligne.
GREETING = (r"(?:bonjour|bonsoir|salut|coucou|hello|hi|hey|dear|chere?s?|beste|dag|hallo|geachte|"
            r"goede(?:morgen|middag|navond)|merci|thanks|thank you|bedankt|dank je(?: wel)?)")
CLOSING = (r"(?:bien a (?:vous|toi)|cordialement|bien cordialement|amicalement|salutations|a bientot|"
           r"(?:best |kind )?regards|best|cheers|(?:met )?(?:vriendelijke )?groet(?:en|jes)?|mvg)")
TITLE = r"(?:m\.|mr\.?|mme\.?|madame|monsieur|dr\.?|ir\.?|mevrouw|mevr\.?|meneer|de heer|mrs\.?|ms\.?)"

def plain(word):
    return fold_in_place(unicodedata.normalize("NFC", word))

def header_name(a):
    """Les mots du nom d'une personne, prénom d'abord ; vide si ce n'est pas sûrement une personne."""
    shown = display(a).strip(" '\"")
    boxes = [plain(part) for part in re.split(r"[._+-]+", a.username) if part]
    if re.search(r"[^\W\d_]", shown):
        words = given_name_first(shown).replace(",", " ").split()
    else:  # « prenom.nom@… »
        words = [w.title() for w in re.split(r"[._]", a.username)]
    words = [w.strip(".'\"") for w in words]
    if not 2 <= len(words) <= 5 or not all(re.fullmatch(r"[^\W\d_]+(?:['’.-][^\W\d_]+)*", w) for w in words):
        return []
    parts = [p for w in words for p in re.findall(r"[^\W\d_]+", plain(w)) if p not in PARTICLES]
    if any(p in ORG_WORDS for p in parts) or any(b in ROLES for b in [plain(a.username), *boxes]):
        return []
    # La boîte porte un des mots du nom (« prenom.n », « pnom ») ; des initiales seules ne prouvent rien.
    box = "".join(c for c in plain(a.username) if c.isalpha())
    if not any(len(p) >= 3 and p in box for p in parts):
        return []
    # Tout le nom dans le domaine : c'est une organisation.
    domain = "".join(c for c in plain(a.domain) if c.isalnum())
    if parts and all(p in domain for p in parts):
        return []
    return unicodedata.normalize("NFC", " ".join(words)).split()

_, excluded = read_known_names(Path(sys.argv[2]))
names = []
for header in ("from", "sender", "reply-to", "to", "cc", "bcc"):
    for h in msg.get_all(header, []):
        for a in h.addresses:
            name = header_name(a)
            if name and name not in names and name_key(" ".join(name)) not in excluded:
                names.append(name)

def pseudonymise(text):
    text = unicodedata.normalize("NFC", text)

    def bounded(pattern):
        return rf"(?<![^\W_])(?:{pattern})(?![^\W_])"

    def replaced(spans):
        out = text
        for start, end in reversed(spans):
            # Pas de point doublé en fin de phrase.
            out = out[:start] + initials(text[start:end]) + out[end + (text[end:end + 1] == "."):]
        return out

    # D'abord les noms complets, partout, dans tous les ordres (« Nom, Prénom »)…
    for words in names:
        parts = [re.escape(p) for w in words for p in plain(w).split("-")]
        for i in range(len(parts)):
            order = r"[\s,._-]{1,3}".join(parts[i:] + parts[:i])
            text = replaced([m.span() for m in re.finditer(bounded(order), fold_in_place(text))])

    # … puis un prénom ou un nom seul, uniquement après une formule d'appel ou en signature : ailleurs,
    # « Pierre » peut être un autre mot.
    singles = {p for words in names for w in words for p in [w, *w.split("-")]}
    singles = {plain(w) for w in singles if len(w) >= 3 and plain(w) not in PARTICLES | MONTHS}
    if not singles:
        return text
    one = "|".join(r"[\s-]".join(map(re.escape, w.split("-")))
                   for w in sorted(singles, key=len, reverse=True))
    folded = fold_in_place(text)
    # Entre la formule et le nom : titres, autres noms (ou leurs initiales) et leurs liaisons.
    listed = rf"(?:{TITLE}|(?:[a-z]\.)+|(?:{one})(?![^\W_])|et|en|and|&|,)"
    greeted = re.compile(rf"(?<![^\W_]){GREETING}(?![^\W_])(?:[ \t]*{listed})*[ \t]*$")
    closed = re.compile(rf"(?:^[ \t>*_–—-]*|(?<![^\W_]){CLOSING}[ \t]*[,.!:–—-]*[ \t]*)$")
    spans = []
    for m in re.finditer(bounded(one), folded):
        if not text[m.start()].isupper():
            continue
        line_start = folded.rfind("\n", 0, m.start()) + 1
        line_end = folded.find("\n", m.end())
        before = folded[line_start:m.start()]
        after = folded[m.end():None if line_end < 0 else line_end]
        signature = closed.search(before) and re.fullmatch(r"[ \t.,!*_\\]*", after)
        if greeted.search(before) or signature:
            spans.append(m.span())
    return replaced(spans)

def remember(listing):
    """Ajoute les noms complets à la liste locale, sans toucher aux lignes existantes ; les noms
    exclus par une ligne « - Nom » ont déjà été écartés."""
    known, _ = read_known_names(Path(listing))
    keys = {name_key(n) for n in known}
    new = []
    for words in names:
        name = " ".join(words)
        if name_key(name) not in keys:
            keys.add(name_key(name))
            new.append(name)
    if new:
        with open(listing, "a+", encoding="utf-8") as f:
            f.seek(0)
            current = f.read()
            if current and not current.endswith("\n"):
                f.write("\n")
            f.writelines(n + "\n" for n in new)

remember(sys.argv[2])
print("# " + pseudonymise(scrub(str(msg["subject"] or "(sans objet)"))))
print()
date = msg["date"]
if date is not None and date.datetime:
    print(f"- Date : {date.datetime:%Y-%m-%d %H:%M}")
for header, label in (("from", "De"), ("to", "À"), ("cc", "Cc")):
    people = [person(a) for h in msg.get_all(header, []) for a in h.addresses]
    if people:
        print(f"- {label} : {', '.join(people)}")
print()
# ponytail: dans le corps, seuls les noms tirés des en-têtes sont remplacés (pas ceux des messages
# cités ni des signatures de tiers), un prénom seul au fil du texte reste, et une longue référence
# chiffrée peut passer pour un numéro ; pièces jointes non extraites.
part = msg.get_body(preferencelist=("plain", "html"))
if part is not None:
    body = part.get_content()
    if part.get_content_subtype() == "html":
        body = subprocess.run(["pandoc", "--sandbox", "-f", "html", "-t", "plain"],
                              input=body, capture_output=True, text=True, check=True).stdout
    print(pseudonymise(scrub(body.replace("\r\n", "\n").strip())))
PY
}

# Modèle BPMN 2.0 -> participants, couloirs, éléments dans l'ordre du flux, puis flux.
bpmn2md() {
  python3 -I - "$1" <<'PY'
import re, sys
import xml.etree.ElementTree as ET

NS = "{http://www.omg.org/spec/BPMN/20100524/MODEL}"
KINDS = {
    "startEvent": "Événement de début", "endEvent": "Événement de fin",
    "intermediateCatchEvent": "Événement intermédiaire (réception)",
    "intermediateThrowEvent": "Événement intermédiaire (émission)", "boundaryEvent": "Événement de bordure",
    "task": "Tâche", "userTask": "Tâche utilisateur", "serviceTask": "Tâche de service",
    "manualTask": "Tâche manuelle", "scriptTask": "Tâche de script", "sendTask": "Tâche d'envoi",
    "receiveTask": "Tâche de réception", "businessRuleTask": "Tâche de règle métier",
    "subProcess": "Sous-processus", "adHocSubProcess": "Sous-processus ad hoc",
    "transaction": "Transaction", "callActivity": "Activité appelée",
    "exclusiveGateway": "Passerelle exclusive", "parallelGateway": "Passerelle parallèle",
    "inclusiveGateway": "Passerelle inclusive", "eventBasedGateway": "Passerelle événementielle",
    "complexGateway": "Passerelle complexe",
}

root = ET.parse(sys.argv[1]).getroot()

def kind(e):
    return e.tag.removeprefix(NS)

def clean(text):
    return " ".join((text or "").split())

names = {e.get("id"): clean(e.get("name")) for e in root.iter() if e.get("id")}

def label(i):
    return names.get(i) or i or "?"

processes = root.findall(NS + "process")
if not processes:
    sys.exit("aucun processus BPMN")
title = next((label(p.get("id")) for p in processes if p.get("name")), None)
title = title or next((n for n in (clean(p.get("name")) for p in root.iter(NS + "participant")) if n), "sans nom")
print(f"# Processus BPMN : {title}")

participants = list(root.iter(NS + "participant"))
if participants:
    print("\n## Participants\n")
    for p in participants:
        ref = p.get("processRef")
        print(f"- {label(p.get('id'))}" + (f" (processus : {label(ref)})" if ref else ""))
messages = list(root.iter(NS + "messageFlow"))
if messages:
    print("\n## Flux de messages\n")
    for m in messages:
        name = clean(m.get("name"))
        print(f"- {label(m.get('sourceRef'))} → {label(m.get('targetRef'))}" + (f" : {name}" if name else ""))

def section(container, heading):
    print(f"\n## {heading} : {label(container.get('id'))}")
    nodes = {e.get("id"): e for e in container if kind(e) in KINDS}
    flows = container.findall(NS + "sequenceFlow")

    lanes, lane_of = [], {}
    lane_set = container.find(NS + "laneSet")
    for lane in [] if lane_set is None else lane_set.iter(NS + "lane"):
        refs = [clean(r.text) for r in lane.findall(NS + "flowNodeRef")]
        lanes.append((label(lane.get("id")), refs))
        lane_of.update({r: label(lane.get("id")) for r in refs})  # le couloir le plus profond gagne
    if lanes:
        print("\n### Couloirs\n")
        for name, refs in lanes:
            print(f"- {name}" + (" : " + ", ".join(label(r) for r in refs) if refs else ""))

    # Ordre du flux : post-ordre inversé d'un parcours en profondeur (l'ordre du XML est arbitraire).
    after = {i: [] for i in nodes}
    for f in flows:
        if f.get("sourceRef") in nodes and f.get("targetRef") in nodes:
            after[f.get("sourceRef")].append(f.get("targetRef"))
    for i, e in nodes.items():
        if e.get("attachedToRef") in nodes:
            after[e.get("attachedToRef")].append(i)
    targeted = {t for targets in after.values() for t in targets}
    starts = sorted(nodes, key=lambda i: kind(nodes[i]) != "startEvent")
    seen, done = set(), []
    def walk(i):
        if i in seen:
            return
        seen.add(i)
        for t in reversed(after[i]):
            walk(t)
        done.append(i)
    # Tous les points d'entrée en un seul tri, pour qu'une jonction suive toutes ses branches.
    for r in reversed([i for i in starts if i not in targeted]):
        walk(r)
    order = done[::-1]
    for r in starts:  # boucles sans aucune entrée
        before = len(done)
        walk(r)
        order += done[before:][::-1]

    print("\n### Éléments (dans l'ordre du flux)\n")
    for n, i in enumerate(order, 1):
        e = nodes[i]
        triggers = [kind(c).removesuffix("EventDefinition") for c in e if kind(c).endswith("EventDefinition")]
        notes = [f"déclencheur : {', '.join(triggers)}"] if triggers else []
        if i in lane_of:
            notes.append(f"couloir : {lane_of[i]}")
        if e.get("attachedToRef"):
            notes.append(f"attaché à : {label(e.get('attachedToRef'))}")
        doc = clean(e.findtext(NS + "documentation"))
        print(f"{n}. [{KINDS[kind(e)]}] {label(i)}" + (f" ({' ; '.join(notes)})" if notes else "")
              + (f" : {doc}" if doc else ""))

    if flows:
        print("\n### Flux (dans l'ordre)\n")
        rank = {i: n for n, i in enumerate(order)}
        for f in sorted(flows, key=lambda f: rank.get(f.get("sourceRef"), len(rank))):
            note = clean(f.get("name")) or clean(f.findtext(NS + "conditionExpression"))
            print(f"- {label(f.get('sourceRef'))} → {label(f.get('targetRef'))}" + (f" [{note}]" if note else ""))

    texts = [clean(a.findtext(NS + "text")) for a in container.findall(NS + "textAnnotation")]
    if any(texts):
        print("\n### Annotations\n")
        print("\n".join(f"- {t}" for t in texts if t))

    for i in order:
        if kind(nodes[i]) in ("subProcess", "adHocSubProcess", "transaction"):
            section(nodes[i], "Sous-processus")

# ponytail: walk() est récursif ; un enchaînement de plusieurs milliers d'éléments peut dépasser cette
# limite ou la pile de Python. Si un tel modèle arrive, passer à un parcours en profondeur itératif.
sys.setrecursionlimit(10000)
for p in processes:
    section(p, "Processus")
PY
}

# limite <secondes> commande... : code 124 au-delà. uvx lance python comme processus enfant : il faut
# tuer tout le groupe, ce qu'un simple « alarm » ne fait pas.
limite() {
  python3 -I -c '
import os, signal, subprocess, sys
p = subprocess.Popen(sys.argv[2:], start_new_session=True, stdin=subprocess.DEVNULL)
try:
    sys.exit(p.wait(timeout=int(sys.argv[1])))
except subprocess.TimeoutExpired:
    sys.exit(124)
finally:
    if p.poll() is None:
        os.killpg(p.pid, signal.SIGKILL)
' "$@"
}

# docling_vers <fichier> <source citée> <extension> <dossier vide> [option...] : y écrit doc.md, doc.json et
# doc_artifacts/. Abandonne après $delai_max secondes, et pose alors delai=1.
# La copie sous un nom fixe et « --output . » donnent des liens d'images relatifs et prévisibles.
docling_vers() {
  local f=$1 source=$2 ext=$3 dir=$4 code=0
  shift 4
  cp "$f" "$dir/doc.$ext" || return 1
  (cd "$dir" && limite "$delai_max" uvx --quiet --from "$docling_spec" docling convert "doc.$ext" \
    --to md --to json --image-export-mode referenced --enrich-picture-classes "$@" --output . >docling.log 2>&1) || code=$?
  if ((code == 124)); then
    echo "docling : délai dépassé ($delai_max s) : $source" >&2
    delai=1
    return 1
  fi
  if ((code)) || [[ ! -f "$dir/doc.md" || ! -f "$dir/doc.json" ]]; then
    tail -n 3 "$dir/docling.log" >&2
    return 1
  fi
}

# Nombre de caractères visibles extraits (paragraphes et cellules), d'après le JSON de docling.
texte_extrait() {
  python3 -I -c '
import json, sys
doc = json.load(open(sys.argv[1], encoding="utf-8"))
texts = [t.get("text", "") for t in doc.get("texts", [])]
for table in doc.get("tables", []):
    texts += [c.get("text", "") for c in table.get("data", {}).get("table_cells", [])]
print(len("".join("".join(texts).split())))
' "$1"
}

# mesure_pdf <fichier> <dossier vide> : « <pages> <caractères visibles> » de la couche texte, lue avec
# pypdfium2, que docling installe : le nombre de pages et le besoin d'OCR se savent avant de le lancer.
mesure_pdf() {
  cp "$1" "$2/doc.pdf" || return 1
  (cd "$2" && limite "$docling_timeout" uvx --quiet --from "$docling_spec" python -I -c '
import sys, pypdfium2
pdf = pypdfium2.PdfDocument(sys.argv[1])
print(len(pdf), sum(len("".join(page.get_textpage().get_text_bounded().split())) for page in pdf))
' doc.pdf 2>docling.log)
}

# produire_pdf <fichier> <source citée> <dossier vide> : sans OCR si la couche texte suffit. Pose
# sans_ocr=1 quand l'OCR, nécessaire, a échoué ou dépassé le délai et que le second essai a réussi, et
# texte_vide=1 si ce second essai donne moins de $min_pdf_chars caractères.
produire_pdf() {
  local f=$1 source=$2 dir=$3 mesure pages="" besoin_ocr=1 chars
  local delai_max=$docling_timeout
  # ocrmac (Apple Vision) n'existe que sur macOS.
  # ponytail: ailleurs, moteur et langues d'OCR par défaut de docling, OCR_LANG est ignoré (les codes
  # diffèrent d'un moteur à l'autre) ; à régler si des scans arrivent sous Linux.
  local ocr=() premier=()
  if [[ $(uname -s) == Darwin ]]; then
    ocr=(--ocr-engine ocrmac)
    [[ -z $ocr_lang ]] || ocr+=(--ocr-lang "$ocr_lang")
  fi
  if mesure=$(mesure_pdf "$f" "$dir") && [[ $mesure =~ ^([1-9][0-9]*)\ ([0-9]+)$ ]]; then
    pages=${BASH_REMATCH[1]}
    ((BASH_REMATCH[2] < pages * min_page_chars)) || besoin_ocr=""
    delai_max=$((pages * timeout_page))
    ((delai_max >= timeout_min)) || delai_max=$timeout_min
    ((delai_max <= docling_timeout)) || delai_max=$docling_timeout
  else
    echo "couche texte non mesurée, conversion avec OCR : $source" >&2
  fi
  if [[ -n $besoin_ocr ]]; then premier=(${ocr[@]+"${ocr[@]}"}); else premier=(--no-ocr); fi
  if ! docling_vers "$f" "$source" pdf "$dir" ${premier[@]+"${premier[@]}"}; then
    # Sans OCR dès le départ : un second essai serait identique.
    [[ -n $besoin_ocr ]] || return 1
    echo "OCR abandonné, second essai sans OCR : $source" >&2
    rm -rf "$dir" && mkdir "$dir" || return 1
    docling_vers "$f" "$source" pdf "$dir" --no-ocr || return 1
    delai=""
    sans_ocr=1
  fi
  chars=$(texte_extrait "$dir/doc.json") || return 1
  # Pas de pleine page quand l'OCR vient d'échouer.
  if ((chars < min_pdf_chars)) && [[ $pdf_full_page == 1 && -z $sans_ocr ]]; then
    mkdir "$dir/pleine-page" || return 1
    if docling_vers "$f" "$source" pdf "$dir/pleine-page" ${ocr[@]+"${ocr[@]}"} --ocr-mode full_page; then
      rm -rf "$dir/doc_artifacts"
      mv "$dir/pleine-page"/doc* "$dir/" || return 1
      chars=$(texte_extrait "$dir/doc.json") || return 1
    fi
  fi
  if ((chars < min_pdf_chars)); then
    if [[ -n $sans_ocr ]]; then
      texte_vide=1
      echo "peu ou pas de texte extrait, faute d'OCR, à refaire : $source" >&2
    else
      echo "peu ou pas de texte extrait, même avec l'OCR (voir PDF_FULL_PAGE) : $source" >&2
    fi
  fi
}

# Le moteur web a son propre Python, uniquement en présence de HTML ou d'une liste explicite.
web() {
  CRAWL4AI_NO_CLOUD_NOTICE=1 uvx --quiet --python 3.12 --from crawl4ai==0.9.7 \
    --with 'aiohttp>=3.12' python -I "$scripts/web_sources.py" "$@"
}

# produire <fichier> <source citée> <extension> <dossier vide> : y écrit doc.md, et selon l'outil doc.json et
# doc_artifacts/. Pose repli=pandoc si pandoc a remplacé docling.
produire() {
  local f=$1 source=$2 ext=$3 dir=$4
  local delai_max=$docling_timeout
  case "$ext" in
    pdf)    produire_pdf "$f" "$source" "$dir" ;;
    docx|pptx|xlsx)
      if ! docling_vers "$f" "$source" "$ext" "$dir"; then
        echo "docling a échoué, repli sur pandoc : $source" >&2
        repli=pandoc
        rm -rf "$dir" && mkdir "$dir" && pandoc_vers "$f" "$dir"
      fi ;;
    odt)    pandoc_vers "$f" "$dir" ;;
    html|htm|xhtml) web html "$f" "$dir/doc.md" ;;
    md|txt) cat "$f" > "$dir/doc.md" ;;
    eml)    eml2md "$f" "$dst/noms-connus.txt" > "$dir/doc.md" ;;
    bpmn)   bpmn2md "$f" > "$dir/doc.md" ;;
  esac
}

pandoc_vers() { # pandoc_vers <fichier> <dossier>
  local f
  f=$(cd "$(dirname "$1")" && pwd)/${1##*/}
  # --sandbox : le document vient d'ailleurs ; pandoc ne lit alors que ce fichier, ni autre fichier
  # ni réseau. Les images du document sont toujours extraites.
  (cd "$2" && pandoc --sandbox "$f" -t gfm --wrap=none --extract-media=doc_artifacts -o doc.md </dev/null)
}

# L'ancienne conversion par pandoc seul rangeait les images sous media/<nom>/{media,Pictures}/. Les
# dossiers *_images qui s'y trouvent appartiennent à d'autres documents (dossier source <nom>/).
retirer_anciennes_images() {
  local sub
  for sub in "$1/media" "$1/Pictures"; do
    [[ -d $sub ]] || continue
    find "$sub" -type d -name '*_images' -prune -o -type f -exec rm -f {} + || return 1
    find "$sub" -depth -type d -empty -exec rmdir {} \; || return 1
  done
  rmdir "$1" 2>/dev/null || true
}

# ranger <dossier> <nom sans extension> : place les images sous media/<nom>_images/ et le JSON à côté
# du Markdown, et réécrit leurs chemins, relatifs à ce dernier.
ranger() {
  local images="$dst/media/$2_images"
  python3 -I - "$1" "$2" <<'PY' || return 1
import json, os, sys, urllib.parse
work, stem = sys.argv[1:]
old, new = "doc_artifacts/", "../" * stem.count("/") + f"media/{stem}_images/"
md_path, json_path = os.path.join(work, "doc.md"), os.path.join(work, "doc.json")
with open(md_path, encoding="utf-8") as f:
    text = f.read()
for before in ("](", 'src="'):
    text = text.replace(before + old, before + urllib.parse.quote(new))
with open(md_path, "w", encoding="utf-8") as f:
    f.write(text)

def relink(node):
    if isinstance(node, dict):
        return {k: new + v[len(old):] if k == "uri" and isinstance(v, str) and v.startswith(old) else relink(v)
                for k, v in node.items()}
    return [relink(v) for v in node] if isinstance(node, list) else node

if os.path.exists(json_path):
    with open(json_path, encoding="utf-8") as f:
        doc = relink(json.load(f))
    with open(json_path, "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False)
PY
  rm -rf "$images" "$dst/$2.json" || return 1
  retirer_anciennes_images "$dst/media/$2" || return 1
  if [[ -d "$1/doc_artifacts" ]]; then
    mkdir -p "$(dirname "$images")" && mv "$1/doc_artifacts" "$images" || return 1
  fi
  if [[ -f "$1/doc.json" ]]; then mv "$1/doc.json" "$dst/$2.json" || return 1; fi
}

status=0

# extract_zip <zip> <dossier cible>. En Python et non avec unzip : unzip échoue sur les zips de
# OneDrive, dont les noms sont en UTF-8 sans le drapeau qui le dit. zipfile assainit les chemins
# (ni chemin absolu, ni « .. »), et les métadonnées de macOS (__MACOSX/) ne sont pas extraites.
extract_zip() {
  local tmp
  mkdir -p "$dst/.zips"
  # Extraction dans un dossier temporaire puis renommage : un échec ne laisse pas un zip « déjà extrait ».
  tmp=$(mktemp -d "$dst/.zips/.extraction.XXXXXX")
  if python3 -I - "$1" "$tmp" <<'PY'
import os, sys, time, zipfile

try:
    with zipfile.ZipFile(sys.argv[1]) as archive:
        for entry in archive.infolist():
            name = entry.filename
            if not entry.flag_bits & 0x800:
                # Sans drapeau UTF-8, zipfile a décodé le nom en cp437 : on retrouve les octets.
                try:
                    name = name.encode("cp437").decode("utf-8")
                except (UnicodeEncodeError, UnicodeDecodeError):
                    pass  # un vrai nom cp437 : on le garde tel que décodé
            if name.startswith("__MACOSX/"):
                continue
            entry.filename = name
            path = archive.extract(entry, sys.argv[2])
            if not entry.is_dir():
                stamp = time.mktime(entry.date_time + (0, 0, -1))
                os.utime(path, (stamp, stamp))
except (zipfile.BadZipFile, OSError, RuntimeError, ValueError) as error:
    sys.exit(f"zip illisible : {error}")
PY
  then
    mkdir -p "$(dirname "$2")"
    mv "$tmp" "$2"
  else
    rm -rf "$tmp"
    return 1
  fi
}

extension() { # extension <chemin> : en minuscules, vide si le nom n'a pas de point
  local name=${1##*/}
  [[ "$name" == *.* ]] || return 0
  echo "${name##*.}" | tr '[:upper:]' '[:lower:]'
}

# sans_texte <sortie> : un PDF converti sans OCR faute de mieux, au texte quasi vide.
sans_texte() {
  [[ -f $1 && $(sed -n 4,5p "$1") == $'ocr: non\ntexte: quasi vide' ]]
}

# signaler_sans_texte <extension> <source citée> : dans l'inventaire, d'après la sortie en place.
signaler_sans_texte() {
  [[ $1 != pdf ]] || ! sans_texte "$dst/$sortie" \
    || printf 'attention : %s (sans OCR, texte quasi vide)\n' "$2" >> "$inventory"
}

# poser_sortie <fichier> <source citée> <chemin miroir> <extension> : pose les variables $sortie (chemin
# de la sortie, relatif à la destination), $presente (le fichier qui en tient lieu s'il existe déjà),
# et pour un document $stem (sortie sans .md) et $line (sa ligne source:). Réussit si elle est à jour.
poser_sortie() {
  local f=$1 source=$2 mirror=$3 ext=$4 owner candidate
  case "$ext" in
    jpg|jpeg|png)
      sortie="media/.seules/$source"
      presente="$dst/$sortie"
      # Après le tri, l'image a pu passer en WebP, être écartée, ou les deux.
      for candidate in "$sortie.webp" "$sortie" "media/.seules/_rejected/$source" "media/.seules/_rejected/$source.webp"; do
        [[ -f "$dst/$candidate" ]] || continue
        presente="$dst/$candidate"
        [[ $candidate != "$sortie.webp" ]] || sortie=$candidate
        break
      done ;;
    *)
      # La ligne source:, échappée pour rester du YAML valide ; relue telle quelle, sans la décoder.
      line="source: \"$(printf '%s' "$source" | sed 's/[\\"]/\\&/g')\""
      stem=${mirror%.*}
      # Deux sources pour x.md (x.docx et x.pdf, ou dossier x/ et x.zip) : la seconde devient x.<ext>.md.
      # Une sortie x.<ext>.md de cette source garde son nom, même quand x.md s'est libéré.
      if [[ -f "$dst/$mirror.md" && $(sed -n 2p "$dst/$mirror.md") == "$line" ]]; then
        stem=$mirror
      elif [[ -f "$dst/$stem.md" ]]; then
        owner=$(sed -n 2p "$dst/$stem.md")
        # Une sortie réécrite à la main (docling) n'a plus de ligne source: et reste celle de ce fichier.
        if [[ "$owner" == "source: "* && "$owner" != "$line" ]]; then stem=$mirror; fi
      fi
      sortie="$stem.md"
      presente="$dst/$sortie" ;;
  esac
  # « pas plus récent » plutôt que -nt inversé : bash 3.2 compare à la seconde près.
  [[ -f "$presente" && ! "$f" -nt "$presente" ]] || return 1
  # Un repli sans OCR resté quasi vide n'est jamais à jour : il est retenté (sauf marque de délai).
  [[ $ext != pdf ]] || ! sans_texte "$presente" || return 1
  case "$ext" in
    pdf|docx|pptx|xlsx)
      # Écrite par ce script, sans JSON ni repli noté : elle vient des anciens outils.
      [[ -f "$dst/$stem.json" || $(sed -n 2p "$presente") != "$line" ]] \
        || sed -n 4p "$presente" | grep -qx 'repli: pandoc' ;;
  esac
}

# convert_file <fichier> <source citée> <extension> : écrit la sortie posée par poser_sortie.
# Pose delai=1 si docling a dépassé le délai, que la conversion réussisse (repli) ou non.
convert_file() {
  local f=$1 source=$2 ext=$3 stage="$work/stage" body repli="" sans_ocr="" texte_vide=""
  delai=""
  case "$ext" in
    jpg|jpeg|png)
      sortie="media/.seules/$source"
      rm -f "$dst/$sortie.webp" "$dst/media/.seules/_rejected/$source" "$dst/media/.seules/_rejected/$source.webp"
      mkdir -p "$(dirname "$dst/$sortie")"
      cp "$f" "$dst/$sortie" || { echo "échec de copie : $source" >&2; status=1; return 1; } ;;
    *)
      rm -rf "$stage"
      mkdir -p "$stage" "$(dirname "$dst/$sortie")"
      # Un document illisible ne bloque pas les autres ; il sera retenté au prochain passage.
      if ! { produire "$f" "$source" "$ext" "$stage" && ranger "$stage" "$stem"; }; then
        case "$ext" in html|htm|xhtml) echo "attention : web, échec de conversion : $source" >> "$inventory" ;; esac
        echo "échec de conversion : $source" >&2
        status=1
        return 1
      fi
      body=$(cat "$stage/doc.md")
      {
        printf -- '---\n%s\nconverted: %s\n' "$line" "$(date +%F)"
        [[ -z $repli ]] || printf 'repli: %s\n' "$repli"
        [[ -z $sans_ocr ]] || printf 'ocr: non\n'
        [[ -z $texte_vide ]] || printf 'texte: quasi vide\n'
        printf -- '---\n\n%s\n' "$body"
      } > "$dst/$sortie" ;;
  esac
  echo "converti : $source"
}

# noter_delai <fichier> <source citée> : la marque porte la date de modification de l'original.
noter_delai() {
  mkdir -p "$(dirname "$dst/.delais/$2")" && touch -r "$1" "$dst/.delais/$2"
  printf 'délai : %s\n' "$2" >> "$inventory"
}

# Les motifs de .kbignore (globs relatifs au dossier source) réunis en une expression régulière.
# * et ? ne traversent pas les « / », ** oui ; un motif terminé par « / » vaut pour tout le dossier.
# exclusions <fichier des avertissements> : échoue sur un motif commençant par « / ».
exclusions() {
  [[ -f "$kbignore" ]] || return 0
  python3 -I - "$kbignore" "$1" <<'PY'
import re, sys, unicodedata
parts, warnings = [], []
for line in open(sys.argv[1], encoding="utf-8-sig"):
    written = pattern = line.strip()
    if not pattern or pattern.startswith("#"):
        continue
    if pattern.startswith("/"):
        sys.exit(f".kbignore : le motif « {written} » commence par « / ». Les motifs sont déjà relatifs "
                 "au dossier des sources : retirer ce « / ».")
    if pattern.endswith("/"):
        pattern += "**"
    forms = []
    # Les noms synchronisés peuvent être en NFC ou en NFD : les deux formes sont reconnues.
    for form in sorted({unicodedata.normalize(f, pattern) for f in ("NFC", "NFD")}):
        out = ""
        for token in re.split(r"(\*\*/|\*\*|\*|\?|\[[^\]]+\])", form):
            if token in ("**/", "**", "*", "?"):
                out += {"**/": "(.*/)?", "**": ".*", "*": "[^/]*", "?": "[^/]"}[token]
            elif len(token) > 2 and token[0] == "[" and token[-1] == "]":
                out += "[^" + token[2:] if token[1] == "!" else token
            else:
                out += re.sub(r"([.^$+(){}|\[\]\\*?])", r"\\\1", token)
        forms.append(out)
    # « **/ » vaut « **/** » : les deux attrapent aussi un fichier à la racine.
    probes = ("a", "b c.pdf", "d/e f/g.docx")
    if all(re.fullmatch("|".join(forms), probe) for probe in probes):
        warnings.append(f"attention : le motif « {written} » de .kbignore exclut tous les fichiers")
    parts += forms
with open(sys.argv[2], "w", encoding="utf-8") as f:
    f.writelines(w + "\n" for w in warnings)
if parts:
    print("^(" + "|".join(parts) + ")$")
PY
}

# collect_tree <dossier> <préfixe source> <préfixe miroir> <préfixe d'extraction>
# Un zip est extrait une seule fois dans .zips/<son chemin>, puis parcouru à son tour ; pour un zip
# contenu dans a.zip, ce chemin est a.zip!/…, hors du dossier où a.zip est lui-même extrait.
# ponytail: un zip mis à jour n'est pas réextrait ; supprimer son dossier sous .zips pour forcer.
collect_tree() {
  local root=$1 from=$2 to=$3 key=$4 f rel dir
  while IFS= read -r -d '' f; do
    rel=${f#"$root"/}
    if [[ -n $exclus && "$from$rel" =~ $exclus ]]; then
      # Format relu par ignored_sources() de lint_wiki.py : changer les deux ensemble.
      echo "exclu : $from$rel" >> "$inventory"
      exclus_n=$((exclus_n + 1))
      continue
    fi
    case "$rel" in
      *.[zZ][iI][pP])
        printf '%s\0' "$key$rel" >> "$work/zips"
        dir="$dst/.zips/$key$rel"
        if [[ ! -d "$dir" ]]; then
          if ! extract_zip "$f" "$dir"; then
            echo "échec d'extraction : $from$rel" >&2
            # Son contenu est inconnu : rien de ce qui en vient n'est retiré.
            printf '%s\0' "$from$rel/" >> "$work/illisibles"
            status=1
            continue
          fi
          echo "extrait : $from$rel"
        fi
        collect_tree "$dir" "$from$rel/" "$to${rel%.*}/" "$key$rel!/" ;;
      *) printf '%s\0%s\0%s\0' "$f" "$from$rel" "$to$rel" >> "$work/fichiers" ;;
    esac
  done < <(sources "$root" | LC_ALL=C sort -z || : > "$work/parcours-incomplet")
}

# Retire de la destination ce qui vient d'une source désormais exclue, disparue ou tenue pour un export
# PDF : Markdown, JSON de docling, images, image seule, et, pour les deux premiers cas, extraction de zip
# et marque de délai. Une sortie est reconnue à l'en-tête que ce script écrit (ligne source:) ; le reste,
# et tout ce qui est hors de la destination, n'est pas touché. Rien n'est retiré si le parcours des sources
# a échoué ou ne retient aucun fichier. Les sources exclues ou disparues restent aussi en place si aucune
# des sources converties n'est retrouvée (mauvais dossier) ou si elles dépassent $purge_max %.
# Chaque « retiré : » est écrit avant son retrait : une purge interrompue en laisse la trace.
# ponytail: une sortie réécrite à la main, sans ligne source:, reste.
# retirer_orphelines [copies] : avec la liste des copies relevées par convert_all (source et sortie
# convertie, séparées par NUL), ne retire que leurs anciennes sorties.
retirer_orphelines() {
  # Une base de pages web peut ne contenir aucun fichier local.
  if [[ -n $urls && ! -s $work/fichiers && ! -e $work/parcours-incomplet && $exclus_n == 0 ]] \
    && [[ -z $(find "$dst" -name '*.md' ! -path "$dst/web/page-*.md" -print -quit) ]]; then
    return 0
  fi
  if [[ -e $work/parcours-incomplet || ! -s $work/fichiers ]]; then
    echo "attention : purge suspendue, aucune conversion retirée : sources illisibles ou aucune source retenue" \
      | tee -a "$inventory" >&2
    return 0
  fi
  python3 -I - "$src" "$dst" "$work" "$purge_max" "$scripts" "$@" >> "$inventory" <<'PY'
import json, os, re, shutil, sys
from pathlib import Path

src, dst, work = (Path(a) for a in sys.argv[1:4])
purge_max = int(sys.argv[4])
sys.path.insert(0, sys.argv[5])
sys.dont_write_bytecode = True
from listes import nfc, read_nul

root, originals = dst.resolve(), src.resolve()
IMAGE = (".jpg", ".jpeg", ".png")

# La liste des sources retenues : cinq champs par fichier, le 2e est sa source, le 5e ce qu'il exporte.
fields = read_nul(work / "liste")
present = {nfc(source): export_of for source, export_of in zip(fields[1::5], fields[4::5])}
unreadable = tuple(map(nfc, read_nul(work / "illisibles")))
zips = {nfc(z) for z in read_nul(work / "zips")}

def gone(source):
    return nfc(source) not in present and not nfc(source).startswith(unreadable or ("\0",))

def delete(path):
    """Un fichier ou un dossier, seulement s'il est bien sous la destination et hors des sources."""
    real = path.parent.resolve() / path.name
    if not real.is_relative_to(root) or real.is_relative_to(originals) or originals.is_relative_to(real):
        return
    if path.is_dir() and not path.is_symlink():
        shutil.rmtree(path)
    else:
        path.unlink(missing_ok=True)

def prune(folder):
    """Supprime les dossiers devenus vides, en remontant jusqu'à la destination."""
    while folder != dst and folder.is_dir() and not any(folder.iterdir()):
        folder.rmdir()
        folder = folder.parent

def delete_images(folder):
    """Les images d'un document ; un *_images en dessous appartient à un document d'un autre dossier."""
    if not folder.is_dir() or folder.is_symlink():
        return
    for child in list(folder.iterdir()):
        if child.is_dir() and not child.is_symlink():
            if not child.name.endswith("_images"):
                delete_images(child)
        else:
            delete(child)
    prune(folder)

def delete_output(path):
    """Une image seule, ou un Markdown avec son JSON et ses images."""
    delete(path)
    if path.suffix == ".md":
        stem = path.relative_to(dst).as_posix()[:-3]
        delete(dst / f"{stem}.json")
        delete_images(dst / "media" / f"{stem}_images")
    prune(path.parent)

def report(line):
    """Dans l'inventaire (stdout) et sur stderr, sans attendre la fin."""
    for out in (sys.stdout, sys.stderr):
        print(line, file=out, flush=True)

outputs = {}  # source citée -> ses sorties

# Les conversions.
for dirpath, dirnames, filenames in os.walk(dst):
    dirnames[:] = sorted(d for d in dirnames if not d.startswith("."))
    for name in sorted(filenames):
        if name.startswith(".") or not name.endswith(".md"):
            continue
        markdown = Path(dirpath, name)
        with open(markdown, encoding="utf-8", errors="replace") as f:
            head = [f.readline().rstrip("\n") for _ in range(3)]
        if not (head[0] == "---" and head[1].startswith('source: "') and head[2].startswith("converted: ")):
            continue
        try:
            source = json.loads(head[1][len("source: "):])
        except ValueError:
            continue
        outputs.setdefault(source, []).append(markdown)

# Les images seules, gardées, écartées ou passées en WebP.
alone = dst / "media" / ".seules"
for path in sorted(alone.rglob("*")) if alone.is_dir() else []:
    if not path.is_file() or path.name.startswith(".") or path == alone / "images.json":
        continue
    parts = path.relative_to(alone).parts
    source = "/".join(parts[1:] if parts[0] == "_rejected" else parts)
    if source.lower().endswith(".webp") and source[:-5].lower().endswith(IMAGE):
        source = source[:-5]
    if source.lower().endswith(IMAGE):
        outputs.setdefault(source, []).append(path)

# Les sources devenues copies d'une autre : seulement leurs propres sorties.
if len(sys.argv) > 6:
    pairs = read_nul(Path(sys.argv[6]))
    if len(pairs) // 2 * 100 > len(outputs) * purge_max:
        report(f"attention : purge suspendue, {len(pairs) // 2} copie(s) à retirer sur {len(outputs)} sorties, "
               f"plus de {purge_max} % (après vérification, relancer avec PURGE_MAX=100)")
        sys.exit()
    for source, kept in zip(pairs[0::2], pairs[1::2]):
        report(f"retiré : {source} (copie, convertie : {kept})")
        for path in outputs.get(source, []):
            delete_output(path)
    sys.exit()

# Les exports se jugent sur des sources présentes : la part à retirer ne compte que les autres.
exports = {source: present[nfc(source)] for source in outputs if present.get(nfc(source))}
orphans = [source for source in outputs if gone(source)]
total = len(outputs) - len(exports)
why = ""
if orphans and len(orphans) == total:
    why = f"aucune source des conversions existantes n'est dans {src} (mauvais dossier source ?)"
elif len(orphans) * 100 > total * purge_max:
    why = (f"{len(orphans)} source(s) sur {total} à retirer, plus de {purge_max} % "
           "(après vérification, relancer avec PURGE_MAX=100)")
if why:
    report(f"attention : purge suspendue, {why}")
    orphans = []

for source in sorted([*exports, *orphans]):
    report(f"retiré : {source}" + (f" (export de {exports[source]})" if source in exports else ""))
    for path in outputs[source]:
        delete_output(path)

if why:
    sys.exit()

# Les marques de délai : une source reprise plus tard sera retentée.
marks = dst / ".delais"
for mark in sorted(marks.rglob("*")) if marks.is_dir() else []:
    if mark.is_file():
        source = mark.relative_to(marks).as_posix()
        if gone(source) or present.get(nfc(source)):
            delete(mark)
            prune(mark.parent)

# Les extractions des zips : .zips/<chemin>.zip/, et <chemin>.zip!/ pour les zips qu'il contient.
def sweep(folder, prefix):
    for child in sorted(folder.iterdir()):
        if not child.is_dir() or child.is_symlink() or child.name.startswith("."):
            continue
        key = nfc(prefix + child.name)
        if key in zips:
            continue
        # On descend vers un zip gardé ; hors de ce chemin, une extraction de zip s'en va en entier.
        leads_to_kept = key.removesuffix("!") in zips or any(z.startswith((key + "/", key + "!/")) for z in zips)
        if not leads_to_kept and re.search(r"\.zip!?(/|$)", key, re.I):
            delete(child)
        else:
            sweep(child, key + "/")
        prune(child)

if (dst / ".zips").is_dir():
    sweep(dst / ".zips", "")
    prune(dst / ".zips")
PY
}

# Ajoute à chaque fichier de la liste l'empreinte de son contenu et, pour un PDF, le document dont il
# est l'export : même dossier et même nom, casse ignorée, en docx, pptx ou xlsx.
# ponytail: jugé sur le nom seul ; un PDF différent de son homonyme n'est pas converti (le renommer),
# et si la conversion du document source échoue, le PDF ne le remplace pas.
# ponytail: relit et hache chaque original à chaque passage ; si cela devient lent, mettre les
# empreintes en cache d'après la date de modification et la taille.
empreintes() {
  python3 -I - "$work/fichiers" "$scripts" <<'PY'
import hashlib, os, sys

sys.path.insert(0, sys.argv[2])
sys.dont_write_bytecode = True
from listes import nfc, read_nul

fields = read_nul(sys.argv[1])

def split(source):
    """((dossier, nom comparable), extension) d'un chemin de source."""
    folder, name = os.path.split(source)
    stem, ext = os.path.splitext(name)
    return (nfc(folder), nfc(stem).casefold()), ext.lower()

offices = {}
for source in fields[1::3]:
    key, ext = split(source)
    if ext in (".docx", ".pptx", ".xlsx"):
        offices.setdefault(key, source)
for i in range(0, len(fields), 3):
    try:
        with open(fields[i], "rb") as f:
            digest = hashlib.sha256(f.read()).hexdigest()
    except OSError:
        digest = f"illisible-{i}"
    key, ext = split(fields[i + 1])
    export_of = offices.get(key, "") if ext == ".pdf" else ""
    sys.stdout.buffer.write(b"".join(os.fsencode(v) + b"\0" for v in [*fields[i:i + 3], digest, export_of]))
PY
}

# Trois passages, pour qu'une copie arrivée ensuite ne prenne pas la place de la version de
# référence : les sorties à jour, puis les sorties existantes à refaire, puis les nouveaux fichiers.
convert_all() {
  local pass rank f source mirror sha original ext marque reussi
  for pass in 1 2 3; do
    while IFS= read -r -d '' f <&3 && IFS= read -r -d '' source <&3 \
      && IFS= read -r -d '' mirror <&3 && IFS= read -r -d '' sha <&3 && IFS= read -r -d '' original <&3; do
      if [[ -n $original ]]; then
        if ((pass == 3)); then
          # Format relu par ignored_sources() de lint_wiki.py : changer les deux ensemble.
          printf 'export : %s\t(export PDF de → %s)\n' "$source" "$original" >> "$inventory"
        fi
        continue
      fi
      ext=$(extension "$source")
      case "$ext" in
        docx|pptx|xlsx|odt|pdf|html|htm|xhtml|md|txt|eml|bpmn|jpg|jpeg|png) ;;
        *)
          if ((pass == 3)); then
            echo "$source" >> "$inventory"
            echo "non converti (voir inventaire) : $source" >&2
          fi
          continue ;;
      esac
      if poser_sortie "$f" "$source" "$mirror" "$ext"; then rank=1
      elif [[ -f "$presente" ]]; then rank=2
      else rank=3
      fi
      # Un fichier traité garde son rang ou monte au premier : il ne repasse pas.
      ((rank == pass)) || continue
      if [[ -f "$work/vus/$sha" ]]; then
        # Format relu par ignored_sources() de lint_wiki.py : changer les deux ensemble.
        printf 'copie : %s\t(converti : %s)\n' "$source" "$(cat "$work/vus/$sha")" >> "$inventory"
        # Sa propre sortie, d'avant qu'elle devienne une copie, est retirée après la boucle.
        if [[ -f "$presente" ]] && case "$ext" in jpg|jpeg|png) true ;; *) [[ $(sed -n 2p "$presente") == "$line" ]] ;; esac; then
          printf '%s\0%s\0' "$source" "$(cat "$work/vus/$sha")" >> "$work/copies"
        fi
        continue
      fi
      marque="$dst/.delais/$source"
      if [[ $force != 1 && -f $marque && ! $f -nt $marque && ! $marque -nt $f ]]; then
        printf 'délai : %s\n' "$source" >> "$inventory"
        if ((rank != 1)); then
          echo "ignoré, délai dépassé lors d'un passage précédent (FORCE=1 pour réessayer) : $source" >&2
          signaler_sans_texte "$ext" "$source"
          continue
        fi
      fi
      if ((rank != 1)) || [[ $force == 1 ]]; then
        reussi=1
        convert_file "$f" "$source" "$ext" || reussi=0
        ((!reussi)) || rm -f "$marque"
        [[ -z $delai ]] || noter_delai "$f" "$source"
        ((reussi)) || { signaler_sans_texte "$ext" "$source"; continue; }
      fi
      signaler_sans_texte "$ext" "$source"
      printf '%s' "$sortie" > "$work/vus/$sha"
    done 3< "$work/liste"
  done
}

mkdir -p "$dst"
work=$(mktemp -d "${TMPDIR:-/tmp}/convert.XXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/vus"
: > "$work/fichiers"
: > "$work/avertissements"
inventory="$dst/inventaire.txt"
# Avant de toucher à l'inventaire : un .kbignore refusé arrête tout ici.
exclus=$(exclusions "$work/avertissements")
cat "$work/avertissements" >&2
cp "$work/avertissements" "$inventory"
exclus_n=0
if [[ -d $src ]]; then collect_tree "$src" "" "" ""; fi
((!exclus_n)) || echo "exclus par .kbignore : $exclus_n" >&2
empreintes > "$work/liste"
# Avant de convertir : une sortie retirée libère son nom.
retirer_orphelines || status=1
convert_all
[[ ! -s $work/copies ]] || retirer_orphelines "$work/copies" || status=1
if [[ -n $urls ]]; then
  if ! web urls "$urls" "$dst" 2>"$work/web.log"; then
    grep -q '^attention : web' "$work/web.log" || echo "attention : web, vérifier uvx et les dépendances" >>"$work/web.log"
    status=1
  fi
  grep -E '^(attention : web|retiré : web/)' "$work/web.log" >> "$inventory" || true
  cat "$work/web.log" >&2
elif [[ -d $dst/web ]] && grep -qs '^web: crawl4ai$' "$dst"/web/page-*.md; then
  echo "attention : web, liste absente, conversions conservées" | tee -a "$inventory" >&2
fi
# La liste des noms connus existe dès qu'une conversion a eu lieu, même vide : les hooks l'exigent.
[[ -f "$dst/noms-connus.txt" ]] || : > "$dst/noms-connus.txt"
python3 -I "$scripts/sort_images.py" "$dst" || status=1
# Marques de page des PDF et pptx, d'après leur JSON : aussi pour les conversions déjà faites.
python3 -I "$scripts/pages.py" "$dst" || status=1

exit $status
