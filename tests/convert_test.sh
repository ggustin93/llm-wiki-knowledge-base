#!/usr/bin/env bash
# Test de scripts/convert.sh. Lançable seul : tests/convert_test.sh
# Toutes les fixtures sont fabriquées dans un dossier temporaire ; le raw/ du repo n'est jamais touché.
# La première partie simule docling (faux uvx), elle est rapide. La dernière appelle le vrai docling :
# elle est lente (quelques minutes, et environ 2 Go à télécharger la première fois). SANS_DOCLING=1 la saute.
# Requiert pandoc (qui sache lire les pptx), uvx, python3 et cwebp.
set -uo pipefail
script="$(cd "$(dirname "$0")/.." && pwd)/scripts/convert.sh"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/convert-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
src="$tmp/originals" dst="$tmp/md"
fails=0

check() { # check "description" commande...
  local what=$1; shift
  "$@" >/dev/null 2>&1 || { echo "ÉCHEC : $what"; fails=$((fails + 1)); }
}
has()    { grep -qF -- "$2" "$1"; }
hasnt()  { [[ -f "$1" ]] && ! grep -qF -- "$2" "$1"; }
absent() { [[ ! -e "$1" ]]; }
frontmatter() { # frontmatter <sortie> <chemin source relatif>
  [[ "$(sed -n 1,4p "$1")" =~ ^---$'\n'"source: \"$2\""$'\n'"converted: "[0-9]{4}-[0-9]{2}-[0-9]{2}$'\n'---$ ]]
}
run() { bash "$script" "$src" "$dst" >"$tmp/stdout" 2>"$tmp/stderr"; rc=$?; }
export KBIGNORE="$tmp/kbignore" # jamais le .kbignore de la base qui lance le test
export OCR_LANG="de-DE,en-US"   # ni les langues de son kb.env
unset FORCE PDF_FULL_PAGE DOCLING_TIMEOUT DOCLING_TIMEOUT_PAGE DOCLING_TIMEOUT_MIN MIN_PAGE_CHARS MIN_PDF_CHARS PURGE_MAX

# Faux uvx : joue « docling convert » et la mesure du PDF (« python -I -c … ») d'après le contenu du
# fichier. FAKE_DOCLING=echec|bloque|bloque-ocr (ne se fige qu'avec l'OCR).
mkdir -p "$tmp/faux"
cat > "$tmp/faux/png.py" <<'PY'
import struct, zlib
def png(path, width, height, pixel=lambda x, y: b"\x80\x80\x80"):
    """Écrit un PNG RVB ; pixel(x, y) donne les trois octets d'un point."""
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))
    rows = b"".join(b"\0" + b"".join(pixel(x, y) for x in range(width)) for y in range(height))
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b""))
PY
cat > "$tmp/faux/uvx" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$FAKE_LOG"
[[ ${FAKE_DOCLING:-} == echec ]] && exit 1
# La mesure du PDF : « <pages> <caractères visibles> », lus dans les fichiers d'exemple.
if [[ " $* " == *" python "* ]]; then exec python3 -I -c '
import re, sys
data = open(sys.argv[1], "rb").read()
if not data.startswith(b"%PDF"):
    sys.exit(1)
pages = re.search(rb"/Count (\d+)", data)
print(int(pages[1]) if pages else 1, len(b"".join(b"".join(re.findall(rb"\((.*?)\) Tj", data)).split())))
' "${!#}"; fi
[[ ${FAKE_DOCLING:-} == bloque-ocr && "$*" == *--no-ocr* ]] && FAKE_DOCLING=
# Comme le vrai : uvx lance un processus enfant, qu'il faut tuer lui aussi. Un seul fichier bloque.
if [[ ${FAKE_DOCLING:-} == bloque* && "$*" == *doc.pdf* ]]; then sleep 60 & echo $! > "$FAKE_LOG.pid"; wait; exit 1; fi
[[ ${FAKE_DOCLING:-} == bloque ]] && exit 1
while [[ $1 != convert ]]; do shift; done
exec python3 -I "$(dirname "$0")/docling.py" "$@"
SH
chmod +x "$tmp/faux/uvx"
cat > "$tmp/faux/docling.py" <<'PY'
import json, os, re, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))  # -I l'a retiré
from png import png
path = sys.argv[2]
data = open(path, "rb").read()
doc = {"texts": [], "tables": [], "pictures": []}
if path.endswith(".pdf"):
    if not data.startswith(b"%PDF"):
        sys.exit(1)
    body = " ".join(t.decode() for t in re.findall(rb"\((.*?)\) Tj", data))
    if "--ocr-mode" in sys.argv:
        body = "Texte lu en pleine page. " * 20
else:
    p = subprocess.run(["pandoc", path, "-t", "gfm"], capture_output=True, text=True)
    if p.returncode:
        sys.exit(1)
    body = p.stdout
doc["texts"].append({"text": body})
if b"FAUSSES-CLASSES" in data:
    os.mkdir("doc_artifacts")
    doc["texts"].append({"text": "Figure 1 : circuit de validation"})
    pictures = [("logo", 0.98), ("flow_chart", 0.91), ("icon", 0.30), (None, None), ("qr_code", 0.99)]
    for n, (kind, confidence) in enumerate(pictures):
        name = f"doc_artifacts/image_{n}.png"
        png(name, 200, 150, lambda x, y, shade=40 * n: bytes([shade]) * 3)
        picture = {"image": {"uri": name}, "prov": [{"page_no": n + 1}],
                   "captions": [{"$ref": "#/texts/1"}] if kind == "flow_chart" else []}
        label = ""
        if kind:
            picture["meta"] = {"classification": {"predictions": [{"class_name": kind, "confidence": confidence}]}}
            label = "\n\n" + kind.replace("_", " ").capitalize()
        doc["pictures"].append(picture)
        body += f"\n\n![Image]({name}){label}"
    body += "\n\nFin du document."
if b"PAGES-MARQUEES" in data:
    # Trois pages, dans l'ordre de lecture du corps : un texte échappé en Markdown, un titre, puis un
    # tableau en tête de la page 3.
    def text(n, s, page, label="text"):
        return {"self_ref": f"#/texts/{n}", "label": label, "text": s, "prov": [{"page_no": page}]}
    doc["texts"] = [text(0, "Premier paragraphe du rapport.", 1), text(1, "Suite_du rapport & annexes.", 2),
                    text(2, "Deuxieme partie", 2, "section_header"), text(3, "Conclusion.", 3)]
    doc["tables"] = [{"self_ref": "#/tables/0", "prov": [{"page_no": 3}],
                      "data": {"table_cells": [{"text": t} for t in ("Colonne A", "Colonne B", "Valeur", "Autre")]}}]
    doc["body"] = {"children": [{"$ref": r} for r in ("#/texts/0", "#/texts/1", "#/texts/2", "#/tables/0", "#/texts/3")]}
    body = ("Premier paragraphe du rapport.\n\nSuite\\_du rapport &amp; annexes.\n\n## Deuxieme partie\n\n"
            "| Colonne A | Colonne B |\n|---|---|\n| Valeur | Autre |\n\nConclusion.\n")
open("doc.md", "w").write(body)
open("doc.json", "w").write(json.dumps(doc))
PY
export FAKE_LOG="$tmp/appels"
vrai_path=$PATH
PATH="$tmp/faux:$PATH"
snapshot() { (cd "$src" && find . -print | LC_ALL=C sort && find . -type f -exec cksum {} + | LC_ALL=C sort); }

# --- Fixtures -----------------------------------------------------------------
sub="Réunions 2026/Comité de pilotage"
mkdir -p "$src/$sub" "$src/.cache" "$tmp/zip/Pièces jointes" "$tmp/inner"
printf '# Cahier des charges\n\nContenu du cahier.\n' > "$tmp/doc.md"
pandoc "$tmp/doc.md" -o "$src/cahier.docx"
variante() { { cat "$tmp/doc.md"; printf '\n%s\n' "Variante $1."; } | pandoc -f markdown -o "$2"; }
variante pptx "$src/presentation.pptx"
variante odt "$src/note.odt"
variante sous-dossier "$src/$sub/compte rendu été.docx"
echo "Texte brut accentué : élève." > "$src/memo.txt"
echo "Note Markdown." > "$src/lisezmoi.md"
quoted='avis "final" a\b.txt'
echo "Nom de fichier avec guillemets." > "$src/$quoted"
echo "verrou" > "$src/~\$cahier.docx"
echo "caché" > "$src/.cache.txt"
echo "caché" > "$src/.cache/dedans.txt"
echo "binaire" > "$src/plan.dwg"
mkdir "$src/v1.2" && echo "sans extension" > "$src/v1.2/pdf"  # un nom sans point n'a pas d'extension
for i in "photo.jpg" "logo.PNG" "schema.eps" "affiche.ai"; do echo "img $i" > "$src/$i"; done

# PDF avec et sans couche texte, plus un xlsx minimal (pandoc ne sait pas en écrire).
python3 -I - "$src" <<'PY'
import sys, zipfile
src = sys.argv[1]

def pdf(path, stream):
    objs = [b"<</Type/Catalog/Pages 2 0 R>>", b"<</Type/Pages/Kids[3 0 R]/Count 1>>",
            b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>",
            b"<</Length %d>>stream\n%s\nendstream" % (len(stream), stream),
            b"<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>"]
    out, offsets = b"%PDF-1.4\n", []
    for n, o in enumerate(objs, 1):
        offsets.append(len(out))
        out += b"%d 0 obj\n%s\nendobj\n" % (n, o)
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
    out += b"".join(b"%010d 00000 n \n" % o for o in offsets)
    out += b"trailer\n<</Size %d/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, xref)
    open(path, "wb").write(out)

lines = b"".join(b"(Ligne %d du rapport sur la gestion documentaire du territoire.) Tj 0 -16 Td " % n for n in range(12))
pdf(src + "/rapport.pdf", b"BT /F1 11 Tf 50 740 Td " + lines + b"ET")
pdf(src + "/scan.pdf", b"50 50 500 700 re f")
pdf(src + "/cahier.pdf", b"BT /F1 11 Tf 50 700 Td " + lines + b"ET")  # même nom que cahier.docx

def part(kind):
    return f"application/vnd.openxmlformats-officedocument.spreadsheetml.{kind}+xml"
R = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
P = "http://schemas.openxmlformats.org/package/2006/relationships"
S = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
with zipfile.ZipFile(src + "/budget.xlsx", "w") as z:
    z.writestr("[Content_Types].xml",
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        f'<Override PartName="/xl/workbook.xml" ContentType="{part("sheet.main")}"/>'
        f'<Override PartName="/xl/worksheets/sheet1.xml" ContentType="{part("worksheet")}"/></Types>')
    z.writestr("_rels/.rels", f'<Relationships xmlns="{P}"><Relationship Id="rId1" Type="{R}/officeDocument" Target="xl/workbook.xml"/></Relationships>')
    z.writestr("xl/workbook.xml", f'<workbook xmlns="{S}" xmlns:r="{R}"><sheets><sheet name="Budget" sheetId="1" r:id="rId1"/></sheets></workbook>')
    z.writestr("xl/_rels/workbook.xml.rels", f'<Relationships xmlns="{P}"><Relationship Id="rId1" Type="{R}/worksheet" Target="worksheets/sheet1.xml"/></Relationships>')
    z.writestr("xl/worksheets/sheet1.xml", f'<worksheet xmlns="{S}"><sheetData>'
        '<row r="1"><c r="A1" t="inlineStr"><is><t>Poste budgétaire</t></is></c></row>'
        '<row r="2"><c r="A2" t="inlineStr"><is><t>Licences</t></is></c></row></sheetData></worksheet>')
PY

# E-mail fictif : adresses et numéros dans l'objet et les en-têtes.
cat > "$src/courriel.eml" <<'EML'
From: "John Smith (+32 470 12 34 56)" <john.smith@google.com>
To: =?utf-8?q?=C3=89lodie_Van_Damme?= <elodie.vandamme@example.org>,
 paul.durand@example.org
Cc: "marie.curie@example.net" <marie.curie@example.net>, DUPONT Jeanne <jeanne.dupont@example.org>
Reply-To: secret.reply@example.org
Message-ID: <abc123@mail.example.org>
Date: Tue, 1 Dec 2026 09:30:00 +0100
Subject: Suivi du 2026-12-01 - rappeler le 02 123 45 67 ou jane@example.org
MIME-Version: 1.0
Content-Type: multipart/alternative; boundary="b"

--b
Content-Type: text/plain; charset=utf-8
Content-Transfer-Encoding: 8bit

Bonjour, voici le corps du message à conserver.
La réunion du 2026-12-01 est confirmée.

--
Signature : poste.direct@example.org - GSM +32 475 98 76 54 - Tél. 02.987.65.43

De : Jane Doe <jane.doe@example.org>
> To: mailto:quoted.person@example.net
--b
Content-Type: text/html; charset=utf-8

<p>Version HTML</p>
--b--
EML

printf 'From: Anne Peeters <anne@example.be>\nSubject: HTML seul\nContent-Type: text/html; charset=utf-8\n\n<html><body><p>Corps <b>en HTML</b> seulement.</p><p>anne.sig@example.be, 0470 11 22 33</p></body></html>\n' > "$src/html.eml"

# E-mail dont les noms des en-têtes reviennent dans l'objet et le corps (noms inventés).
cat > "$src/noms.eml" <<'EML'
From: Zoé Vandersmissen <zoe.v@example.org>
To: "Brumagne, Anatole (Achats)" <a.brumagne@example.org>, jean-pierre.quintard@example.org
Cc: "Petit, Lou" <lou.petit@example.org>, Jan Mertens <jan.mertens@example.org>,
 An Lemaire <an.lemaire@example.org>, Pierre Maillet <pmaillet@example.org>,
 Mai Verhulst <mai.verhulst@example.org>
Date: Tue, 1 Dec 2026 10:00:00 +0100
Subject: Dossier de Anatole Brumagne
Content-Type: text/plain; charset=utf-8
Content-Transfer-Encoding: 8bit

Bonjour Anatole, Zoé et Quintard,
Cher M. BRUMAGNE, merci Lou !
Le plan de ZOÉ VANDERSMISSEN est prêt. Vandersmissen, Zoé. Jean Pierre Quintard signe.
Le 15 Jan 2026, An update : rendez-vous à Saint-Pierre. Pierre qui roule n'amasse pas mousse.
Jan
An
15 Mai 2026
Mai
Lou
Hello Pierre and Maillet.
Bien à vous, Anatole
Zoé
-- 
Jean-Pierre
EML

# Organisations et boîtes de fonction : ce ne sont pas des personnes (noms inventés).
cat > "$src/organisation.eml" <<'EML'
From: Voirie Horizon <contact.vh@horizon.example.org>
To: Atelier Lumen <info@lumen.example.org>, Guichet Central <secretariat@example.org>,
 Cabinet Orval <noreply@orval.example.org>, Orval Mobile <orval.mobile@orval-mobile.example.org>,
 Reseau Canopee <rc@example.org>, "Sam" <sam@example.org>
Date: Tue, 1 Dec 2026 11:00:00 +0100
Subject: Plan de Voirie Horizon
Content-Type: text/plain; charset=utf-8
Content-Transfer-Encoding: 8bit

Bonjour Atelier,
Le plan de Voirie Horizon et la maquette de l'Atelier Lumen, avec Orval Mobile et Reseau Canopee.
Guichet
Sam
EML

# BPMN : l'ordre du XML est volontairement mélangé.
cat > "$src/processus.bpmn" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<bpmn:definitions xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL">
  <bpmn:collaboration id="C">
    <bpmn:participant id="P1" name="Administration" processRef="Proc"/>
    <bpmn:participant id="P2" name="Citoyen"/>
    <bpmn:messageFlow id="M" name="Courrier" sourceRef="P2" targetRef="start"/>
  </bpmn:collaboration>
  <bpmn:process id="Proc" name="Traitement d'une demande">
    <bpmn:laneSet id="LS">
      <bpmn:lane id="L1" name="Guichet"><bpmn:flowNodeRef>start</bpmn:flowNodeRef><bpmn:flowNodeRef>t1</bpmn:flowNodeRef></bpmn:lane>
      <bpmn:lane id="L2" name="Service technique"><bpmn:flowNodeRef>t2</bpmn:flowNodeRef></bpmn:lane>
    </bpmn:laneSet>
    <bpmn:endEvent id="end" name="Dossier clos"/>
    <bpmn:task id="t3" name="Refuser la demande"/>
    <bpmn:userTask id="t2" name="Instruire le dossier"/>
    <bpmn:exclusiveGateway id="gw" name="Complet ?"/>
    <bpmn:task id="t1" name="Enregistrer la demande"/>
    <bpmn:startEvent id="start" name="Demande reçue"><bpmn:messageEventDefinition/></bpmn:startEvent>
    <bpmn:sequenceFlow id="f5" sourceRef="t3" targetRef="end"/>
    <bpmn:sequenceFlow id="f4" sourceRef="t2" targetRef="end"/>
    <bpmn:sequenceFlow id="f3" name="non" sourceRef="gw" targetRef="t3"/>
    <bpmn:sequenceFlow id="f2" name="oui" sourceRef="gw" targetRef="t2"/>
    <bpmn:sequenceFlow id="f1" sourceRef="t1" targetRef="gw"/>
    <bpmn:sequenceFlow id="f0" sourceRef="start" targetRef="t1"/>
  </bpmn:process>
</bpmn:definitions>
XML

# Zip comme ceux de OneDrive : noms UTF-8 sans le drapeau UTF-8, archive déclarée « créée sous MS-DOS ».
# C'est ce second point qui fait échouer unzip. zipfile écrit l'inverse (drapeau posé, système Unix),
# d'où la retouche des en-têtes, entrée par entrée, à partir du répertoire central.
onedrive_zip() { # onedrive_zip <dossier> <archive>
  python3 -I - "$1" "$2" <<'PY'
import os, struct, sys, zipfile

root, target = sys.argv[1:3]
with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as archive:
    for folder, _, files in sorted(os.walk(root)):
        for name in sorted(files):
            path = os.path.join(folder, name)
            archive.write(path, os.path.relpath(path, root))

UTF8 = 0x800
data = bytearray(open(target, "rb").read())
end = data.rfind(b"PK\x05\x06")
count, _, at = struct.unpack_from("<HII", data, end + 10)
for _ in range(count):
    assert data[at:at + 4] == b"PK\x01\x02"
    data[at + 5] = 0  # système hôte : MS-DOS
    struct.pack_into("<H", data, at + 8, struct.unpack_from("<H", data, at + 8)[0] & ~UTF8)
    name, extra, comment = struct.unpack_from("<HHH", data, at + 28)
    local = struct.unpack_from("<I", data, at + 42)[0]
    struct.pack_into("<H", data, local + 6, struct.unpack_from("<H", data, local + 6)[0] & ~UTF8)
    at += 46 + name + extra + comment
open(target, "wb").write(data)

# La fixture doit rester ce qu'elle prétend être, quelle que soit la version de Python.
with zipfile.ZipFile(target) as archive:
    assert all(e.create_system == 0 and not e.flag_bits & UTF8 for e in archive.infolist())
PY
}
variante zip "$tmp/zip/Pièces jointes/réunion d'été à Forêt.docx"
echo "Au fond du second zip." > "$tmp/inner/évaluation.txt"
onedrive_zip "$tmp/inner" "$tmp/zip/Pièces jointes/interne.zip"
onedrive_zip "$tmp/zip" "$src/$sub/annexes à signer.zip"
# Dossier réel à côté d'un zip du même nom : les deux contenus doivent sortir.
mkdir -p "$src/lot" "$tmp/lot"
echo "version du dossier" > "$src/lot/note.txt"
echo "version du zip" > "$tmp/lot/note.txt"
onedrive_zip "$tmp/lot" "$src/lot.zip"

# --- Premier passage ------------------------------------------------------------
before=$(snapshot)
run
check "premier passage : code 0 (obtenu $rc)" test "$rc" -eq 0
check "premier passage : source intacte, octet pour octet" test "$(snapshot)" = "$before"

for f in cahier.docx presentation.pptx note.odt budget.xlsx memo.txt lisezmoi.md rapport.pdf scan.pdf courriel.eml html.eml processus.bpmn "$sub/compte rendu été.docx"; do
  out="$dst/${f%.*}.md"
  check "sortie attendue pour $f" test -f "$out"
  check "frontmatter de $f" frontmatter "$out" "$f"
done
check "contenu docx" has "$dst/cahier.md" "Contenu du cahier."
check "contenu pptx" has "$dst/presentation.md" "Contenu du cahier."
check "contenu odt" has "$dst/note.md" "Contenu du cahier."
check "contenu xlsx" has "$dst/budget.md" "Licences"
check "contenu txt" has "$dst/memo.md" "élève"
check "contenu PDF texte" has "$dst/rapport.md" "gestion documentaire"
check "export PDF d'un docx : non converti" absent "$dst/cahier.pdf.md"

# Guillemets et antislash dans un nom : le frontmatter doit rester du YAML valide. Une chaîne YAML
# entre guillemets n'utilisant que \" et \\ est aussi une chaîne JSON : json sert de lecteur indépendant.
source_of() { sed -n 's/^source: //p' "$1" | head -1 | python3 -I -c 'import json,sys;print(json.loads(sys.stdin.read()))'; }
check "nom avec guillemets : source relue à l'identique" test "$(source_of "$dst/${quoted%.txt}.md" 2>/dev/null)" = "$quoted"
check "nom avec guillemets : pas de doublon" absent "$dst/$quoted.md"

