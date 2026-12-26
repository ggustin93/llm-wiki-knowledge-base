#!/usr/bin/env bash
# Test de scripts/new-kb.sh. Lançable seul : tests/new_kb_test.sh
# Les bases sont créées dans un dossier temporaire ; ce repo n'est jamais modifié.
# Requiert git ; les autres tests, relancés dans la base créée, ont leurs propres prérequis.
# Sans -e : une vérification en échec est comptée par check() et le test continue.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/new-kb-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fails=0
# Git hermétique : ni la config (signature, hooks, exclusions) ni l'identité de la machine.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid

check() { # check "description" commande...
  local what=$1; shift
  "$@" >/dev/null 2>&1 || { echo "ÉCHEC : $what"; fails=$((fails + 1)); }
}
absent()   { [[ ! -e "$1" ]]; }
same()     { [[ "$1" == "$2" ]]; }
sort_avec() { local attendu=$1; shift; "$@"; (($? == attendu)); } # sort_avec <code> commande...
refused()   { local code=$1; shift; sort_avec "$code" bash "$repo/scripts/new-kb.sh" "$@"; }
headings() { grep '^## ' "$1" | tr '\n' '|'; }

# La liste de l'outillage n'existe qu'à un endroit : new-kb.sh.
outillage=()
while IFS= read -r chemin; do outillage+=("$chemin"); done \
  < <(bash "$repo/scripts/new-kb.sh" --list-tooling 2>/dev/null)

# Généricité : l'outillage ne nomme aucun projet. Les mots propres au projet ne s'écrivent pas
# ici : ils sont dans raw/termes-prives.txt, local et hors git, une expression régulière étendue
# par ligne (« # » pour un commentaire). Comme la liste des noms connus, il se lit dans la copie de
# travail principale : un worktree lié n'a pas de raw/. Sans lui, le contrôle est sauté, et le dit.
# Seule exception, au mot près : la plateforme citée parmi d'autres exemples.
commun=$(cd "$repo" && cd "$(git rev-parse --git-common-dir 2>/dev/null)" 2>/dev/null && pwd -P)
termes=$(dirname "${commun:-$repo/.git}")/raw/termes-prives.txt
motif=$(grep -v -e '^#' -e '^[[:space:]]*$' "$termes" 2>/dev/null | paste -sd'|' -)
[[ -n $motif ]] || echo "ignoré : généricité (aucun mot dans $termes)"
exemple='(Share''Point, Drive, dossier…)'
generique() { # generique "description" <dépôt> [chemins...]
  [[ -n $motif ]] || return 0
  local what=$1 depot=$2 trouve rc restes; shift 2
  trouve=$(git -C "$depot" grep -n -i -E "$motif" -- "$@" 2>&1); rc=$?
  restes=$(printf '%s\n' "$trouve" | sed "s/$exemple//g" | grep -i -E "$motif")
  # git grep sort avec 1 quand il ne trouve rien ; au-delà, il n'a rien vérifié.
  if ((rc > 1)) || [[ -n $restes ]]; then
    echo "ÉCHEC : $what"; printf '%s\n' "${restes:-$trouve}"; fails=$((fails + 1))
  fi
}
check "outillage : liste non vide" test "${#outillage[@]}" -gt 0
generique "généricité : outillage de ce repo" "$repo" ${outillage[@]+"${outillage[@]}"} README.md

# --- Création, avec un chemin relatif au dossier courant ----------------------
kb="$tmp/ma base"
(cd "$tmp" && bash "$repo/scripts/new-kb.sh" "ma base" demo) >"$tmp/stdout" 2>&1
check "création : réussit" same $? 0

for f in AGENTS.md CLAUDE.md quartz.config.yaml .gitignore docs/agents/issue-tracker.md \
         PROJECT.md kb.env wiki/index.md wiki/log.md scripts/templates/PROJECT.md; do
  check "arborescence : $f" test -f "$kb/$f"
done
for f in scripts/new-kb.sh scripts/setup.sh scripts/site.sh scripts/convert.sh tests/new_kb_test.sh; do
  check "arborescence : $f exécutable" test -x "$kb/$f"
done

# Tout l'outillage versionné ici arrive à l'identique.
while IFS= read -r -d '' f; do
  check "outillage copié : $f" cmp "$repo/$f" "$kb/$f"
done < <(git -C "$repo" ls-files -z -- ${outillage[@]+"${outillage[@]}"})
generique "généricité : base créée, en entier" "$kb"
check "CLAUDE.md importe le schéma et le contexte" \
  same "$(tr '\n' ' ' <"$kb/CLAUDE.md")" "@AGENTS.md @PROJECT.md "

