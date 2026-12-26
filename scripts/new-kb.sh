#!/usr/bin/env bash
# Crée une base de connaissances vierge avec l'outillage de ce repo.
# Usage : scripts/new-kb.sh <dossier> <nom>
#         scripts/new-kb.sh --list-tooling   (ce qui est copié dans une nouvelle base)
set -euo pipefail
# -h, --help : l'en-tête de ce fichier, et rien d'autre.
case ${1:-} in -h | --help) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac

# La seule liste de l'outillage. Tout le reste appartient à la base : PROJECT.md, kb.env, .kbignore, le wiki,
# GLOSSARY.md, docs/adr/, docs/research/, .scratch/, raw/.
outillage=(AGENTS.md CLAUDE.md scripts tests quartz.config.yaml quartz.custom.scss docs/agents .gitignore)
if [[ ${1:-} == --list-tooling ]]; then
  [[ $# -eq 1 ]] || { echo "usage : $0 --list-tooling" >&2; exit 2; }
  printf '%s\n' "${outillage[@]}"
  exit 0
fi

[[ $# -eq 2 ]] || { echo "usage : $0 <dossier> <nom>" >&2; exit 2; }
dir=$1 name=$2
# Le nom est écrit dans kb.env (chargé par le shell) et préfixe les collections qmd.
[[ $name =~ ^[a-z0-9][a-z0-9_-]*$ ]] \
  || { echo "nom invalide : « $name » (minuscules, chiffres, - et _)" >&2; exit 2; }
refus() { echo "refusé : $dir existe déjà et n'est pas un dossier vide" >&2; exit 1; }
existait=0
if [[ -e $dir ]]; then
  [[ -d $dir ]] || refus
  contenu=$(ls -A -- "$dir") # un dossier illisible arrête ici : il ne passe pas pour vide
  [[ -z $contenu ]] || refus
  existait=1
elif [[ ! -d $(dirname -- "$dir") ]]; then
  echo "refusé : le dossier parent de $dir n'existe pas. Le créer, puis relancer." >&2; exit 1
fi

# Pas de cd vers le repo : <dossier> est relatif au dossier courant de l'appelant.
root=$(cd "$(dirname "$0")/.." && pwd)
((existait)) || mkdir -- "$dir" # sans -p : on ne crée que la cible, que le nettoyage couvre en entier
dir=$(cd -- "$dir" && pwd -P)

# En cas d'échec, la cible revient à son état de départ et la relance reste possible. Tout ce
# qu'elle contient vient de ce script, puisqu'elle était absente ou vide.
nettoyer() {
  local code=$?
  if ((existait)); then find "$dir" -mindepth 1 -delete; else rm -rf -- "$dir"; fi
  exit "$code"
}
trap nettoyer EXIT

# L'identité se vérifie avant toute copie, dans le nouveau dépôt : c'est la configuration que verra
# le commit. useConfigOnly : pas d'identité devinée d'après le nom de la machine.
git -C "$dir" init --quiet -b main
for role in GIT_AUTHOR_IDENT GIT_COMMITTER_IDENT; do
  git -C "$dir" -c user.useConfigOnly=true var "$role" >/dev/null 2>&1 || {
    echo "identité git absente. La configurer, puis relancer :" >&2
    echo '  git config --global user.name "Prénom Nom"' >&2
    echo '  git config --global user.email "<adresse e-mail>"' >&2
    exit 1
  }
done

# L'outillage, et lui seul. On part des fichiers suivis par git : un brouillon ou un fichier
# ignoré posé dans ces dossiers ne part pas dans une autre base.
git -C "$root" ls-files -z -- "${outillage[@]}" | while IFS= read -r -d '' f; do
  mkdir -p "$dir/$(dirname "$f")"
  cp -p "$root/$f" "$dir/$f"
done

# L'instance, vierge : tout vient des modèles.
mkdir -p "$dir/wiki"
cp "$root/scripts/templates/wiki/index.md" "$root/scripts/templates/wiki/log.md" "$dir/wiki/"
cp "$root/scripts/templates/PROJECT.md" "$dir/PROJECT.md"
cp "$root/scripts/templates/kbignore" "$dir/.kbignore"
cat >"$dir/kb.env" <<EOF
KB_NAME=$name
# Langues d'OCR des PDF : codes d'ocrmac séparés par des virgules (macOS), à accorder avec les
# « langues des sources » de PROJECT.md. Vide : réglage par défaut de docling.
OCR_LANG=
EOF
# La liste des noms connus, vide et hors git (raw/ est ignoré) : les hooks refusent tout commit
# sans elle, et une base neuve n'a encore aucun nom à chercher.
mkdir -p "$dir/raw/md"
: >"$dir/raw/md/noms-connus.txt"

git -C "$dir" add -A
git -C "$dir" commit --quiet -m "Nouvelle base de connaissances : $name"
# Après le commit initial, fait des seuls modèles : les suivants passent par les hooks.
bash "$dir/scripts/install-hooks.sh"
trap - EXIT

cat <<EOF
Base « $name » créée dans $dir

Étapes suivantes :
  1. cd "$dir"
  2. remplir PROJECT.md
  3. scripts/setup.sh
  4. déposer les sources dans raw/originals/, puis dire à l'agent : « ingère »
EOF