# Fichiers ignorés : l'ensemble exact des sorties.
expected=$(printf '%s\n' "${quoted%.txt}.md" budget.md cahier.md courriel.md html.md lisezmoi.md memo.md note.md \
  noms.md organisation.md presentation.md processus.md rapport.md scan.md "$sub/compte rendu été.md" \
  "$sub/annexes à signer/Pièces jointes/réunion d'été à Forêt.md" \
  "$sub/annexes à signer/Pièces jointes/interne/évaluation.md" lot/note.md lot/note.txt.md | LC_ALL=C sort)
actual=$(cd "$dst" && find . -name '*.md' ! -path './media/*' ! -path './.zips/*' | sed 's|^\./||' | LC_ALL=C sort)
# iconv : compare les noms quelle que soit la forme Unicode (NFC ou NFD) rendue par le disque.
nfc() { python3 -I -c 'import sys,unicodedata;sys.stdout.write(unicodedata.normalize("NFC",sys.argv[1]))' "$1"; }
if [[ "$(nfc "$actual")" != "$(nfc "$expected")" ]]; then
  echo "ÉCHEC : ensemble des sorties"; diff <(echo "$expected") <(echo "$actual"); fails=$((fails + 1))
fi
check "aucune trace du verrou Office" hasnt "$tmp/stdout" '~$'
check "aucune trace des fichiers cachés" hasnt "$tmp/stdout" '.cache'
check "format inconnu signalé sur stderr" has "$tmp/stderr" "plan.dwg"
for f in plan.dwg v1.2/pdf schema.eps affiche.ai; do
  check "$f dans l'inventaire" grep -qxF "$f" "$dst/inventaire.txt"
done
check "inventaire : exactement 5 entrées" test "$(wc -l < "$dst/inventaire.txt")" -eq 5
for f in photo.jpg logo.PNG; do
  check "image seule $f copiée (illisible : laissée telle quelle)" cmp "$src/$f" "$dst/media/.seules/$f"
  check "image seule $f dans images.json" has "$dst/media/.seules/images.json" "\"$f\""
done

# Appels à docling.
check "docling : lancé par uvx, version épinglée" grep -qE -e '--from docling\[ocrmac\]==[0-9]+\.[0-9]+\.[0-9]+ docling convert' "$FAKE_LOG"
check "docling : Markdown, JSON, images référencées et classées" has "$FAKE_LOG" \
  "--to md --to json --image-export-mode referenced --enrich-picture-classes"
if [[ $(uname -s) == Darwin ]]; then
  check "docling : langues de OCR_LANG pour les PDF" grep -q 'doc\.pdf .*--ocr-engine ocrmac --ocr-lang de-DE,en-US' "$FAKE_LOG"
else
  check "docling : pas d'ocrmac hors de macOS" hasnt "$FAKE_LOG" "--ocr-engine"
fi
check "docling : pas d'OCR demandé pour Office" bash -c 'grep "doc\.docx " "$1" | grep -qvE -e "--(no-)?ocr"' _ "$FAKE_LOG"
check "PDF avec couche texte : sans OCR, une seule fois" test \
  "$(grep -c 'convert doc\.pdf .*--no-ocr' "$FAKE_LOG")" -eq 1
check "PDF sans couche texte : avec OCR" test "$(grep 'convert doc\.pdf ' "$FAKE_LOG" | grep -vc -e --no-ocr)" -eq 1
check "PDF avec couche texte : frontmatter sans mention d'OCR" hasnt "$dst/rapport.md" "ocr:"
check "docling : pas de pleine page par défaut" hasnt "$FAKE_LOG" "--ocr-mode"
check "markitdown n'est plus appelé" hasnt "$FAKE_LOG" "markitdown"
check "JSON docling à côté du Markdown" test -f "$dst/cahier.json"

# PDF scanné.
check "scan.pdf signalé" grep -q "peu ou pas de texte.*: scan\.pdf" "$tmp/stderr"
check "PDF texte non signalé" test "$(grep -c 'peu ou pas de texte' "$tmp/stderr")" -eq 1

# E-mail.
mail="$dst/courriel.md"
check "eml : objet" has "$mail" "Suivi du 2026-12-01 - rappeler le [numéro] ou [adresse]"
check "eml : date" has "$mail" "Date : 2026-12-01 09:30"
check "eml : expéditeur réduit" has "$mail" "De : J.S. (google.com)"
check "eml : destinataires réduits" has "$mail" "À : É.V.D. (example.org), P.D. (example.org)"
check "eml : copie réduite, « NOM Prénom » en initiales prénom d'abord" has "$mail" "Cc : M.C. (example.net), J.D. (example.org)"
check "eml : corps" has "$mail" "voici le corps du message à conserver."
check "eml : signature filtrée" has "$mail" "Signature : [adresse] - GSM [numéro] - Tél. [numéro]"
check "eml : message cité filtré" has "$mail" "De : Jane Doe <[adresse]>"
check "eml : date du corps conservée" has "$mail" "La réunion du 2026-12-01 est confirmée."
for leak in "@" "475 98" "987.65" "quoted.person" "470 12" "123 45 67" "john.smith" "John Smith" "Élodie" "durand" "curie" "DUPONT" "Jeanne" "secret" "abc123" "Version HTML"; do
  check "eml : « $leak » absent" hasnt "$mail" "$leak"
done
noms="$dst/noms.md" connus="$dst/noms-connus.txt"
for attendu in "# Dossier de A.B." "Bonjour A., Z. et Q.," "Cher M. B., merci L. !" \
  "Le plan de Z.V. est prêt. Z.V. J.P.Q. signe." \
  "Le 15 Jan 2026, An update : rendez-vous à Saint-Pierre. Pierre qui roule n'amasse pas mousse." \
  "15 Mai 2026" "Hello P. and M." "Bien à vous, A." "- Cc : L.P. (example.org), J.M. (example.org), A.L. (example.org), P.M. (example.org), M.V. (example.org)" \
  "- À : A.B. (example.org), J.P.Q. (example.org)"; do
  check "eml noms : « $attendu »" has "$noms" "$attendu"
done
for seul in "Z\." "J\.P\." "L\." "Jan" "An" "Mai"; do check "eml noms : ligne « $seul »" grep -qx "$seul" "$noms"; done
for leak in Vandersmissen VANDERSMISSEN Brumagne BRUMAGNE Quintard "Zoé" "Anatole"; do
  check "eml noms : « $leak » absent" hasnt "$noms" "$leak"
done
for connu in "Zoé Vandersmissen" "Anatole Brumagne" "Jean-Pierre Quintard" "Lou Petit" "Jan Mertens" \
  "Pierre Maillet" "John Smith" "Anne Peeters"; do
  check "noms connus : $connu" grep -qxF "$connu" "$connus"
done
org="$dst/organisation.md"
for intact in "# Plan de Voirie Horizon" "Bonjour Atelier," \
  "Le plan de Voirie Horizon et la maquette de l'Atelier Lumen, avec Orval Mobile et Reseau Canopee."; do
  check "eml organisation : « $intact » intact" has "$org" "$intact"
done
for seul in Guichet Sam; do check "eml organisation : « $seul » intact" grep -qx "$seul" "$org"; done
check "noms connus : ni organisation ni boîte de fonction" \
  bash -c '! grep -qE "Voirie|Atelier|Guichet|Orval|Canopee|Sam" "$1"' _ "$connus"
check "noms connus : sans doublon" bash -c 'test -z "$(sort "$1" | uniq -d)"' _ "$connus"

check "eml HTML seul : corps en texte" has "$dst/html.md" "Corps en HTML seulement."
check "eml HTML seul : corps filtré" has "$dst/html.md" "[adresse], [numéro]"
check "eml HTML seul : aucune adresse" hasnt "$dst/html.md" "@"
check "eml HTML seul : sans balises" hasnt "$dst/html.md" "<p>"

# BPMN.
bp="$dst/processus.md"
for text in "# Processus BPMN : Traitement d'une demande" "Administration (processus : Traitement d'une demande)" \
  "- Citoyen" "Citoyen → Demande reçue : Courrier" "- Guichet : Demande reçue, Enregistrer la demande" \
  "- Service technique : Instruire le dossier" "[Événement de début] Demande reçue (déclencheur : message" \
  "[Tâche utilisateur] Instruire le dossier (couloir : Service technique)" "[Tâche] Refuser la demande" \
  "[Passerelle exclusive] Complet ?" "[Événement de fin] Dossier clos" "- Complet ? → Refuser la demande [non]"; do
  check "bpmn : $text" has "$bp" "$text"
done
check "bpmn : éléments dans l'ordre du flux" test \
  "$(sed -n 's/^[0-9]*\. \[[^]]*\] \([^(]*[^ (]\).*/\1/p' "$bp" | tr '\n' '|')" = \
  "Demande reçue|Enregistrer la demande|Complet ?|Refuser la demande|Instruire le dossier|Dossier clos|"
check "bpmn : flux dans l'ordre" test \
  "$(sed -n '/^### Flux (dans/,$s/^- \(.*\) → .*/\1/p' "$bp" | tr '\n' '|')" = \
  "Demande reçue|Enregistrer la demande|Complet ?|Complet ?|Refuser la demande|Instruire le dossier|"
check "bpmn : plus de XML" hasnt "$bp" "<bpmn:"

# Zip.
ex="$dst/.zips/$sub/annexes à signer.zip"
nested="$dst/.zips/$sub/annexes à signer.zip!/Pièces jointes/interne.zip"
check "zip extrait sous la destination, accents intacts" test -f "$ex/Pièces jointes/réunion d'été à Forêt.docx"
check "zip dans le zip extrait" test -f "$nested/évaluation.txt"
check "docx du zip converti" has "$dst/$sub/annexes à signer/Pièces jointes/réunion d'été à Forêt.md" "Contenu du cahier."
check "source d'un fichier zippé : le chemin passe par le zip" has \
  "$dst/$sub/annexes à signer/Pièces jointes/interne/évaluation.md" "annexes à signer.zip/Pièces jointes/interne.zip/"
both=$(cat "$dst/lot/note.md" "$dst/lot/note.txt.md" 2>/dev/null)
check "dossier et zip du même nom : contenu du dossier" grep -qF "version du dossier" <<<"$both"
check "dossier et zip du même nom : contenu du zip" grep -qF "version du zip" <<<"$both"
check "aucun dossier d'extraction temporaire" test -z "$(find "$dst" -name '.extraction.*')"

# --- Second passage : rien à refaire ---------------------------------------------
rm "$nested/évaluation.txt"
run
check "second passage : code 0" test "$rc" -eq 0
check "second passage : aucune conversion ni extraction" test ! -s "$tmp/stdout"
check "second passage : zip non réextrait" absent "$nested/évaluation.txt"
check "second passage : inventaire stable" test "$(grep -vc '^retiré : ' "$dst/inventaire.txt")" -eq 5
check "second passage : le fichier extrait effacé n'a plus de conversion" absent \
  "$dst/$sub/annexes à signer/Pièces jointes/interne/évaluation.md"

