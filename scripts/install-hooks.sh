#!/usr/bin/env bash
# Active les hooks git versionnés (scripts/hooks/). Appelé par setup.sh et new-kb.sh ; relançable.
# Usage : scripts/install-hooks.sh
set -euo pipefail
# -h, --help : l'en-tête de ce fichier, et rien d'autre.
case ${1:-} in -h | --help) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac
[[ $# -eq 0 ]] || { echo "usage : scripts/install-hooks.sh" >&2; exit 2; }
cd "$(dirname "$0")/.."
actuel=$(git config --local core.hooksPath || true)
if [[ -n $actuel && $actuel != scripts/hooks ]]; then
  echo "hooks non installés : core.hooksPath vaut déjà « $actuel ». Les données personnelles ne sont" \
    "pas bloquées tant que ces hooks n'appellent pas ceux de scripts/hooks/." >&2
  exit 1
fi
git config core.hooksPath scripts/hooks
