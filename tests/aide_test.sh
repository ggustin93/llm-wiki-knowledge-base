#!/usr/bin/env bash
# Test de l'aide des scripts : -h et --help écrivent l'usage sur la sortie standard, sortent avec 0 et
# ne font rien d'autre. Lançable seul : tests/aide_test.sh
# Les scripts sont lancés depuis une base créée sous un dossier temporaire, avec des outils factices
# qui échouent : un script qui ignorerait --help ne peut rien installer.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/aide-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)
fails=0
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid

check() { # check "description" commande...
  local what=$1; shift
  "$@" >/dev/null 2>&1 || { echo "ÉCHEC : $what"; fails=$((fails + 1)); }
}
same() { [[ "$1" == "$2" ]]; }

kb="$tmp/base"
check "new-kb.sh : réussit" bash "$repo/scripts/new-kb.sh" "$kb" demo
mkdir -p "$tmp/faux" "$tmp/nvm" "$tmp/ailleurs"
for outil in node npm npx qmd brew uvx pandoc docker cwebp; do printf '#!/bin/sh\nexit 1\n' >"$tmp/faux/$outil"; done
chmod +x "$tmp/faux"/*
etat() { (cd "$kb" && find . -path ./.git -prune -o -print | LC_ALL=C sort; git config --local --list | LC_ALL=C sort); }
avant=$(etat)

aide() { # aide <description> commande... : usage sur stdout, code 0, rien sur stderr, rien de changé
  local what=$1; shift
  (cd "$tmp/ailleurs" && env PATH="$tmp/faux:$PATH" NVM_DIR="$tmp/nvm" "$@") >"$tmp/out" 2>"$tmp/err"
  check "$what : code 0" same $? 0
  check "$what : usage sur la sortie standard" grep -qi 'usage' "$tmp/out"
  check "$what : rien sur la sortie d'erreur" test ! -s "$tmp/err"
  check "$what : rien de changé dans la base" same "$(etat)" "$avant"
  check "$what : rien d'écrit dans le dossier courant" same "$(ls -A "$tmp/ailleurs")" ""
}
for script in convert.sh new-kb.sh setup.sh site.sh lint-wiki.sh install-hooks.sh; do
  for option in --help -h; do aide "$script $option" bash "$kb/scripts/$script" "$option"; done
done
for script in annuaire.py pages.py sort_images.py totaux_temps.py quartz_ts.py lint_wiki.py; do
  for option in --help -h; do aide "$script $option" python3 -I "$kb/scripts/$script" "$option"; done
done

# Un usage invalide sort avec 2, sur la sortie d'erreur.
invalide() { # invalide <description> commande...
  local what=$1; shift
  (cd "$tmp/ailleurs" && env PATH="$tmp/faux:$PATH" NVM_DIR="$tmp/nvm" "$@") >"$tmp/out" 2>"$tmp/err"
  check "$what : code 2" same $? 2
  check "$what : usage sur la sortie d'erreur" grep -qi 'usage' "$tmp/err"
  check "$what : rien de changé dans la base" same "$(etat)" "$avant"
}
invalide "convert.sh, un seul dossier" bash "$kb/scripts/convert.sh" seul
invalide "new-kb.sh, sans nom" bash "$kb/scripts/new-kb.sh" "$tmp/autre"
invalide "setup.sh, option inconnue" bash "$kb/scripts/setup.sh" --inconnue
invalide "install-hooks.sh, argument en trop" bash "$kb/scripts/install-hooks.sh" trop
invalide "pages.py, sans dossier" python3 -I "$kb/scripts/pages.py"
invalide "sort_images.py, sans dossier" python3 -I "$kb/scripts/sort_images.py"
invalide "quartz_ts.py, sans argument" python3 -I "$kb/scripts/quartz_ts.py"
invalide "annuaire.py, deux dossiers" python3 -I "$kb/scripts/annuaire.py" a b

if ((fails)); then echo "$fails vérification(s) en échec"; exit 1; fi
echo "aide : toutes les vérifications passent"
