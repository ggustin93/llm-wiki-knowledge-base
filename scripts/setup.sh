#!/usr/bin/env bash
# Prépare la machine pour cette base : prérequis, recherche qmd, interface web.
# Idempotent : relancé, il garde ce qui existe et ne supprime aucune collection.
# Usage : scripts/setup.sh
set -euo pipefail
# -h, --help : l'en-tête de ce fichier, et rien d'autre.
case ${1:-} in -h | --help) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac
[[ $# -eq 0 ]] || { echo "usage : scripts/setup.sh" >&2; exit 2; }
cd "$(dirname "$0")/.."
racine=$(pwd -P)

[[ -f kb.env ]] || { echo "kb.env introuvable : il doit définir KB_NAME." >&2; exit 1; }
source ./kb.env
: "${KB_NAME:?kb.env doit définir KB_NAME}"

# --- Hooks git, d'abord : aucune donnée personnelle ne part dans le wiki versionné -------
# Ils ne demandent que git et python3 : un autre prérequis manquant ne laisse pas la base sans eux.
git --version >/dev/null 2>&1 && scripts/install-hooks.sh

# --- Prérequis : tous vérifiés avant d'installer quoi que ce soit ----------------
manque=()
source scripts/node.sh
# Dans un sous-shell : le PATH de l'appelant, où qmd est peut-être déjà installé, reste intact.
(activer_node) >/dev/null 2>&1 \
  || manque+=("Node $NODE_MAJEURE, version $NODE_MIN ou plus, dans le PATH (Homebrew, fnm, paquet du système) ou par nvm (https://github.com/nvm-sh/nvm) : nvm install $NODE_MAJEURE")
# Commande d'installation proposée pour chaque outil, selon le système.
if [[ $(uname -s) == Darwin ]]; then
  pour_git="xcode-select --install" pour_python="brew install python"
  pour_pandoc="brew install pandoc" pour_uv="brew install uv"
  # Sur macOS, qmd demande le sqlite de Homebrew et non celui du système.
  command -v brew >/dev/null \
    || manque+=('Homebrew : /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"')
  brew list --versions sqlite >/dev/null 2>&1 || manque+=("sqlite de Homebrew : brew install sqlite")
else
  pour_git="sudo apt install git" pour_python="sudo apt install python3"
  # Le pandoc des distributions est souvent trop ancien pour lire les pptx.
  pour_pandoc="le paquet publié sur https://github.com/jgm/pandoc/releases"
  pour_uv="curl -LsSf https://astral.sh/uv/install.sh | sh"
fi
# On les exécute : sans les outils en ligne de commande, macOS laisse à leur place des leurres.
git --version >/dev/null 2>&1 || manque+=("git : $pour_git")
python3 -I -c 'import sys; sys.exit(sys.version_info < (3, 9))' >/dev/null 2>&1 \
  || manque+=("python3, version 3.9 ou plus : $pour_python")
# grep sans -q : il lit toute la liste, donc pandoc n'est pas coupé en cours d'écriture (pipefail).
pandoc --list-input-formats 2>/dev/null | grep -x pptx >/dev/null \
  || manque+=("pandoc, dans une version qui lit les pptx : $pour_pandoc")
command -v uvx >/dev/null || manque+=("uvx : $pour_uv")
if ((${#manque[@]})); then
  echo "Prérequis manquants (les installer, puis relancer scripts/setup.sh) :" >&2
  printf '  - %s\n' "${manque[@]}" >&2
  exit 1
fi

# Facultatif : sans lui, la conversion laisse les images gardées en PNG ou JPEG.
if ! command -v cwebp >/dev/null; then
  if [[ $(uname -s) == Darwin ]]; then pour_webp="brew install webp"; else pour_webp="sudo apt install webp"; fi
  echo "Prérequis facultatif absent : cwebp, pour des images environ quatre fois plus légères ($pour_webp)."
fi

echo "Conversion : à sa première exécution, scripts/convert.sh fait télécharger à docling environ 2 Go" \
  "de dépendances et de modèles."

# --- Recherche qmd -------------------------------------------------------------
# On garde le qmd que le shell de l'appelant trouve déjà : c'est celui que lancera l'agent.
if ! command -v qmd >/dev/null; then
  activer_node
  command -v qmd >/dev/null || npm i -g @tobilu/qmd
fi

mkdir -p raw/originals raw/md

collection() { # collection <nom> <dossier> <contexte>
  local infos chemin
  if infos=$(qmd collection show "$1" 2>/dev/null); then
    echo "collection $1 : déjà présente, laissée telle quelle"
  else
    qmd collection add "$racine/$2" --name "$1"
    infos=$(qmd collection show "$1")
  fi
  # ponytail: on lit la sortie de « qmd collection show » destinée à l'humain (lignes « Path: » et
  # « Contexts: ») ; limite : un changement de format. Passer à sa sortie JSON si qmd en offre une.
  chemin=$(sed -n 's/^ *Path: *//p' <<<"$infos")
  if [[ $chemin != "$racine/$2" ]]; then
    # L'index est global à la machine : deux bases de même KB_NAME se marcheraient dessus.
    # La collection est peut-être celle de l'autre base : on n'y touche pas.
    echo "attention : $1 indexe « $chemin » et non $racine/$2 (KB_NAME déjà pris ?)" >&2
  # Vérifié à chaque passage : un ajout qui a échoué est repris. Sans contexte, qmd n'affiche
  # pas la ligne « Contexts: » du tout.
  elif ! grep -qE '^ *Contexts: *[1-9]' <<<"$infos"; then
    qmd context add "qmd://$1/" "$3"
  fi
}
collection "$KB_NAME-wiki" wiki "Wiki de la base $KB_NAME : pages rédigées et sourcées, source de vérité"
collection "$KB_NAME-sources" raw/md "Sources de la base $KB_NAME converties en Markdown (brutes)"

# ponytail: update et embed portent sur tout l'index de la machine, donc aussi sur les autres
# bases ; passer à un index par base (qmd init) si cela devient lent ou gênant.
qmd update
qmd embed

# --- Interface web -------------------------------------------------------------
scripts/site.sh --prepare

echo "Prêt. Interface web : scripts/site.sh (http://localhost:8080)."
