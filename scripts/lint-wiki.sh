#!/usr/bin/env bash
# Vérifie la santé du wiki sourcé : liens, orphelins, index, frontmatter, sources.
# Usage : scripts/lint-wiki.sh [--lot <préfixe>]… [--donnees-perso] [dossier_wiki] [dossier_conversions]
#   --lot : limite source-sans-page et source-disparue aux conversions sous ce préfixe de raw/md/.
#   --donnees-perso : seuls les contrôles donnee-perso et lien-symbolique.
#   défauts : wiki/ et raw/md/, résolus depuis le dossier courant (pas depuis la racine du repo).
# Une ligne par problème sur stdout, préfixée par sa catégorie :
#   lien-mort, orpheline, hors-index, frontmatter, source-sans-page, source-disparue, sections,
#   donnee-perso, lien-symbolique
# Codes de sortie : 0 wiki sain, 1 au moins un problème, 2 usage invalide
#   (par exemple, lot sans conversion ou dossier wiki introuvable). Un dossier de conversions
#   absent n'est pas une erreur : c'est une note sur la sortie d'erreur.
set -euo pipefail
here=$(cd "$(dirname "$0")/.." && pwd)

# Les dossiers passés en argument sont résolus avant de changer de dossier,
# pour que les chemins relatifs venant d'un autre répertoire restent valides.
args=()
lot=0
for arg in "$@"; do
  # La valeur de --lot est un préfixe sous raw/md/, pas un chemin du dossier courant.
  if ((lot)); then args+=("$arg"); lot=0; continue; fi
  case "$arg" in
    --lot) args+=("$arg"); lot=1 ;;
    -*) args+=("$arg") ;;
    *)
      if [ -d "$arg" ]; then
        args+=("$(cd "$arg" && pwd)")
      elif [ -d "$(dirname "$arg")" ]; then
        args+=("$(cd "$(dirname "$arg")" && pwd)/$(basename "$arg")")
      else
        args+=("$arg")
      fi
      ;;
  esac
done

cd "$here"
exec python3 -I scripts/lint_wiki.py ${args[@]+"${args[@]}"}
