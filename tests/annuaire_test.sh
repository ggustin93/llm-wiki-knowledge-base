#!/usr/bin/env bash
# Test de scripts/annuaire.py. Lançable seul : tests/annuaire_test.sh
# Les e-mails passent par la vraie conversion ; tout est fabriqué dans un dossier temporaire, avec des
# noms inventés. Requiert python3.
set -uo pipefail
scripts=$(cd "$(dirname "$0")/.." && pwd)/scripts
tmp=$(mktemp -d "${TMPDIR:-/tmp}/annuaire-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
raw="$tmp/ma base/raw"
fiche="$raw/annuaire.md"
fails=0
export KBIGNORE="$tmp/kbignore" OCR_LANG=""
unset FORCE PDF_FULL_PAGE DOCLING_TIMEOUT

check() { # check "description" commande...
  local what=$1; shift
  "$@" >/dev/null 2>&1 || { echo "ÉCHEC : $what"; fails=$((fails + 1)); }
}
has()    { grep -qF -- "$2" "$1"; }
hasnt()  { [[ -f "$1" ]] && ! grep -qF -- "$2" "$1"; }
absent() { [[ ! -e "$1" ]]; }
ligne()  { grep -qxF -- "$1" "$fiche"; }
generer() { python3 -I "$scripts/annuaire.py" "$raw" >"$tmp/sortie" 2>&1; }
mode() { python3 -c 'import os, sys; print(oct(os.stat(sys.argv[1]).st_mode & 0o777))' "$1"; }
prive()  { [[ $(mode "$1") == 0o600 ]]; }
convertir() { bash "$scripts/convert.sh" "$raw/originals" "$raw/md" >/dev/null 2>&1; }
courriel() { # courriel <fichier> <de> <à>
  printf 'From: %s\nTo: %s\nSubject: Point\nDate: Mon, 02 Mar 2026 10:00:00 +0100\n\nVoici le point.\n' \
    "$2" "$3" >"$1"
}
remplir() { # remplir <nom> <colonne> <valeur> : comme une édition à la main
  python3 -I - "$fiche" "$@" <<'PY'
import sys
path, name, column, value = sys.argv[1:]
lines = open(path, encoding="utf-8").read().split("\n")
header = None
for i, line in enumerate(lines):
    cells = [c.strip() for c in line.strip("|").split("|")]
    if header is None and "Nom" in cells:
        header = cells
    elif header and line.startswith("|") and cells[header.index("Nom")] == name:
        cells[header.index(column)] = value
        lines[i] = "| " + " | ".join(cells) + " |"
open(path, "w", encoding="utf-8").write("\n".join(lines))
PY
}

mkdir -p "$raw/originals/WP1"
check "sans conversion : refusé" bash -c '! python3 -I "$1" "$2"' _ "$scripts/annuaire.py" "$raw"
check "sans conversion : rien d'écrit" absent "$fiche"

# --- Génération -------------------------------------------------------------
courriel "$raw/originals/WP1/point.eml" 'Basile Quenouille <basile.quenouille@alpha.example>' \
  '"Ferrandin, Lou" <lou.ferrandin@beta.example>'
echo "Présents : QUENOUILLE Basile et son équipe." >"$raw/originals/WP1/pv.md"
check "conversion des fixtures" convertir
check "e-mail converti sans nom complet" hasnt "$raw/md/WP1/point.md" Quenouille
umask 022
check "génération : réussit" generer
check "génération : lisible par son seul propriétaire" prive "$fiche"
check "génération : désignation complète rappelée" has "$fiche" "« B.Q. (Données), architecte, Alpha »"
check "génération : en-tête" ligne \
  "| Forme dans le wiki | Initiales | Nom | Organisation | Équipe | Rôle | Domaine | Documents |"
check "génération : domaine et documents (e-mail et texte)" ligne \
  "| B.Q. | B.Q. | Basile Quenouille |  |  |  | alpha.example | WP1/point ; WP1/pv |"
check "génération : « Nom, Prénom »" ligne \
  "| L.F. | L.F. | Lou Ferrandin |  |  |  | beta.example | WP1/point |"

# --- Colonnes complétées à la main ------------------------------------------
check "édition" remplir "Basile Quenouille" "Équipe" "Données"
check "édition" remplir "Basile Quenouille" "Rôle" "architecte \\| référent"
check "édition" remplir "Lou Ferrandin" "Organisation" "Beta"
printf '\nNote à moi : à relire.\n' >>"$fiche"
echo "Revu par Lou Ferrandin." >"$raw/originals/WP1/revue.md"
check "reconversion" convertir
chmod 644 "$fiche"
check "mise à jour : réussit" generer
check "mise à jour : droits resserrés" prive "$fiche"
check "mise à jour : rôle et équipe gardés" ligne \
  "| B.Q. | B.Q. | Basile Quenouille |  | Données | architecte \\| référent | alpha.example | WP1/point ; WP1/pv |"
check "mise à jour : organisation gardée, document ajouté" ligne \
  "| L.F. | L.F. | Lou Ferrandin | Beta |  |  | beta.example | WP1/point ; WP1/revue |"
check "mise à jour : texte libre gardé" ligne "Note à moi : à relire."
cp "$fiche" "$tmp/avant"
check "relance : réussit" generer
check "relance : fichier identique" cmp "$tmp/avant" "$fiche"

# --- Homonymes d'initiales, dans un e-mail venu d'un zip ---------------------
mkdir "$tmp/zip"
courriel "$tmp/zip/suite.eml" 'Bérénice Quartz <berenice.quartz@gamma.example>' \
  'Basile Quenouille <basile.quenouille@alpha.example>'
check "zip" python3 -I -c \
  'import sys, zipfile; zipfile.ZipFile(sys.argv[1], "w").write(sys.argv[2], "suite.eml")' \
  "$raw/originals/WP1/envoi.zip" "$tmp/zip/suite.eml"
check "conversion du zip" convertir
check "homonymes : réussit" generer
check "homonymes : signalés" has "$tmp/sortie" "homonymes : B.Q."
check "homonymes : la forme ne suffit pas" has "$tmp/sortie" "suivies du rôle ou de l'équipe, et de l'organisation"
check "homonymes : forme avec l'équipe" ligne \
  "| B.Q. (Données) | B.Q. | Basile Quenouille |  | Données | architecte \\| référent | alpha.example | WP1/envoi/suite ; WP1/point ; WP1/pv |"
check "homonymes : forme changée signalée" has "$tmp/sortie" "forme changée : « B.Q. » → « B.Q. (Données) »"
check "homonymes : sans équipe, à préciser" ligne \
  "| à préciser | B.Q. | Bérénice Quartz |  |  |  | gamma.example | WP1/envoi/suite |"
check "homonymes : à préciser signalé" has "$tmp/sortie" "à préciser"
check "sortie : aucun nom complet" bash -c '! grep -qiE "quenouille|quartz|ferrandin" "$1"' _ "$tmp/sortie"
check "édition" remplir "Bérénice Quartz" "Équipe" "Données"
check "même équipe : réussit" generer
check "même équipe : le rôle départage" has "$fiche" "| B.Q. (Données, architecte \\| référent) |"
check "même équipe sans rôle : à préciser" has "$fiche" "| à préciser | B.Q. | Bérénice Quartz |"
check "édition" remplir "Bérénice Quartz" "Équipe" "Achats"
check "équipes distinctes : réussit" generer
check "équipes distinctes : Basile" has "$fiche" "| B.Q. (Données) | B.Q. | Basile Quenouille |"
check "équipes distinctes : Bérénice" has "$fiche" "| B.Q. (Achats) | B.Q. | Bérénice Quartz |"
check "équipes distinctes : plus rien à préciser" hasnt "$tmp/sortie" "à préciser"

# --- Liste : exclusion et personne saisie dans l'annuaire seul ----------------
echo "- Ferrandin Lou" >>"$raw/md/noms-connus.txt"
printf '| | | Maé Oriol | Delta | | | | |\n' >"$tmp/rangee"
python3 -I - "$fiche" "$tmp/rangee" <<'PY'
import sys
lines = open(sys.argv[1], encoding="utf-8").read().split("\n")
last = max(i for i, line in enumerate(lines) if line.startswith("|"))
lines.insert(last + 1, open(sys.argv[2], encoding="utf-8").read().rstrip("\n"))
open(sys.argv[1], "w", encoding="utf-8").write("\n".join(lines))
PY
check "liste : réussit" generer
check "nom exclu : ligne gardée et marquée, colonnes saisies comprises" ligne \
  "| exclue | L.F. | Lou Ferrandin | Beta |  |  | beta.example |  |"
check "nom exclu : signalé" has "$tmp/sortie" "exclue(s) par noms-connus.txt, ligne gardée : L.F."
cp "$fiche" "$tmp/avant"
check "nom exclu, relance : réussit" generer
check "nom exclu, relance : fichier identique" cmp "$tmp/avant" "$fiche"
check "nom exclu, relance : plus signalé" hasnt "$tmp/sortie" "ligne gardée"
echo "- Quartz Bérénice" >>"$raw/md/noms-connus.txt"
check "homonyme exclu : réussit" generer
check "homonyme exclu : ne compte plus" has "$fiche" "| B.Q. | B.Q. | Basile Quenouille |"
check "homonyme exclu : équipe gardée" has "$fiche" "| exclue | B.Q. | Bérénice Quartz |  | Achats |"
grep -vxF -e "- Ferrandin Lou" -e "- Quartz Bérénice" "$raw/md/noms-connus.txt" >"$tmp/liste"
cp "$tmp/liste" "$raw/md/noms-connus.txt"
check "exclusion levée : réussit" generer
check "exclusion levée : ligne rétablie" ligne \
  "| L.F. | L.F. | Lou Ferrandin | Beta |  |  | beta.example | WP1/point ; WP1/revue |"
check "saisie à la main : gardée" ligne "| M.O. | M.O. | Maé Oriol | Delta |  |  |  |  |"
check "saisie à la main : à ajouter à la liste" has "$tmp/sortie" "absente(s) de noms-connus.txt"

# --- Un fichier qu'il ne sait pas relire en entier n'est pas réécrit ----------
refus() { # refus "description"
  cp "$fiche" "$tmp/avant"
  check "$1 : refusé" bash -c '! python3 -I "$1" "$2"' _ "$scripts/annuaire.py" "$raw"
  check "$1 : intact" cmp "$tmp/avant" "$fiche"
}
cp "$fiche" "$tmp/bonne"
printf '\n| B.Q. | B.Q. | Personne détachée du tableau | | | | | |\n' >>"$fiche"
refus "ligne de tableau détachée"
sed 's/| Données |/| Données | de trop |/' "$tmp/bonne" >"$fiche"
refus "ligne à une cellule de trop"
cp "$tmp/bonne" "$fiche"
grep -F "Basile Quenouille" "$tmp/bonne" >"$tmp/double"
python3 -I - "$fiche" "$tmp/double" <<'PY'
import sys
text = open(sys.argv[1], encoding="utf-8").read()
row = open(sys.argv[2], encoding="utf-8").read()
open(sys.argv[1], "w", encoding="utf-8").write(text.replace(row, row + row))
PY
refus "personne en double"
echo "Des notes sans tableau." >"$fiche"
refus "fichier sans tableau"

if ((fails)); then echo "--- dernière sortie"; cat "$tmp/sortie"; echo "$fails vérification(s) en échec"; exit 1; fi
echo "annuaire : toutes les vérifications passent"