# --- Original modifié -------------------------------------------------------------
echo "Version révisée." >> "$src/memo.txt"
touch -t 209901010000 "$src/memo.txt"
run
check "seul l'original modifié est reconverti" test "$(cat "$tmp/stdout")" = "converti : memo.txt"
check "nouvelle version dans la sortie" has "$dst/memo.md" "Version révisée."
touch "$src/memo.txt"

# --- Document et archive illisibles : le reste passe, code non nul -----------------
echo "pas un docx" > "$src/casse.docx"
echo "pas un zip" > "$src/casse.zip"
echo "Après les fichiers cassés." > "$src/zzz.txt"
before=$(snapshot)
run
check "illisible : source intacte" test "$(snapshot)" = "$before"
check "illisible : code non nul" test "$rc" -ne 0
check "illisible : docx signalé" has "$tmp/stderr" "échec de conversion : casse.docx"
check "illisible : zip signalé" has "$tmp/stderr" "échec d'extraction : casse.zip"
check "illisible : pas de sortie partielle" absent "$dst/casse.md"
check "illisible : rien d'extrait pour le zip" absent "$dst/.zips/casse.zip"
check "illisible : aucun dossier temporaire" test -z "$(find "$dst" -name '.extraction.*')"
check "illisible : les autres sont convertis" test -f "$dst/zzz.md"

# --- Sans argument : dossiers du repo (copie du script dans un faux repo) -----------
mkdir -p "$tmp/repo/scripts" "$tmp/repo/raw/originals"
cp "$script" "${script%/*}/sort_images.py" "${script%/*}/listes.py" "${script%/*}/pages.py" "$tmp/repo/scripts/"
printf 'KB_NAME=essai\nOCR_LANG=it-IT,pt-PT\n' > "$tmp/repo/kb.env"
printf '%%PDF-1.4\n' > "$tmp/repo/raw/originals/b.pdf"
echo "défaut" > "$tmp/repo/raw/originals/a.txt"
check "sans argument : réussit depuis un autre dossier" bash -c 'cd "$1" && bash repo/scripts/convert.sh' _ "$tmp"
check "sans argument : écrit dans raw/md du repo" frontmatter "$tmp/repo/raw/md/a.md" "a.txt"
if [[ $(uname -s) == Darwin ]]; then
  : > "$FAKE_LOG"; rm -f "$tmp/repo/raw/md/b.md"
  env -u OCR_LANG bash "$tmp/repo/scripts/convert.sh" >/dev/null 2>&1
  check "OCR_LANG : lu dans le kb.env de la base" has "$FAKE_LOG" "--ocr-lang it-IT,pt-PT"
  : > "$FAKE_LOG"; rm -f "$tmp/repo/raw/md/b.md"
  echo "KB_NAME=essai" > "$tmp/repo/kb.env"
  env -u OCR_LANG bash "$tmp/repo/scripts/convert.sh" >/dev/null 2>&1
  check "OCR_LANG absent : moteur seul, langues par défaut" has "$FAKE_LOG" "--ocr-engine ocrmac --output"
  check "OCR_LANG absent : aucune langue imposée" hasnt "$FAKE_LOG" "--ocr-lang"
fi
bash "$script" "$src" >/dev/null 2>&1
check "un seul argument : refusé" test $? -eq 2

# Une section sur ses propres dossiers.
nouveau() { src="$tmp/$1/originals" dst="$tmp/$1/md"; mkdir -p "$src"; : > "$KBIGNORE"; }
# entree <images.json> <fichier> <champ> : la valeur du champ, en JSON.
entree() {
  python3 -I -c '
import json, sys
found = [e for e in json.load(open(sys.argv[1])) if e["fichier"] == sys.argv[2]]
print(json.dumps(found[0][sys.argv[3]], ensure_ascii=False))' "$@"
}
vaut() { [[ "$(entree "$1" "$2" "$3")" == "$4" ]]; }
raison() { entree "$1" "$2" raison_rejet | grep -qF -- "$3"; }
# liens_valides <markdown> : chaque image encore référencée existe.
liens_valides() {
  python3 -I - "$1" <<'PY'
import os, re, sys, urllib.parse
md = sys.argv[1]
found = re.findall(r'!\[[^\]]*\]\(([^()\s]+)\)|<img [^>]*?src="([^"]*)"', open(md).read())
urls = [a or b for a, b in found]
sys.exit(any(not os.path.isfile(os.path.join(os.path.dirname(md), urllib.parse.unquote(u))) for u in urls))
PY
}

# --- Tri des images d'après les classes de docling ---------------------------------
nouveau "tri"
mkdir -p "$src/Dossier (1)"
printf '%%PDF-1.4\n(FAUSSES-CLASSES) Tj\n' > "$src/Dossier (1)/étude é.pdf"
run
md="$dst/Dossier (1)/étude é.md"
dir="$dst/media/Dossier (1)/étude é_images"
j="$dir/images.json"
check "tri : code 0 (obtenu $rc)" test "$rc" -eq 0
check "tri : logo rejeté" raison "$j" "_rejected/image_0.png" "classe décorative : logo"
check "tri : logo déplacé" test -f "$dir/_rejected/image_0.png" -a ! -e "$dir/image_0.png"
check "tri : qr_code rejeté" vaut "$j" "_rejected/image_4.png" gardee false
check "tri : organigramme gardé" vaut "$j" "image_1.png.webp" gardee true
check "tri : classe" vaut "$j" "image_1.png.webp" classe '"flow_chart"'
check "tri : confiance" vaut "$j" "image_1.png.webp" confiance 0.91
check "tri : page" vaut "$j" "image_1.png.webp" page 2
check "tri : légende" vaut "$j" "image_1.png.webp" legende '"Figure 1 : circuit de validation"'
check "tri : classe décorative peu sûre, gardée" vaut "$j" "image_2.png.webp" gardee true
check "tri : image sans classe gardée" vaut "$j" "image_3.png.webp" gardee true
check "tri : liens du Markdown valides" liens_valides "$md"
check "webp : image gardée convertie" test -f "$dir/image_1.png.webp" -a ! -e "$dir/image_1.png"
check "webp : vrai fichier WebP" test "$(head -c 12 "$dir/image_1.png.webp" | tail -c 4)" = "WEBP"
check "webp : lien du Markdown mis à jour" has "$md" "image_1.png.webp)"
check "webp : image rejetée laissée en PNG" test -f "$dir/_rejected/image_0.png"
check "tri : lien rejeté retiré" hasnt "$md" "image_0.png"
check "tri : étiquette de l'image rejetée retirée" hasnt "$md" "Logo"
check "tri : étiquette d'une image gardée conservée" has "$md" "Flow chart"
check "tri : texte conservé" has "$md" "Fin du document."
check "tri : trois liens restants" test "$(grep -o '!\[Image\]' "$md" | wc -l)" -eq 3
check "tri : chemins du JSON valides" python3 -I -c '
import json, os, sys
d = json.load(open(sys.argv[1]))
uri = d["pictures"][1]["image"]["uri"]
sys.exit(not (uri.endswith(".webp") and os.path.isfile(os.path.join(os.path.dirname(sys.argv[1]), uri))))' "$dst/Dossier (1)/étude é.json"
cp "$j" "$tmp/avant.json"
run
check "tri relancé : images.json inchangé" cmp "$j" "$tmp/avant.json"
check "tri relancé : silencieux" test ! -s "$tmp/stdout"

# --- Image répétée : rejetée dès le troisième document, même ajouté plus tard --------
nouveau "repetee"
python3 -I - "$tmp/repetee" "$tmp/faux" <<'PY'
import sys
sys.path.insert(0, sys.argv[2])
from png import png
for name, width, height in (("commune", 300, 200), ("mini", 40, 40), ("bandeau", 600, 90)):
    png(f"{sys.argv[1]}/{name}.png", width, height)
PY
avec_images() { # avec_images <nom> <image>...
  local nom=$1 i; shift
  { echo "Document $nom."; for i in "$@"; do printf '\n![Figure](%s.png)\n' "$tmp/repetee/$i"; done; } \
    | pandoc -f markdown -o "$src/$nom.odt"
}
avec_images a commune mini
avec_images b commune
cp "$tmp/repetee/bandeau.png" "$src/petite.png"
run
restantes() { find "$dst/media/$1_images" -type f ! -name images.json ! -path '*/_rejected/*'; }
check "répétée dans 2 documents : gardée" test -n "$(restantes b)"
check "image seule trop petite : écartée" test -f "$dst/media/.seules/_rejected/petite.png"
check "image seule : raison taille" raison "$dst/media/.seules/images.json" "_rejected/petite.png" "taille"
check "image minuscule d'un document : écartée" grep -q 'taille : 40x40' "$dst/media/a_images/images.json"
check "liens pandoc valides" liens_valides "$dst/a.md"
check "liens pandoc relatifs au Markdown" has "$dst/a.md" 'src="media/a_images/'
avec_images c commune
run
for d in a b c; do
  check "répétée dans 3 documents : écartée de $d" grep -q 'répétée dans 3 documents' "$dst/media/${d}_images/images.json"
  check "répétée : $d sans image restante" test -z "$(restantes $d)"
  check "répétée : lien retiré de $d" hasnt "$dst/$d.md" "<img"
done
run
check "image seule écartée : pas recopiée" test ! -e "$dst/media/.seules/petite.png" -a ! -s "$tmp/stdout"

# --- .kbignore --------------------------------------------------------------------
nouveau "exclus"
printf '# commentaire\n\n**/Archives/**\n**/Banners/**\r\n*.tmp.txt\nRéserve/\n' > "$KBIGNORE"
mkdir -p "$src/Temps/Archives/2025" "$src/Banners" "$src/Réserve" "$src/sous" "$tmp/exclus/z/Banners"
echo a > "$src/Temps/Archives/2025/vieux.txt"
echo b > "$src/Banners/affiche.pdf"
echo c > "$src/brouillon.tmp.txt"
echo d > "$src/sous/garde.tmp.txt"
echo e > "$src/Réserve/note.txt"
echo f > "$src/Temps/garde.txt"
echo g > "$tmp/exclus/z/Banners/dans-zip.txt"
onedrive_zip "$tmp/exclus/z" "$src/lot.zip"
echo "pas un zip" > "$src/Banners/casse.zip"
run
check "kbignore : code 0 (zip exclu non extrait)" test "$rc" -eq 0
for f in "Temps/Archives/2025/vieux.txt" "Banners/affiche.pdf" "Banners/casse.zip" "brouillon.tmp.txt" \
  "Réserve/note.txt" "lot.zip/Banners/dans-zip.txt"; do
  check "kbignore : $f listé comme exclu" grep -qxF "exclu : $f" "$dst/inventaire.txt"
