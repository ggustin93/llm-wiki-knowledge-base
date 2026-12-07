#!/usr/bin/env bash
# Active les hooks git versionnés (scripts/hooks/). Appelé par setup.sh et new-kb.sh ; relançable.
set -euo pipefail
cd "$(dirname "$0")/.."
actuel=$(git config --local core.hooksPath || true)
if [[ -n $actuel && $actuel != scripts/hooks ]]; then
  echo "hooks non installés : core.hooksPath vaut déjà « $actuel ». Les données personnelles ne sont" \
    "pas bloquées tant que ces hooks n'appellent pas ceux de scripts/hooks/." >&2
  exit 1
fi
git config core.hooksPath scripts/hooks
