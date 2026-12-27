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

# Vérifier les deux noms avant toute écriture : sinon un conflit sur les sources laisserait
# le wiki d'une base associé aux sources d'une autre.
lire_collection() { # <nom> <dossier> <nom de l'autre collection>
  local infos chemin code
  # Une erreur de lecture peut survenir même après l'affichage du chemin.
  infos=$(qmd collection show "$1" 2>&1) || {
    code=$?
    # Seule cette réponse vaut absence ; un avertissement de Node peut l'accompagner.
    if [[ $code == 1 && $infos == *"Collection not found: $1"* ]]; then return 0; fi
    printf 'Erreur : qmd collection show %s (code %s)\n%s\n' "$1" "$code" "$infos" >&2
    return "$code"
  }
  # ponytail: on lit la sortie de « qmd collection show » destinée à l'humain (lignes « Path: » et
  # « Contexts: ») ; limite : un changement de format. Passer à sa sortie JSON si qmd en offre une.
  chemin=$(sed -n 's/^ *Path: *//p' <<<"$infos")
  if [[ -z $chemin ]]; then
    echo "Erreur : sortie de qmd incomprise pour la collection $1 (champ Path: absent ou vide)." >&2
    return 1
  fi
  # La casse et les liens symboliques peuvent donner plusieurs chemins au même dossier.
  if [[ $chemin != "$racine/$2" && ! $chemin -ef "$racine/$2" ]]; then
    echo "Erreur : la collection $1 indexe « $chemin » au lieu de « $racine/$2 »." >&2
    echo "Changer KB_NAME dans kb.env (retirer d'abord $3 si elle indexe cette base) ou retirer $1 si elle est périmée." >&2
    return 1
  fi
  printf '%s\n' "$infos"
}

collection() { # <nom> <dossier> <infos> <contexte>
  if [[ -z $3 ]]; then
    qmd collection add "$racine/$2" --name "$1"
  else
    echo "collection $1 : déjà présente, laissée telle quelle"
  fi
  # Vérifié à chaque passage : un ajout qui a échoué est repris. Sans contexte, qmd n'affiche
  # pas la ligne « Contexts: » du tout.
  if ! grep -qE '^ *Contexts: *[1-9]' <<<"$3"; then
    qmd context add "qmd://$1/" "$4"
  fi
}

wiki=$(lire_collection "$KB_NAME-wiki" wiki "$KB_NAME-sources")
sources=$(lire_collection "$KB_NAME-sources" raw/md "$KB_NAME-wiki")
collection "$KB_NAME-wiki" wiki "$wiki" "Wiki de la base $KB_NAME : pages rédigées et sourcées, source de vérité"
collection "$KB_NAME-sources" raw/md "$sources" "Sources de la base $KB_NAME converties en Markdown (brutes)"

# ponytail: update et embed portent sur tout l'index de la machine, donc aussi sur les autres
# bases ; passer à un index par base (qmd init) si cela devient lent ou gênant.
qmd update
qmd embed

# --- Interface web -------------------------------------------------------------
scripts/site.sh --prepare

echo "Prêt. Interface web : scripts/site.sh (http://localhost:8080)."