done
check "kbignore : seuls les autres sont convertis" test \
  "$(cd "$dst" && find . -name '*.md' ! -path './.zips/*' | LC_ALL=C sort | tr '\n' ' ')" = "./Temps/garde.md ./sous/garde.tmp.md "

check "kbignore : nombre d'exclus annoncé" has "$tmp/stderr" "exclus par .kbignore : 6"
check "kbignore : pas d'avertissement pour ces motifs" hasnt "$tmp/stderr" "tous les fichiers"
for motif in '**' '**/' '**/*'; do
  printf '%s\n' "$motif" > "$KBIGNORE"
  run
  check "kbignore « $motif » : averti sur stderr" has "$tmp/stderr" "le motif « $motif » de .kbignore exclut tous les fichiers"
  check "kbignore « $motif » : averti dans l'inventaire" has "$dst/inventaire.txt" "le motif « $motif »"
done
cp "$dst/inventaire.txt" "$tmp/inventaire.avant"
printf '/Banners/**\n' > "$KBIGNORE"
run
check "kbignore : « / » initial refusé" test "$rc" -ne 0
check "kbignore : refus expliqué" has "$tmp/stderr" "commence par « / »"
check "kbignore refusé : rien de converti" test ! -s "$tmp/stdout"
check "kbignore refusé : inventaire intact" cmp "$dst/inventaire.txt" "$tmp/inventaire.avant"

# --- Doublons ---------------------------------------------------------------------
nouveau "doublons"
mkdir -p "$src/b" "$src/c"
echo "même contenu" > "$src/b/original.txt"
cp "$src/b/original.txt" "$src/c/copie.txt"
run
check "doublon : une seule conversion" test "$(grep -c '^converti : ' "$tmp/stdout")" -eq 1
check "doublon : pas de seconde sortie" absent "$dst/c/copie.md"
check "doublon : listé avec la version convertie" grep -qxF "$(printf 'copie : c/copie.txt\t(converti : b/original.md)')" "$dst/inventaire.txt"
mkdir "$src/a" && cp "$src/b/original.txt" "$src/a/arrivee.txt"
run
check "doublon ajouté ensuite : la version déjà convertie reste la référence" grep -qxF \
  "$(printf 'copie : a/arrivee.txt\t(converti : b/original.md)')" "$dst/inventaire.txt"
check "doublon ajouté ensuite : rien de reconverti" test ! -s "$tmp/stdout"
echo "autre contenu" > "$src/d.txt"
run
check "devenu copie : converti tant qu'il diffère" test -f "$dst/d.md"
cp "$src/b/original.txt" "$src/d.txt"
run
check "devenu copie : au-delà de PURGE_MAX, gardée" test -f "$dst/d.md"
check "devenu copie : au-delà de PURGE_MAX, signalé" grep -q "^attention : purge suspendue, 1 copie" "$dst/inventaire.txt"
PURGE_MAX=100 run
check "devenu copie : son ancienne sortie est retirée" absent "$dst/d.md"
check "devenu copie : retrait noté" grep -qxF "$(printf 'retiré : d.txt (copie, convertie : b/original.md)')" "$dst/inventaire.txt"
check "devenu copie : la version de référence reste" test -f "$dst/b/original.md"

# --- pandoc lit des documents reçus : toujours dans son bac à sable ------------------
nouveau "bac"
vrai_pandoc=$(command -v pandoc)
printf '#!/bin/sh\necho "$*" >> "%s"\nexec "%s" "$@"\n' "$tmp/pandoc.log" "$vrai_pandoc" > "$tmp/faux/pandoc"
chmod +x "$tmp/faux/pandoc"
echo "Note." | "$vrai_pandoc" -f markdown -o "$src/note.odt"
echo "Autre mémo." | "$vrai_pandoc" -f markdown -o "$src/memo.docx"
: > "$tmp/pandoc.log"
FAKE_DOCLING=echec run
rm "$tmp/faux/pandoc"
check "bac à sable : pandoc appelé pour l'odt et pour le repli" test "$(grep -c . "$tmp/pandoc.log")" -eq 2
check "bac à sable : chaque appel porte --sandbox" bash -c '! grep -qv -- "--sandbox" "$1"' _ "$tmp/pandoc.log"
check "bac à sable : les conversions aboutissent" has "$dst/note.md" "Note."

# --- docling en échec ou bloqué : repli pandoc pour Office --------------------------
nouveau "repli"
echo "Contenu de repli." | pandoc -f markdown -o "$src/memo.docx"
cp "$tmp/tri/originals/Dossier (1)/étude é.pdf" "$src/etude.pdf"
FAKE_DOCLING=echec run
check "repli : docx converti par pandoc" has "$dst/memo.md" "Contenu de repli."
check "repli : signalé" has "$tmp/stderr" "repli sur pandoc : memo.docx"
check "repli : pas de JSON" absent "$dst/memo.json"
check "repli : noté dans le frontmatter" grep -qx "repli: pandoc" "$dst/memo.md"
check "PDF sans repli : signalé en échec" has "$tmp/stderr" "échec de conversion : etude.pdf"
check "PDF sans repli : code non nul, pas de sortie" test "$rc" -ne 0 -a ! -e "$dst/etude.md"
: > "$FAKE_LOG"
run
check "repli : pas reconverti au passage suivant" hasnt "$FAKE_LOG" "doc.docx"
rm -rf "$dst"
debut=$SECONDS
FAKE_DOCLING=bloque DOCLING_TIMEOUT=2 run
check "bloqué : abandonné au délai" test $((SECONDS - debut)) -lt 30
check "bloqué : signalé" has "$tmp/stderr" "délai dépassé (2 s) : etude.pdf"
check "bloqué : les fichiers suivants passent" has "$dst/memo.md" "Contenu de repli."
check "bloqué : le processus enfant de uvx est tué" bash -c '! kill -0 "$(cat "$1")"' _ "$FAKE_LOG.pid"
check "délai : noté dans l'inventaire" grep -qxF "délai : etude.pdf" "$dst/inventaire.txt"
: > "$FAKE_LOG"
run
check "délai : pas retenté au passage suivant" hasnt "$FAKE_LOG" "doc.pdf"
check "délai : toujours dans l'inventaire" grep -qxF "délai : etude.pdf" "$dst/inventaire.txt"
check "délai : le passage suivant réussit" test "$rc" -eq 0
check "délai : saut signalé" has "$tmp/stderr" "FORCE=1"
: > "$FAKE_LOG"
FORCE=1 run
check "délai : FORCE=1 retente" has "$FAKE_LOG" "doc.pdf"
check "délai : réussite, la mention disparaît" hasnt "$dst/inventaire.txt" "délai"
rm "$dst/etude.md" "$dst/etude.json"
FAKE_DOCLING=bloque DOCLING_TIMEOUT=2 run
touch -t 203001010000 "$src/etude.pdf"
: > "$FAKE_LOG"
run
check "délai : un original modifié est retenté" has "$FAKE_LOG" "doc.pdf"

# --- OCR figé : second essai sans OCR ; délai selon le nombre de pages ---------------
nouveau "ocr-fige"
# pdf_pages <fichier> <pages> <texte> : un faux PDF, lu par le faux uvx seulement.
pdf_pages() { printf '%%PDF-1.4\n/Count %s\n(%s) Tj\n' "$2" "$3" > "$1"; }
pdf_pages "$src/scan.pdf" 3 "En-tete"
FAKE_DOCLING=bloque-ocr DOCLING_TIMEOUT_PAGE=1 DOCLING_TIMEOUT_MIN=1 run
check "OCR figé : code 0 (obtenu $rc)" test "$rc" -eq 0
check "OCR figé : délai de 1 s par page, 3 pages" has "$tmp/stderr" "délai dépassé (3 s) : scan.pdf"
check "OCR figé : second essai annoncé" has "$tmp/stderr" "second essai sans OCR : scan.pdf"
check "OCR figé : converti sans OCR" has "$dst/scan.md" "En-tete"
check "OCR figé : noté dans le frontmatter" test "$(sed -n 4p "$dst/scan.md")" = "ocr: non"
check "OCR figé : pas de délai dans l'inventaire" hasnt "$dst/inventaire.txt" "délai"
vide="attention : scan.pdf (sans OCR, texte quasi vide)"
check "sans OCR et quasi vide : marqué dans le frontmatter" test "$(sed -n 5p "$dst/scan.md")" = "texte: quasi vide"
check "sans OCR et quasi vide : dans l'inventaire" grep -qxF "$vide" "$dst/inventaire.txt"
: > "$FAKE_LOG"
FAKE_DOCLING=bloque-ocr DOCLING_TIMEOUT_PAGE=1 DOCLING_TIMEOUT_MIN=1 run
check "sans OCR et quasi vide : retenté au passage suivant" has "$FAKE_LOG" "convert doc.pdf"
check "sans OCR et quasi vide : toujours dans l'inventaire" test "$(grep -cxF "$vide" "$dst/inventaire.txt")" -eq 1
FAKE_DOCLING=bloque DOCLING_TIMEOUT_PAGE=1 DOCLING_TIMEOUT_MIN=1 run
check "retenté et sauté : l'ancienne sortie reste signalée" grep -qxF "$vide" "$dst/inventaire.txt"
check "retenté et sauté : délai noté" grep -qxF "délai : scan.pdf" "$dst/inventaire.txt"
: > "$FAKE_LOG"
run
check "après le délai : pas retenté" test ! -s "$FAKE_LOG"
check "après le délai : toujours signalé" grep -qxF "$vide" "$dst/inventaire.txt"
FORCE=1 run
check "OCR réussi : plus de mention d'OCR" hasnt "$dst/scan.md" "ocr:"
check "OCR réussi : plus rien dans l'inventaire" hasnt "$dst/inventaire.txt" "quasi vide"
: > "$FAKE_LOG"
run
check "OCR réussi au texte court : à jour" test ! -s "$FAKE_LOG"
rm "$dst/scan.md"
FAKE_DOCLING=bloque-ocr DOCLING_TIMEOUT_PAGE=1 DOCLING_TIMEOUT_MIN=1 MIN_PDF_CHARS=5 run
check "sans OCR mais avec du texte : seulement « ocr: non »" test "$(sed -n '4,5p' "$dst/scan.md")" = "$(printf 'ocr: non\n---')"
check "sans OCR mais avec du texte : pas d'attention" hasnt "$dst/inventaire.txt" "quasi vide"
: > "$FAKE_LOG"
MIN_PDF_CHARS=5 run
check "sans OCR mais avec du texte : à jour" test ! -s "$FAKE_LOG"
rm "$dst/scan.md"
FAKE_DOCLING=bloque DOCLING_TIMEOUT_PAGE=1 DOCLING_TIMEOUT_MIN=2 DOCLING_TIMEOUT=60 \
  run
