#!/usr/bin/env bash
# Test de tests/run.sh : le code de sortie agrège celui des suites, et le vrai docling ne se lance
# que sur demande. Lançable seul : tests/run_test.sh
# run.sh est copié sous un dossier temporaire, à côté de suites factices : il ne relance pas les vraies.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/run-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fails=0

check() { # check "description" commande...
  local what=$1; shift
  "$@" >/dev/null 2>&1 || { echo "ÉCHEC : $what"; fails=$((fails + 1)); }
}
same() { [[ "$1" == "$2" ]]; }

mkdir "$tmp/tests"
cp "$repo/tests/run.sh" "$tmp/tests/run.sh"
suite() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$tmp/tests/$1_test.sh"; }
suite verte 'echo "ignoré : un contrôle"; echo "docling=$SANS_DOCLING quartz=$VRAI_QUARTZ" >>"$TRACE"'
suite seconde 'echo "ligne sans intérêt"; echo seconde >>"$TRACE"'
lancer() { TRACE="$tmp/trace" bash "$tmp/tests/run.sh" "$@" >"$tmp/sortie" 2>"$tmp/erreur"; code=$?; }

lancer
check "tout passe : code 0" same "$code" 0
check "tout passe : chaque suite lancée" same "$(tr '\n' ' ' <"$tmp/trace")" "seconde docling=1 quartz=0 "
check "tout passe : un contrôle sauté reste visible" grep -q 'ignoré : un contrôle' "$tmp/sortie"
check "tout passe : le reste de la sortie est tu" bash -c '! grep -q "sans intérêt" "$1"' _ "$tmp/sortie"

: >"$tmp/trace"
lancer --docling verte
check "--docling : le vrai docling est demandé, lui seul" same "$(cat "$tmp/trace")" "docling=0 quartz=0"
: >"$tmp/trace"
lancer --quartz --docling verte
check "--quartz --docling : les deux sont demandés" same "$(cat "$tmp/trace")" "docling=0 quartz=1"
: >"$tmp/trace"
lancer --rapide verte
check "option inconnue : code 2, rien n'est lancé" same "$code$(cat "$tmp/trace")" 2
: >"$tmp/trace"
lancer seconde
check "une suite nommée : elle seule" same "$(cat "$tmp/trace")" seconde

suite rouge 'echo "détail de la panne"; echo rouge >>"$TRACE"; exit 3'
: >"$tmp/trace"
lancer
check "une suite échoue : code 1" same "$code" 1
check "une suite échoue : les suivantes tournent quand même" same "$(tr '\n' ' ' <"$tmp/trace")" "rouge seconde docling=1 quartz=0 "
check "une suite échoue : sa sortie est montrée" grep -q 'détail de la panne' "$tmp/sortie"
check "une suite échoue : elle est nommée" grep -q 'en échec sur 3 : rouge$' "$tmp/sortie"

: >"$tmp/trace"
lancer verte absente
check "suite inconnue : code 2" same "$code" 2
check "suite inconnue : dite sur la sortie d'erreur" grep -q 'absente' "$tmp/erreur"
check "suite inconnue : rien n'est lancé" same "$(cat "$tmp/trace")" ""

lancer --help
check "--help : usage, code 0, rien de lancé" same "$code$(grep -c '^Usage' "$tmp/sortie")$(cat "$tmp/trace")" 01

if ((fails)); then echo "run : $fails échec(s)"; exit 1; fi
echo "run : toutes les vérifications passent"
