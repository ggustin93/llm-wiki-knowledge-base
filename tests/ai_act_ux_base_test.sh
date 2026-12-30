#!/usr/bin/env bash
# Le wiki AI Act publié (docs/ai-act-ux/base) : ses pages contre les conversions, refaites à chaque
# passage dans un dossier temporaire. Ni réseau, ni qmd.
set -euo pipefail
cd "$(dirname "$0")/.."

# Une base créée par new-kb.sh reçoit les tests sans le pilote.
if [[ ! -d docs/ai-act-ux ]]; then
  echo "ignoré : pilote AI Act absent (docs/ai-act-ux)"
  exit 0
fi

publiee=docs/ai-act-ux/base
# raw/ est ignoré par Git : créé ici, il manquerait aux autres sans que rien ne le dise.
[[ ! -e $publiee/raw ]] || { echo "$publiee/raw ne se publie pas"; exit 1; }

tmp=$(mktemp -d "${TMPDIR:-/tmp}/ai-act-ux-base.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
cp -R "$publiee" "$tmp/base" # un lien symbolique reste un lien, que les contrôles refusent
echo "KB_NAME=ai-act" >"$tmp/base/kb.env" # la conversion n'écrit que dans une base
# Le lint lit les sections attendues dans le gabarit voisin : cette base, en anglais, traduit le sien.
cp -R scripts "$tmp/scripts"
sed -e 's/^## Résumé$/## Summary/' -e 's/^## Points clés$/## Key points/' -e 's/^## Termes$/## Terms/' \
  -e 's/^## Acteurs cités$/## Actors mentioned/' -e 's/^## Décisions et dates$/## Decisions and dates/' \
  -e 's/^## Images retenues$/## Images retained/' \
  scripts/templates/page-source.md >"$tmp/scripts/templates/page-source.md"

python3 -I docs/ai-act-ux/convertir.py "$tmp/base"
"$tmp/scripts/lint-wiki.sh" "$tmp/base/wiki" "$tmp/base/raw/md"
"$tmp/scripts/lint-wiki.sh" --donnees-perso "$tmp/base" "$tmp/base/raw/md"
sortie=$(python3 -I docs/ai-act-ux/citations.py "$tmp/base") || { echo "$sortie"; exit 1; }
echo "$sortie"
if grep -E '^(passage non cité|paragraphe sans citation)' <<<"$sortie"; then
  echo "wiki publié : passage que rien ne cite ou paragraphe sans citation"
  exit 1
fi
