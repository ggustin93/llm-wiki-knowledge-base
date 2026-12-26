# shellcheck shell=bash
# Commun aux hooks. À charger avec « source », ne s'exécute pas.
outils=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# La liste des noms connus est hors git, sous raw/md/ de la copie de travail principale : un worktree
# lié n'a pas de raw/. Le dossier git commun est celui de la copie principale.
commun=$(cd "$(git rev-parse --git-common-dir)" && pwd -P)
conversions=$(dirname "$commun")/raw/md

# Hors contrôle : tests/, dont les fixtures sont fictives et contiennent exprès des adresses et des
# numéros. raw/ n'y est pas : rien ne s'y versionne, refuser_hors_git l'arrête avant.
hors_controle='^tests/'
# hors_du_controle : filtre une liste de chemins séparés par des octets nuls.
# grep sort avec 1 quand il ne retient rien : ce n'est pas une erreur. Au-delà, c'en est une.
hors_du_controle() { grep -zEv "$hors_controle" || [[ $? -eq 1 ]]; }

# verifier <arbre ou commit> [<liste de chemins, séparés par des octets nuls>] : donnee-perso sur tous
# ses fichiers versionnés hors tests/, ou seulement sur ceux de la liste.
verifier() {
  local tmp code=0
  # Sans la liste, les noms ne seraient pas cherchés : on refuse, sauf renoncement explicite.
  if [[ ! -f $conversions/noms-connus.txt && ${KB_SANS_NOMS:-} != 1 ]]; then
    echo "liste des noms connus introuvable : $conversions/noms-connus.txt" >&2
    echo "La créer (scripts/convert.sh l'écrit, même vide), ou, pour passer sans chercher les noms," \
      "relancer avec KB_SANS_NOMS=1 (les autres données personnelles restent bloquées)." >&2
    return 1
  fi
  tmp=$(mktemp -d "${TMPDIR:-/tmp}/hook-wiki.XXXXXX")
  mkdir "$tmp/arbre"
  local fichiers=${2:-$tmp/fichiers}
  # Sans liste : tous les fichiers de l'arbre hors contrôle exclu (git archive suivrait export-ignore).
  [[ $# -gt 1 ]] || { git ls-tree -r -z --name-only "$1" | hors_du_controle >"$fichiers"; } || code=1
  # Un index à part : celui du dépôt n'est pas touché.
  ((code)) || (export GIT_INDEX_FILE="$tmp/index"
   git read-tree "$1" && git checkout-index --prefix="$tmp/arbre/" -z --stdin <"$fichiers") || code=1
  ((code)) || (cd "$tmp/arbre" && python3 -I "$outils/lint_wiki.py" --donnees-perso . "$conversions") >&2 \
    || code=1
  rm -rf "$tmp"
  return $code
}

# refuser_hors_git : lit des chemins séparés par des octets nuls, et refuse ce qui ne se versionne
# jamais : tout fichier sous raw/ (sources, conversions, listes locales), même ajouté de force, et les
# copies des listes locales (noms connus, mots propres à la base), où qu'elles soient. Aucun chemin
# n'est réaffiché : un dossier peut porter un nom. Casse ignorée, comme sur un disque qui l'ignore ;
# les copies se reconnaissent comme celles de l'annuaire (« noms-connus 2.txt », « .noms-connus.txt.swp »).
refuser_hors_git() {
  local chemin code=0 sous_raw=0 listes=0
  local motif='^\.?(noms-connus|termes-prives)([^[:alnum:]].*)?\.txt.*$'
  shopt -s nocasematch
  while IFS= read -r -d '' chemin; do
    if [[ $chemin == raw || $chemin == raw/* ]]; then # « raw » seul : un lien versionné vers le dossier
      sous_raw=$((sous_raw + 1))
    elif [[ ${chemin##*/} =~ $motif ]]; then
      listes=$((listes + 1))
    fi
  done
  shopt -u nocasematch
  if ((listes)); then
    echo "hors-git: $listes liste(s) locale(s), noms connus ou mots propres à la base, qui ne se" \
      "versionnent pas (les trouver : git ls-files | grep -iE 'noms-connus|termes-prives')" >&2
    code=1
  fi
  if ((sous_raw)); then
    echo "hors-git: $sous_raw fichier(s) sous raw/, qui ne se versionne jamais" \
      "(les retirer de l'index : git rm -r --cached raw)" >&2
    code=1
  fi
  return $code
}

# refuser_annuaire : lit des chemins séparés par des octets nuls, et refuse l'annuaire local des
# personnes (noms complets, scripts/annuaire.py), ses copies et sauvegardes, où qu'ils soient, y compris
# ajouté de force sous raw/. Sans la liste des noms, il passerait le contrôle donnee-perso. Son chemin
# n'est pas réaffiché : un dossier peut porter un nom.
# Reconnus : annuaire.md suivi de n'importe quoi (.bak, ~) ou précédé d'un point, et les copies
# « annuaire 2.md », « annuaire (2).md », « annuaire copie.md », « annuaire - Copy (2).md »…
# ponytail: reconnu à son nom de fichier ; renommé autrement, copie à une autre extension comprise, il
# n'est arrêté que s'il arrive dans wiki/.
refuser_annuaire() {
  local chemin trouves=0
  local motif='^(\.?annuaire\.md.*|annuaire( -)?( cop(ie|y))?( [0-9]{1,2}| ?\([0-9]{1,2}\))?\.md)$'
  shopt -s nocasematch
  while IFS= read -r -d '' chemin; do
    if [[ ${chemin##*/} =~ $motif ]]; then trouves=$((trouves + 1)); fi
  done
  shopt -u nocasematch
  ((trouves)) || return 0
  echo "annuaire: $trouves fichier(s) : l'annuaire local des personnes ne se versionne pas" \
    "(les trouver : git ls-files | grep -i annuaire)" >&2
  return 1
}