# --- Instance vierge ----------------------------------------------------------
for f in GLOSSARY.md docs/adr docs/research .scratch raw/originals raw/annuaire.md site README.md; do
  check "instance : pas de $f" absent "$kb/$f"
done
# La liste des noms connus naît vide et hors git : sans elle, les hooks refuseraient tout commit
# avant la première conversion.
check "instance : la liste des noms connus, seule sous raw/" \
  same "$(cd "$kb" && find raw -type f)" raw/md/noms-connus.txt
check "instance : liste des noms connus vide" bash -c '[[ ! -s "$1" ]]' _ "$kb/raw/md/noms-connus.txt"
check "instance : raw/ hors git" same "$(git -C "$kb" status --porcelain --ignored | grep -c '^!! raw/$')" 1
check "instance : PROJECT.md est le modèle" cmp "$kb/PROJECT.md" "$repo/scripts/templates/PROJECT.md"
check "instance : .kbignore est le modèle" cmp "$kb/.kbignore" "$repo/scripts/templates/kbignore"
check "instance : .kbignore commenté, sans aucun motif" \
  bash -c 'grep -q "^#" "$1" && ! grep -qv -e "^#" -e "^$" "$1"' _ "$kb/.kbignore"
check "instance : kb.env porte le nom" grep -qx "KB_NAME=demo" "$kb/kb.env"
check "instance : OCR_LANG vide par défaut" grep -qx "OCR_LANG=" "$kb/kb.env"
env_initial=$(cat "$kb/kb.env" 2>/dev/null)
check "instance : wiki/ réduit à l'index et au journal" \
  same "$(cd "$kb/wiki" 2>/dev/null && find . -type f | LC_ALL=C sort | tr '\n' ' ')" "./index.md ./log.md "
check "instance : rubriques de l'index" \
  same "$(headings "$kb/wiki/index.md")" "## Projet|## Acteurs|## Concepts|## Sources ingérées|"
check "instance : index sans page" bash -c '! grep -q "^- " "$1"' _ "$kb/wiki/index.md"
check "instance : journal sans entrée" bash -c '! grep -q "^## " "$1"' _ "$kb/wiki/log.md"

# --- Dépôt git ----------------------------------------------------------------
check "git : dépôt propre à la base" test -d "$kb/.git"
check "git : un seul commit" same "$(git -C "$kb" rev-list --count HEAD 2>/dev/null)" 1
check "git : rien hors du commit" same "$(git -C "$kb" status --porcelain 2>&1)" ""
check "étapes suivantes : PROJECT.md" grep -q 'PROJECT.md' "$tmp/stdout"
check "étapes suivantes : setup.sh" grep -q 'scripts/setup.sh' "$tmp/stdout"
check "étapes suivantes : sources" grep -q 'raw/originals' "$tmp/stdout"

# --- Refus --------------------------------------------------------------------
head=$(git -C "$kb" rev-parse HEAD 2>/dev/null)
check "second appel : refusé" refused 1 "$kb" autre
check "second appel : kb.env intact" same "$(cat "$kb/kb.env" 2>/dev/null)" "$env_initial"
check "second appel : aucun commit" same "$(git -C "$kb" rev-parse HEAD 2>/dev/null)" "$head"
mkdir "$tmp/occupe" && echo x >"$tmp/occupe/.cache"
check "dossier avec un fichier caché : refusé" refused 1 "$tmp/occupe" demo
check "dossier occupé : intact" same "$(ls -A "$tmp/occupe")" ".cache"
check "cible qui est un fichier : refusée" refused 1 "$tmp/occupe/.cache" demo
# kb.env est chargé par le shell et le nom préfixe des collections qmd.
for nom in '' 'a b' 'x;touch pwn' '$(id)' '-n' 'Majuscule'; do
  check "nom « $nom » : refusé" refused 2 "$tmp/refus" "$nom"
done
check "nom refusé : rien de créé" absent "$tmp/refus"
check "argument manquant : refusé" refused 2 "$tmp/refus"

# Le script ne crée que la cible : ainsi, après un échec, il peut retirer tout ce qu'il a créé.
check "parent absent : refusé" refused 1 "$tmp/absent/cible" demo
check "parent absent : dit pourquoi" bash -c 'grep -q "dossier parent" <<<"$1"' \
  _ "$(bash "$repo/scripts/new-kb.sh" "$tmp/absent/cible" demo 2>&1)"
check "parent absent : rien de créé" absent "$tmp/absent"

mkdir "$tmp/vide"
check "dossier vide existant : accepté" bash "$repo/scripts/new-kb.sh" "$tmp/vide" demo