check "deux essais figés : délai de 3 s" test "$(grep -c 'délai dépassé (3 s) : scan.pdf' "$tmp/stderr")" -eq 2
check "deux essais figés : fichier sauté" absent "$dst/scan.md"
check "deux essais figés : une ligne dans l'inventaire" test "$(grep -cxF 'délai : scan.pdf' "$dst/inventaire.txt")" -eq 1
pdf_pages "$src/scan.pdf" 1 "En-tete"
touch -t 203001010000 "$src/scan.pdf"
FAKE_DOCLING=bloque-ocr DOCLING_TIMEOUT_PAGE=1 DOCLING_TIMEOUT_MIN=2 run
check "délai : jamais sous le minimum" has "$tmp/stderr" "délai dépassé (2 s) : scan.pdf"
pdf_pages "$src/scan.pdf" 500 "En-tete"
rm "$dst/scan.md"
FAKE_DOCLING=bloque-ocr DOCLING_TIMEOUT=2 run
check "délai : jamais au-dessus de DOCLING_TIMEOUT" has "$tmp/stderr" "délai dépassé (2 s) : scan.pdf"
# Seuil par page : le même texte suffit pour 1 page, pas pour 3.
texte="Une page de texte natif, assez longue pour passer le seuil regle ici."
pdf_pages "$src/scan.pdf" 1 "$texte"
rm "$dst/scan.md"; : > "$FAKE_LOG"
MIN_PAGE_CHARS=40 run
check "seuil : 1 page assez remplie, sans OCR" has "$FAKE_LOG" "--no-ocr"
pdf_pages "$src/scan.pdf" 3 "$texte"
rm "$dst/scan.md"; : > "$FAKE_LOG"
MIN_PAGE_CHARS=40 run
check "seuil : le même texte sur 3 pages, avec OCR" hasnt "$FAKE_LOG" "--no-ocr"

# --- Exports PDF en double : même dossier, même nom --------------------------------
nouveau "exports"
mkdir -p "$src/Dossier été" "$src/autre"
echo "Rapport." | pandoc -f markdown -o "$src/Dossier été/Rapport Final.docx"
pdf_pages "$src/Dossier été/rapport final.PDF" 1 "Export du rapport"
cp "$tmp/originals/budget.xlsx" "$src/Dossier été/budget.xlsx"
pdf_pages "$src/Dossier été/budget.pdf" 1 "Export du budget"
pdf_pages "$src/Dossier été/rapport final v2.pdf" 1 "Autre nom"
pdf_pages "$src/autre/Rapport Final.pdf" 1 "Autre dossier"
echo "Note." > "$src/autre/memo.txt"
pdf_pages "$src/autre/memo.pdf" 1 "Un txt n'est pas une source d'export"
run
check "exports : code 0 (obtenu $rc)" test "$rc" -eq 0
check "exports : la source est convertie" has "$dst/Dossier été/Rapport Final.md" "Rapport."
for f in "Dossier été/rapport final.PDF" "Dossier été/budget.pdf"; do
  check "exports : $f non converti" bash -c '! grep -qxF "converti : $1" "$2"' _ "$f" "$tmp/stdout"
done
check "exports : inventorié avec sa source" grep -qxF \
  "$(printf 'export : Dossier été/rapport final.PDF\t(export PDF de → Dossier été/Rapport Final.docx)')" "$dst/inventaire.txt"
check "exports : deux lignes seulement" test "$(grep -c '^export : ' "$dst/inventaire.txt")" -eq 2
for f in "Dossier été/rapport final v2.pdf" "autre/Rapport Final.pdf" "autre/memo.pdf"; do
  check "exports : $f converti" grep -qxF "converti : $f" "$tmp/stdout"
done
run
check "exports : inventaire stable" test "$(grep -c '^export : ' "$dst/inventaire.txt")" -eq 2

# Un PDF converti avant que son document source soit là : ses sorties sont retirées, le nom est libéré.
nouveau "exports-anciens"
printf '%%PDF-1.4\n(FAUSSES-CLASSES) Tj\n' > "$src/étude.pdf"
run
check "export ancien : d'abord converti" test -f "$dst/étude.md" -a -f "$dst/étude.json" -a -d "$dst/media/étude_images"
echo "Source de l'étude." | pandoc -f markdown -o "$src/étude.docx"
originaux=$(snapshot)
run
check "export ancien : code 0 (obtenu $rc)" test "$rc" -eq 0
check "export ancien : retrait inventorié" grep -qxF "retiré : étude.pdf (export de étude.docx)" "$dst/inventaire.txt"
check "export ancien : le document source prend le nom libéré" has "$dst/étude.md" "Source de"
check "export ancien : images retirées" test -z "$(find "$dst" -name 'image_*')"
check "export ancien : pas d'autre sortie" test ! -e "$dst/étude.docx.md" -a ! -e "$dst/étude.pdf.md"
check "export ancien : originaux intacts" test "$(snapshot)" = "$originaux"
run
check "export ancien : retiré une seule fois" hasnt "$dst/inventaire.txt" "retiré :"

# --- Pleine page : seulement sur demande, pour un PDF presque sans texte -------------
nouveau "pleine-page"
printf '%%PDF-1.4\n' > "$src/scan.pdf"
: > "$FAKE_LOG"
PDF_FULL_PAGE=1 run
check "pleine page : relancé sur demande" has "$FAKE_LOG" "--ocr-mode full_page"
check "pleine page : texte récupéré" has "$dst/scan.md" "Texte lu en pleine page."

# --- Reconversion des anciennes sorties, et FORCE ----------------------------------
nouveau "anciennes"
echo "Texte neuf du document." | pandoc -f markdown -o "$src/rapport.docx"
printf '%%PDF-1.4\n(Texte neuf du PDF) Tj\n' > "$src/notes.pdf"
printf '%%PDF-1.4\n(Autre PDF) Tj\n' > "$src/main.pdf"
echo "Texte." > "$src/memo.txt"
mkdir -p "$dst/media/rapport/media" "$dst/media/rapport/annexe_images"
echo vieux > "$dst/media/rapport/media/image1.png"
echo autre > "$dst/media/rapport/annexe_images/garde.png" # appartient au document rapport/annexe
# Sorties d'avant docling : plus récentes que les originaux, sans JSON à côté.
for f in rapport.docx notes.pdf memo.txt; do
  printf -- '---\nsource: "%s"\nconverted: 2026-01-01\n---\n\nAncienne sortie.\n' "$f" > "$dst/${f%.*}.md"
