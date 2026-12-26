#!/usr/bin/env bash
# Lance les suites de tests et sort avec 1 dès qu'une échoue.
# Hors ligne par défaut : sont sautées la partie « vrai docling » de convert_test.sh (quelques
# minutes, et environ 2 Go à télécharger la première fois) et la partie « vrai Quartz » de
# site_test.sh (un clone et un « npm ci »).
# Usage : tests/run.sh [--docling] [--quartz] [suite...]
#   --docling   lance aussi le vrai docling
#   --quartz    installe aussi le vrai Quartz et construit un site d'essai
#   suite       une suite par son nom, sans « _test.sh » (hooks, convert…) ; toutes par défaut
set -uo pipefail
# -h, --help : l'en-tête de ce fichier, et rien d'autre.
case ${1:-} in -h | --help) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac
cd "$(dirname "$0")/.." || exit 2

export SANS_DOCLING=1 VRAI_QUARTZ=0
while [[ ${1:-} == --* ]]; do
  case $1 in
    --docling) SANS_DOCLING=0 ;;
    --quartz) VRAI_QUARTZ=1 ;;
    *) echo "option inconnue : $1 (voir tests/run.sh --help)" >&2; exit 2 ;;
  esac
  shift
done
suites=("$@")
if [[ $# -eq 0 ]]; then
  for t in tests/*_test.sh; do
    t=${t##*/}
    suites+=("${t%_test.sh}")
  done
fi
for suite in "${suites[@]}"; do
  [[ -f tests/${suite}_test.sh ]] || { echo "suite inconnue : $suite (voir tests/*_test.sh)" >&2; exit 2; }
done

sortie=$(mktemp "${TMPDIR:-/tmp}/tests-run.XXXXXX")
trap 'rm -f "$sortie"' EXIT
echecs=()
for suite in "${suites[@]}"; do
  debut=$SECONDS
  if bash "tests/${suite}_test.sh" >"$sortie" 2>&1; then
    echo "ok     $suite ($((SECONDS - debut)) s)"
    # Ce qu'une suite n'a pas vérifié se voit même quand elle passe.
    grep -E '^ignoré|sautée' "$sortie" | sed 's/^/       /'
  else
    echo "ÉCHEC  $suite ($((SECONDS - debut)) s)"
    sed 's/^/       /' "$sortie"
    echecs+=("$suite")
  fi
done

if ((${#echecs[@]})); then
  echo "${#echecs[@]} suite(s) en échec sur ${#suites[@]} : ${echecs[*]}"
  exit 1
fi
echo "${#suites[@]} suite(s), toutes passent"