# --- Échec en cours de route : rien à moitié fait, la relance reste possible ----
# Sans identité : ni variables GIT_*, ni configuration, HOME vide.
mkdir "$tmp/maison" "$tmp/prevu-vide"
sans_identite() {
  env -u GIT_AUTHOR_NAME -u GIT_AUTHOR_EMAIL -u GIT_COMMITTER_NAME -u GIT_COMMITTER_EMAIL -u EMAIL \
    HOME="$tmp/maison" GIT_CONFIG_GLOBAL=/dev/null bash "$repo/scripts/new-kb.sh" "$@"
}
# Signature impossible : l'identité est là, c'est le commit lui-même qui échoue.
printf '[commit]\n\tgpgsign = true\n[gpg]\n\tprogram = false\n' >"$tmp/signature.gitconfig"
sans_signature() { GIT_CONFIG_GLOBAL="$tmp/signature.gitconfig" bash "$repo/scripts/new-kb.sh" "$@"; }

check "sans identité git : refusé" sort_avec 1 sans_identite "$tmp/cible" demo
check "sans identité git : dit quoi configurer" \
  bash -c 'grep -q "git config --global user.email" <<<"$1"' _ "$(sans_identite "$tmp/cible" demo 2>&1)"
check "sans identité git : cible retirée" absent "$tmp/cible"
check "sans identité git, dossier vide : refusé" sort_avec 1 sans_identite "$tmp/prevu-vide" demo
check "sans identité git, dossier vide : laissé là, vide" \
  bash -c '[[ -d "$1" && -z $(ls -A "$1") ]]' _ "$tmp/prevu-vide"
check "commit impossible : le code de git remonte" sort_avec 128 sans_signature "$tmp/cible" demo
check "commit impossible : cible retirée" absent "$tmp/cible"
check "commit impossible, dossier vide : échec" sort_avec 128 sans_signature "$tmp/prevu-vide" demo
check "commit impossible, dossier vide : laissé là, vide" \
  bash -c '[[ -d "$1" && -z $(ls -A "$1") ]]' _ "$tmp/prevu-vide"
check "après un échec, la relance réussit" bash "$repo/scripts/new-kb.sh" "$tmp/cible" demo

# --- Une base remplie ne transmet rien de son instance ------------------------
mkdir -p "$kb/docs/adr" "$kb/docs/research" "$kb/.scratch/sujet" "$kb/raw/originals" "$kb/site"
for f in PROJECT.md GLOSSARY.md wiki/index.md wiki/log.md wiki/page.md docs/adr/0001.md docs/research/note.md \
         .scratch/sujet/spec.md raw/originals/secret.txt raw/annuaire.md site/page.html .kbignore; do
  echo "MARQUEUR-INSTANCE" >>"$kb/$f"
done
# Aucune conversion n'a tourné : ce commit passe les hooks avec la liste de noms née vide.
check "base remplie : commit de l'instance, sans conversion" \
  bash -c 'git -C "$1" add -A && git -C "$1" commit -qm instance' _ "$kb"
# Un fichier non versionné posé dans l'outillage (brouillon, note privée) ne part pas non plus.
echo "MARQUEUR-INSTANCE" >"$kb/docs/agents/brouillon.md"
check "base remplie : en crée une autre" bash "$kb/scripts/new-kb.sh" "$tmp/fille" fille
check "base fille : aucun contenu d'instance" \
  bash -c '[[ -d "$1" ]] && ! grep -rq --exclude-dir=.git --exclude=new_kb_test.sh MARQUEUR-INSTANCE "$1"' _ "$tmp/fille"
check "base fille : pas d'annuaire" absent "$tmp/fille/raw/annuaire.md"
check "base fille : son propre nom" grep -qx "KB_NAME=fille" "$tmp/fille/kb.env"

# --- Les autres tests passent dans la base créée ------------------------------
for t in "$tmp/fille"/tests/*[_.]test.sh; do
  [[ -f "$t" && ${t##*/} != new_kb_test.sh ]] || continue
  echo "dans la base créée : ${t##*/}"
  # Sans le vrai docling : convert_test.sh le lance déjà une fois depuis ce repo.
  SANS_DOCLING=1 bash "$t" >"$tmp/sous-test" 2>&1 || { cat "$tmp/sous-test"; check "base créée : ${t##*/}" false; }
done
[[ -f "$tmp/fille/tests/convert_test.sh" ]] || echo "ignoré : tests/convert_test.sh absent de ce repo"
if [[ -f "$tmp/fille/scripts/lint-wiki.sh" ]]; then
  check "base créée : le wiki vierge est sain" bash "$tmp/fille/scripts/lint-wiki.sh"
fi

if ((fails)); then
  echo "--- sortie de new-kb.sh"; cat "$tmp/stdout" 2>/dev/null
  echo "$fails vérification(s) en échec"; exit 1
fi
echo "new-kb.sh : toutes les vérifications passent"