done
printf '# Réécrit à la main\n' > "$dst/main.md"
touch -t 203001010000 "$dst"/*.md
originaux=$(snapshot)
run
check "ancienne sortie docx sans JSON : reconvertie" has "$dst/rapport.md" "Texte neuf du document."
check "ancienne sortie pdf sans JSON : reconvertie" has "$dst/notes.md" "Texte neuf du PDF"
check "ancienne sortie : JSON créé" test -f "$dst/rapport.json"
check "ancien dossier d'images pandoc retiré" absent "$dst/media/rapport/media"
check "images d'un autre document intactes" test -f "$dst/media/rapport/annexe_images/garde.png"
check "ancienne sortie txt : laissée" has "$dst/memo.md" "Ancienne sortie."
check "sortie réécrite à la main : laissée" has "$dst/main.md" "Réécrit à la main"
check "reconversion : originaux intacts" test "$(snapshot)" = "$originaux"
run
check "reconvertie une seule fois" test ! -s "$tmp/stdout"
FORCE=1 run
for f in rapport.docx notes.pdf memo.txt; do
  check "FORCE=1 : $f reconverti" grep -qxF "converti : $f" "$tmp/stdout"
done
check "FORCE=1 : originaux intacts" test "$(snapshot)" = "$originaux"

# Une ancienne sortie, même à refaire, reste la référence face à une copie nouvelle.
nouveau "reference"
mkdir -p "$src/a" "$src/b"
echo "Même document." | pandoc -f markdown -o "$src/b/ancien.docx"
cp "$src/b/ancien.docx" "$src/a/copie.docx"
mkdir -p "$dst/b"
printf -- '---\nsource: "b/ancien.docx"\nconverted: 2026-01-01\n---\n\nAncienne.\n' > "$dst/b/ancien.md"
run
check "référence : l'ancienne sortie est reconvertie" has "$dst/b/ancien.md" "Même document."
check "référence : la nouvelle venue est la copie" grep -qxF \
  "$(printf 'copie : a/copie.docx\t(converti : b/ancien.md)')" "$dst/inventaire.txt"
FORCE=1 run
check "référence : FORCE=1 la garde" grep -qxF \
  "$(printf 'copie : a/copie.docx\t(converti : b/ancien.md)')" "$dst/inventaire.txt"

# --- Une ligne « - Nom » dans noms-connus.txt : jamais rajoutée, ni traitée en personne -------
nouveau "exclusion"
printf 'From: Zoé Vandersmissen <zoe.v@example.org>\nTo: Lou Petit <lou.petit@example.org>\nSubject: Essai\nContent-Type: text/plain; charset=utf-8\n\nBonjour Zoé,\nZoé Vandersmissen et Lou Petit.\n' > "$src/a.eml"
mkdir -p "$dst"
printf -- '- Vandersmissen, Zoe\n' > "$dst/noms-connus.txt"
run
check "exclusion : le nom reste dans le corps" has "$dst/a.md" "Zoé Vandersmissen et L.P."
check "exclusion : ni dans la formule" has "$dst/a.md" "Bonjour Zoé,"
check "exclusion : jamais rajouté" test "$(cat "$dst/noms-connus.txt")" = "$(printf -- '- Vandersmissen, Zoe\nLou Petit')"
FORCE=1 run
check "exclusion : FORCE=1 ne le rajoute pas" test "$(grep -c Zo "$dst/noms-connus.txt")" -eq 1

# Sans e-mail aussi, la liste existe après une conversion : les hooks l'exigent.
nouveau "liste vide"
echo "Texte." > "$src/memo.txt"
run
check "liste de noms : créée même vide" test -f "$dst/noms-connus.txt" -a ! -s "$dst/noms-connus.txt"

# --- L'inventaire écrit par convert.sh est bien celui que lit lint_wiki.py ----------
nouveau "inventaire"
echo "Référence." > "$src/garde.txt"
echo "Bientôt exclu." > "$src/exclu.txt"
echo "Bientôt une copie." > "$src/copie.txt"
printf '%%PDF-1.4\n(Bientot un export) Tj\n' > "$src/export.pdf"
run
echo "Source de l'export." | pandoc -f markdown -o "$src/export.docx"
printf 'exclu.txt\n' > "$KBIGNORE"
cp "$src/garde.txt" "$src/copie.txt"
touch -t 203001010000 "$src/copie.txt"
PURGE_MAX=100 run
check "inventaire : l'ancienne conversion de la copie est retirée" absent "$dst/copie.md"
check "inventaire : la conversion de l'exclu est retirée" absent "$dst/exclu.md"
check "inventaire : celle du PDF exporté aussi" bash -c '! grep -qxF "source: \"export.pdf\"" "$1"/*.md' _ "$dst"
# Remises à la main : lint ignore aussi une source exclue, copiée ou exportée dont la conversion traîne.
ancienne() { printf -- '---\nsource: "%s"\nconverted: 2026-01-01\n---\n\nReste.\n' "$2" > "$dst/$1"; }
ancienne exclu.md exclu.txt
ancienne copie.md copie.txt
mv "$dst/export.md" "$dst/export-docx.md"
ancienne export.md export.pdf
mkdir -p "$tmp/inventaire/wiki"
printf '# Index\n\n- [[a]]\n- [[b]]\n' > "$tmp/inventaire/wiki/index.md"
printf -- '---\ntitle: "A"\ntype: source\nsources: [raw/md/garde.md, raw/md/export-docx.md]\nupdated: 2026-12-01\n---\n\n[[b]]\n' > "$tmp/inventaire/wiki/a.md"
grep '^## ' "${script%/*}/templates/page-source.md" >> "$tmp/inventaire/wiki/a.md"
printf -- '---\ntitle: "B"\ntype: concept\nsources: []\nupdated: 2026-12-01\n---\n\n[[a]]\n' > "$tmp/inventaire/wiki/b.md"
lint() { python3 -I "${script%/*}/lint_wiki.py" "$tmp/inventaire/wiki" "$dst"; }
check "inventaire : lint ignore l'exclu, la copie et l'export" lint
rm "$dst/inventaire.txt"
check "inventaire : sans lui, les trois sont réclamées" test "$(lint 2>/dev/null | grep -c '^source-sans-page')" -eq 3

# --- Source exclue ou disparue : ses sorties sont retirées de la destination -----------
nouveau "purge"
export PURGE_MAX=100
mkdir -p "$src/Temps/Archives" "$src/rapport" "$tmp/purge/z" "$tmp/purge/in"
printf '%%PDF-1.4\n(FAUSSES-CLASSES) Tj\n' > "$src/Temps/Archives/vieux été.pdf"
printf '%%PDF-1.4\n(FAUSSES-CLASSES  bis) Tj\n' > "$src/rapport.pdf"
# Le dossier rapport_images range ses images sous media/rapport_images/, dossier d'images de rapport.pdf.
mkdir -p "$src/rapport_images"
printf '%%PDF-1.4\n(FAUSSES-CLASSES  ter) Tj\n' > "$src/rapport_images/annexe.pdf"
cp "$tmp/repetee/commune.png" "$src/Temps/Archives/photo.png"
cp "$tmp/repetee/mini.png" "$src/mini.png"
echo "Dans le zip interne." > "$tmp/purge/in/fond.txt"
onedrive_zip "$tmp/purge/in" "$tmp/purge/z/interne.zip"
echo "Dans le zip." > "$tmp/purge/z/dedans.txt"
onedrive_zip "$tmp/purge/z" "$src/lot.zip"
echo "Reste." > "$src/garde.txt"
echo "Reste aussi." > "$src/rapport/note.txt"
run
check "purge : première conversion réussie" test "$rc" -eq 0 -a -f "$dst/Temps/Archives/vieux été.md" \
  -a -f "$dst/lot/interne/fond.md" -a -f "$dst/media/.seules/_rejected/mini.png"
printf '# Réécrit à la main\n' > "$dst/main.md"
echo "témoin" > "$tmp/purge/temoin.txt"
# Une sortie qui désigne une source absente, hors de la destination : jamais touchée.
printf -- '---\nsource: "absent.txt"\nconverted: 2026-01-01\n---\n' > "$tmp/purge/hors.md"
ln -s "$tmp/purge" "$dst/lien"
printf '**/Archives/**\n' > "$KBIGNORE"
originaux=$(snapshot)
run
check "purge, exclusion : code 0 (obtenu $rc)" test "$rc" -eq 0
for f in "Temps/Archives/vieux été.md" "Temps/Archives/vieux été.json" "media/Temps/Archives" \
  "media/.seules/Temps"; do
  check "purge, exclusion : $f retiré" bash -c '[[ -z $(find "$1" -type f 2>/dev/null) ]]' _ "$dst/$f"
done
for f in "Temps/Archives/vieux été.pdf" "Temps/Archives/photo.png"; do
  check "purge, exclusion : « retiré : $f » dans l'inventaire" test "$(grep -cxF "retiré : $f" "$dst/inventaire.txt")" -eq 1
done
check "purge : deux retraits seulement" test "$(grep -c '^retiré : ' "$dst/inventaire.txt")" -eq 2
check "purge : originaux intacts" test "$(snapshot)" = "$originaux"
rm "$src/rapport.pdf" "$src/lot.zip" "$src/mini.png"
originaux=$(snapshot)
run
check "purge, suppression : code 0 (obtenu $rc)" test "$rc" -eq 0
for f in rapport.md rapport.json lot .zips media/.seules/_rejected/mini.png; do
  check "purge, suppression : $f retiré" absent "$dst/$f"
done
check "purge : images du document retiré parties" test -z "$(find "$dst/media/rapport_images" -maxdepth 1 -type f)"
check "purge : images d'un autre document gardées" test -f "$dst/media/rapport_images/annexe_images/images.json" \
  -a -f "$dst/rapport_images/annexe.md"
for f in rapport.pdf mini.png lot.zip/dedans.txt lot.zip/interne.zip/fond.txt; do
  check "purge, suppression : « retiré : $f » dans l'inventaire" grep -qxF "retiré : $f" "$dst/inventaire.txt"
done
check "purge : les autres conversions restent" test -f "$dst/garde.md" -a -f "$dst/rapport/note.md" -a -f "$dst/main.md"
check "purge : rien de touché hors de la destination" test -f "$tmp/purge/hors.md" -a -f "$tmp/purge/temoin.txt"
check "purge : originaux intacts après suppression" test "$(snapshot)" = "$originaux"
run
check "purge : rien à retirer au passage suivant" hasnt "$dst/inventaire.txt" "retiré :"
# Zip illisible faute d'extraction : ce qui en venait reste.
onedrive_zip "$tmp/purge/z" "$src/lot.zip"
run
rm -rf "$dst/.zips"; echo "pas un zip" > "$src/lot.zip"
run
check "purge : zip illisible, ses conversions restent" test -f "$dst/lot/dedans.md" -a -f "$dst/lot/interne/fond.md"
# Aucune source retenue (dossier non synchronisé, motif trop large) : rien n'est retiré.
printf '**\n' > "$KBIGNORE"
run
check "purge : tout exclu, rien de retiré" test -f "$dst/garde.md"
check "purge : tout exclu, signalé" has "$dst/inventaire.txt" "aucune conversion retirée"
: > "$KBIGNORE"; mv "$src" "$src.bis"; mkdir "$src"
run
check "purge : dossier source vide, rien de retiré" test -f "$dst/garde.md"
unset PURGE_MAX

# --- Garde-fous de la purge : mauvais dossier source, part trop grande ------------------
nouveau "garde-fous"
mkdir -p "$src/Projet"
for n in 1 2 3 4 5 6 7 8; do echo "Document $n." > "$src/doc$n.txt"; done
echo "Annexe un." > "$src/Projet/annexe.txt"
echo "Annexe deux." > "$src/Projet/autre.txt"
run
sorties() { find "$dst" -name '*.md' | wc -l | tr -d ' '; }
check "garde-fous : dix conversions" test "$(sorties)" -eq 10
# Un sous-dossier donné comme source : aucune source des conversions existantes n'y est.
PURGE_MAX=100 bash "$script" "$src/Projet" "$dst" >"$tmp/stdout" 2>"$tmp/stderr"
check "mauvais dossier source : rien de retiré, même avec PURGE_MAX=100" test -f "$dst/doc1.md" -a -f "$dst/Projet/annexe.md"
check "mauvais dossier source : signalé" grep -q '^attention : purge suspendue' "$dst/inventaire.txt"
check "mauvais dossier source : aussi sur stderr" has "$tmp/stderr" "purge suspendue"
run
check "retour au bon dossier : les deux sorties en trop (2 sur 12) sont retirées" test "$(sorties)" -eq 10 \
  -a ! -e "$dst/annexe.md"
rm "$src/doc1.txt" "$src/doc2.txt" "$src/doc3.txt"
run
check "3 sources sur 10 : purge suspendue" test -f "$dst/doc1.md" -a -f "$dst/doc3.md"
check "3 sources sur 10 : signalé avec le nombre" grep -q '^attention : purge suspendue.*3 source(s) sur 10' "$dst/inventaire.txt"
check "3 sources sur 10 : aucune ligne « retiré »" hasnt "$dst/inventaire.txt" "retiré :"
PURGE_MAX=30 run
check "PURGE_MAX=30 : retirées" test ! -e "$dst/doc1.md" -a ! -e "$dst/doc3.md" -a -f "$dst/doc4.md"
rm "$src/doc4.txt"
run
check "1 source sur 7 : sous le seuil par défaut" absent "$dst/doc4.md"

# --- Un nom libéré ne fait pas reconvertir la sortie qui gardait son suffixe -----------
nouveau "nom-libere"
export PURGE_MAX=100
echo "Version docx." | pandoc -f markdown -o "$src/a.docx"
echo "Version odt." | pandoc -f markdown -o "$src/a.odt"
run
check "nom libéré : deux sorties" test -f "$dst/a.md" -a -f "$dst/a.odt.md"
rm "$src/a.docx"
run
check "nom libéré : la première est retirée" absent "$dst/a.md"
check "nom libéré : la seconde garde son nom, sans reconversion" test -f "$dst/a.odt.md" -a ! -s "$tmp/stdout"
FORCE=1 run
check "nom libéré : FORCE=1 ne crée pas de doublon" test -f "$dst/a.odt.md" -a ! -e "$dst/a.md"

# --- Les marques de délai suivent leur source ------------------------------------------
nouveau "marques"
printf '%%PDF-1.4\n' > "$src/lent.pdf"
echo "Reste." > "$src/garde.txt"
cp -p "$src/lent.pdf" "$tmp/lent.pdf"
FAKE_DOCLING=bloque DOCLING_TIMEOUT=1 run
printf 'lent.pdf\n' > "$KBIGNORE"
run
: > "$KBIGNORE"; : > "$FAKE_LOG"
run
check "marque : source exclue puis reprise, retentée" has "$FAKE_LOG" "convert doc.pdf"
rm "$dst/lent.md" "$dst/lent.json"
FAKE_DOCLING=bloque DOCLING_TIMEOUT=1 run
rm "$src/lent.pdf"
run
cp -p "$tmp/lent.pdf" "$src/lent.pdf"; : > "$FAKE_LOG"
run
check "marque : source supprimée puis revenue, retentée" has "$FAKE_LOG" "convert doc.pdf"

# --- Un retrait est noté au fil de l'eau : une purge interrompue en laisse la trace -----
nouveau "interrompue"
mkdir -p "$src/a" "$src/z"
echo "Un." > "$src/a/un.txt"
echo "Deux." > "$src/z/deux.txt"
echo "Reste." > "$src/garde.txt"
run
chmod 555 "$dst/z"
rm "$src/a/un.txt" "$src/z/deux.txt"
run
chmod 755 "$dst/z"
if [[ $(id -u) != 0 ]]; then # root passe outre les droits
  check "purge interrompue : code non nul" test "$rc" -ne 0
  check "purge interrompue : le retrait déjà fait est noté" grep -qxF "retiré : a/un.txt" "$dst/inventaire.txt"
  check "purge interrompue : celui en cours aussi" grep -qxF "retiré : z/deux.txt" "$dst/inventaire.txt"
fi
unset PURGE_MAX

# --- Images seules et dossier source au nom proche ----------------------------------
nouveau "collision"
mkdir -p "$src/_seules"
cp "$tmp/repetee/commune.png" "$src/_seules/photo.png"
printf 'Doc.\n\n![F](%s)\n' "$tmp/repetee/mini.png" | pandoc -f markdown -o "$src/_seules/doc.odt"
run
check "collision : les images du document sont triées" has "$dst/media/_seules/doc_images/images.json" "taille : 40x40"
check "collision : l'image seule est traitée à part" test -f "$dst/media/.seules/_seules/photo.png.webp"
check "collision : images seules = la seule photo" test \
  "$(grep -c '"fichier"' "$dst/media/.seules/images.json")" -eq 1
run
check "image seule en WebP : pas recopiée" test ! -s "$tmp/stdout" -a ! -e "$dst/media/.seules/_seules/photo.png"
cp "$tmp/repetee/commune.png" "$src/_seules/double.png"
run
check "copie d'une image seule : l'inventaire donne le fichier existant" grep -qxF \
  "$(printf 'copie : _seules/double.png\t(converti : media/.seules/_seules/photo.png.webp)')" "$dst/inventaire.txt"

# --- Marques de page : d'après le JSON de docling, sans relancer docling ------------------
nouveau "pages"
printf '%%PDF-1.4\n/Count 3\n(PAGES-MARQUEES) Tj\n' > "$src/rapport.pdf"
# suit <md> : chaque marque de page, suivie de la première ligne non vide qui la suit.
suit() { python3 -I -c '
import sys
lines = [l for l in open(sys.argv[1], encoding="utf-8").read().split("\n") if l.strip()]
print(" / ".join(f"{l} > {lines[i + 1][:12]}" for i, l in enumerate(lines) if l.startswith("<!-- page")))' "$1"; }
attendu="<!-- page 1 --> > Premier para / <!-- page 2 --> > Suite\\_du ra / <!-- page 3 --> > | Colonne A "
run
check "pages : code 0 (obtenu $rc)" test "$rc" -eq 0
check "pages : une marque avant le premier texte de chaque page, tableau compris" test "$(suit "$dst/rapport.md")" = "$attendu"
: > "$FAKE_LOG"
run
check "pages : relance sans double marque" test "$(suit "$dst/rapport.md")" = "$attendu"
grep -v '^<!-- page' "$dst/rapport.md" > "$tmp/sans-marques" && cp "$tmp/sans-marques" "$dst/rapport.md"
run
check "pages : une conversion sans marques les reçoit" test "$(suit "$dst/rapport.md")" = "$attendu"
check "pages : sans relancer docling" test ! -s "$FAKE_LOG"

# --- Sans cwebp ----------------------------------------------------------------------
mkdir -p "$tmp/sans-cwebp"
for outil in bash python3 pandoc find sort sed date tr cat cp mv rm rmdir mkdir mktemp dirname tail grep uname touch env; do
  ln -s "$(command -v "$outil")" "$tmp/sans-cwebp/$outil"
done
nouveau "sans-webp"
cp "$tmp/tri/originals/Dossier (1)/étude é.pdf" "$src/etude.pdf"
cp "$tmp/repetee/commune.png" "$src/photo.png"
PATH="$tmp/faux:$tmp/sans-cwebp" run
check "sans cwebp : introuvable dans ce PATH" bash -c '! PATH="$1" command -v cwebp' _ "$tmp/faux:$tmp/sans-cwebp"
check "sans cwebp : code 0 (obtenu $rc)" test "$rc" -eq 0
check "sans cwebp : image gardée en PNG" test -f "$dst/media/etude_images/image_1.png" -a -f "$dst/media/.seules/photo.png"
check "sans cwebp : lien valide" has "$dst/etude.md" "image_1.png)"
check "sans cwebp : liens valides" liens_valides "$dst/etude.md"
check "sans cwebp : une seule note" test "$(grep -c 'cwebp' "$tmp/stderr")" -eq 1

# --- Vrai docling -----------------------------------------------------------------
if [[ ${SANS_DOCLING:-} == 1 ]]; then
  echo "Vrai docling : partie sautée (SANS_DOCLING=1)."
else
PATH=$vrai_path
echo "Vrai docling : partie lente (quelques minutes ; environ 2 Go à télécharger la première fois)."
nouveau "reel"
python3 -I - "$tmp/reel" "$tmp/faux" <<'PY'
import random, sys, zlib
root = sys.argv[1]
sys.path.insert(0, sys.argv[2])
from png import png
def damier(seed):
    r = random.Random(seed)
    colours = [bytes(r.randrange(256) for _ in range(3)) for _ in range(16)]
    return lambda x, y: colours[x * 4 // 300 % 4 + 4 * (y * 4 // 200 % 4)]
png(f"{root}/commune.png", 300, 200, damier(1))
png(f"{root}/mini.png", 40, 40, damier(2))

# PDF avec une couche texte et une figure : deux boîtes reliées.
w, h = 200, 150
def noir(x, y):
    return (20 < x < 80 and 20 < y < 60) or (120 < x < 180 and 90 < y < 130) or (80 <= x <= 150 and y == 40) or (x == 150 and 40 <= y <= 90)
image = zlib.compress(bytes(0 if noir(x, y) else 255 for y in range(h) for x in range(w) for _ in range(3)))
lines = b"".join(b"(Ligne %d du rapport sur la gestion documentaire du territoire.) Tj 0 -16 Td " % n for n in range(8))
stream = (b"BT /F1 11 Tf 50 740 Td " + lines + b"ET q 400 0 0 300 100 200 cm /Im1 Do Q "
          b"BT /F1 10 Tf 100 180 Td (Figure 1 : schema du processus.) Tj ET")
objs = [b"<</Type/Catalog/Pages 2 0 R>>", b"<</Type/Pages/Kids[3 0 R]/Count 1>>",
        b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>/XObject<</Im1 6 0 R>>>>>>",
        b"<</Length %d>>stream\n%s\nendstream" % (len(stream), stream),
        b"<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>",
        b"<</Type/XObject/Subtype/Image/Width %d/Height %d/ColorSpace/DeviceRGB/BitsPerComponent 8/Filter/FlateDecode/Length %d>>stream\n%s\nendstream" % (w, h, len(image), image)]
out, offsets = b"%PDF-1.4\n", []
for n, o in enumerate(objs, 1):
    offsets.append(len(out)); out += b"%d 0 obj\n%s\nendobj\n" % (n, o)
xref = len(out)
out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1) + b"".join(b"%010d 00000 n \n" % o for o in offsets)
out += b"trailer\n<</Size %d/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, xref)
open(f"{root}/originals/figure.pdf", "wb").write(out)
PY
printf 'Document a.\n\n![A](%s)\n\n![](%s)\n' "$tmp/reel/commune.png" "$tmp/reel/mini.png" | pandoc -f markdown -o "$src/a été (1).docx"
for d in b c; do printf 'Document %s.\n\n![%s](%s)\n' "$d" "$d" "$tmp/reel/commune.png" | pandoc -f markdown -o "$src/$d.docx"; done
cp "$tmp/originals/budget.xlsx" "$tmp/originals/presentation.pptx" "$src/"
echo "pas un docx" > "$src/casse.docx"
OCR_LANG='' DOCLING_TIMEOUT=900 run
check "réel : seul le docx illisible passe par le repli" test "$(grep -c 'repli sur pandoc' "$tmp/stderr")" -eq 1
check "réel : docx illisible signalé" has "$tmp/stderr" "échec de conversion : casse.docx"
check "réel : contenu docx" has "$dst/b.md" "Document b."
check "réel : contenu xlsx" has "$dst/budget.md" "Licences"
check "réel : contenu pptx" has "$dst/presentation.md" "Contenu du cahier."
check "réel : contenu PDF" has "$dst/figure.md" "gestion documentaire"
check "réel : frontmatter" frontmatter "$dst/figure.md" "figure.pdf"
check "réel : marque de page dans le PDF" grep -qx '<!-- page 1 -->' "$dst/figure.md"
check "réel : marque de diapositive dans le pptx" grep -qx '<!-- page 1 -->' "$dst/presentation.md"
check "réel : ni le docx ni le xlsx n'en ont" bash -c '! grep -q "^<!-- page" "$1" "$2"' _ "$dst/b.md" "$dst/budget.md"
for d in "a été (1)" b c; do
  check "réel : image répétée écartée de $d" grep -q 'répétée dans 3 documents' "$dst/media/${d}_images/images.json"
  check "réel : liens valides dans $d" liens_valides "$dst/$d.md"
  check "réel : JSON docling de $d" test -f "$dst/$d.json"
done
check "réel : image minuscule écartée" grep -q 'taille : 40x40' "$dst/media/a été (1)_images/images.json"
# Selon la plateforme, docling découpe la figure une fois ou deux (cadres voisins, à un pixel près).
check "réel : figure du PDF gardée, avec sa page et une classe" python3 -I -c '
import json, sys
kept = [e for e in json.load(open(sys.argv[1])) if e["gardee"]]
sys.exit(not (kept and all(e["page"] == 1 and e["classe"] for e in kept)))' "$dst/media/figure_images/images.json"
check "réel : liens valides dans le PDF" liens_valides "$dst/figure.md"
check "réel : figure toujours référencée" has "$dst/figure.md" "](media/figure_images/"
fi

if ((fails)); then
  echo "--- dernier stderr de convert.sh"; cat "$tmp/stderr"
  # Avec le vrai docling : ce qu'il a dit de la figure du PDF de test (classe, page, tri).
  if [[ -f ${dst:-}/media/figure_images/images.json ]]; then
    echo "--- images de figure.pdf"
    python3 -I -c 'import json, sys
for e in json.load(open(sys.argv[1])):
    print({k: e.get(k) for k in ("classe", "confiance", "page", "gardee", "raison_rejet", "largeur", "hauteur")})' \
      "$dst/media/figure_images/images.json"
  fi
  echo "$fails vérification(s) en échec"; exit 1
fi
echo "convert.sh : toutes les vérifications passent"
