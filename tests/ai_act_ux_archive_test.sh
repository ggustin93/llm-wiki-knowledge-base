#!/usr/bin/env bash
# Compare l'extrait publié à l'archive EUR-Lex réelle, quand elle est sur la machine.
# Elle reste hors dépôt : AI_ACT_UX_DIR, défaut ~/orca/data/ai-act-ux.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ ! -d docs/ai-act-ux ]]; then
  echo "ignoré : pilote AI Act absent (docs/ai-act-ux)"
  exit 0
fi

sortie=$(python3 -I docs/ai-act-ux/extraire.py --verifier 2>&1) || { echo "$sortie"; exit 1; }
if [[ $sortie == *"non comparé à l'archive"* ]]; then
  echo "ignoré : archive EUR-Lex absente, extrait non comparé à sa source"
else
  echo "$sortie"
fi
