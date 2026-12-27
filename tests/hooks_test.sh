#!/usr/bin/env bash
# Test des hooks git pre-commit et pre-push et de leur installation. Lançable seul : tests/hooks_test.sh
# Tout se passe dans des bases créées sous un dossier temporaire ; aucune donnée réelle.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/hooks-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)
fails=0
unset KB_SANS_NOMS
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid

check() { # check "description" commande...
  local what=$1; shift
  "$@" >"$tmp/sortie" 2>&1 || { echo "ÉCHEC : $what"; cat "$tmp/sortie"; fails=$((fails + 1)); }
}
refuse() { # refuse "description" commande... : échoue, et dit donnee-perso
  local what=$1; shift
  if "$@" >"$tmp/sortie" 2>&1 || ! grep -q '^donnee-perso: ' "$tmp/sortie"; then
    echo "ÉCHEC : $what"; cat "$tmp/sortie"; fails=$((fails + 1))
  fi
}
same() { [[ "$1" == "$2" ]]; }

kb="$tmp/ma base"
check "new-kb.sh : réussit" bash "$repo/scripts/new-kb.sh" "$kb" demo
check "new-kb.sh : hooks installés" same "$(git -C "$kb" config --local core.hooksPath)" scripts/hooks
for h in pre-commit pre-push; do check "$h versionné et exécutable" test -x "$kb/scripts/hooks/$h"; done

git init -q --bare -b main "$tmp/distant.git"
git -C "$kb" remote add origin "$tmp/distant.git"
check "push sain : accepté" git -C "$kb" push -q origin main

echo "Anatole de Brumagne" >"$kb/raw/md/noms-connus.txt"
page="$kb/wiki/page été.md"
commit() { git -C "$kb" add -A && git -C "$kb" commit -qm "$1"; }

echo "Rien à signaler, J.S. (équipe Données)." >"$page"
check "commit sain : accepté" commit sain

# Le hook contrôle l'arbre extrait entier, mais seuls les liens sous wiki/ sont interdits.
mkdir -p "$kb/docs"
ln -s ../wiki/index.md "$kb/docs/renvoi"
git -C "$kb" add -- docs/renvoi
check "lien symbolique hors wiki : accepté" git -C "$kb" commit -qm renvoi
ln -s index.md "$kb/wiki/renvoi"
git -C "$kb" add -- wiki/renvoi
if (cd "$kb" && scripts/hooks/pre-commit) >"$tmp/sortie" 2>&1 ||
    ! grep -Fxq 'lien-symbolique: ./wiki/renvoi' "$tmp/sortie"; then
  echo "ÉCHEC : lien symbolique sous wiki non refusé par le hook"
  cat "$tmp/sortie"
  fails=$((fails + 1))
fi
git -C "$kb" reset -q && rm "$kb/wiki/renvoi"
# Le dossier wiki versionné lui-même comme lien, ou écrit autrement sur un disque qui ignore la casse.
for lien in wiki Wiki/annexes; do
  arbre=$(mktemp -d "$tmp/arbre.XXXXXX")
  mkdir -p "$arbre/$(dirname "$lien")" && ln -s "$tmp" "$arbre/$lien"
  (cd "$arbre" && python3 -I "$repo/scripts/lint_wiki.py" --donnees-perso . "$kb/raw/md") >"$tmp/lint" 2>&1
  check "arbre versionné, lien « $lien » : refusé" grep -Fxq "lien-symbolique: ./$lien" "$tmp/lint"
done
# Git versionne le nom d'un lien et le texte de sa cible, même si elle n'existe pas ou est un dossier.
for lien in "cv|../Anatole de Brumagne.pdf" "Anatole de Brumagne|../wiki"; do
  ln -s "${lien#*|}" "$kb/docs/${lien%%|*}"
  refuse "nom connu dans un lien hors wiki (${lien%%|*}) : refusé" commit lien
  cp "$tmp/sortie" "$tmp/lint" # check réécrit « sortie »
  check "nom connu dans un lien : pas réaffiché" bash -c '! grep -q Brumagne "$1"' _ "$tmp/lint"
  git -C "$kb" reset -q && rm "$kb/docs/${lien%%|*}"
done

echo "GSM 0470 12 34 56" >"$page"
refuse "commit avec un numéro : refusé" commit numero
echo "Vu avec Anatole de Brumagne." >"$page"
refuse "commit avec un nom connu : refusé" commit nom

# C'est ce qui est indexé qui compte, pas le fichier de travail.
git -C "$kb" add -A
echo "Corrigé." >"$page"
refuse "donnée indexée mais corrigée sur le disque : refusée" git -C "$kb" commit -qm indexe
git -C "$kb" add -A
echo "x@exemple.org, pas encore indexé" >"$page"
check "donnée non indexée : le commit passe" git -C "$kb" commit -qm propre
git -C "$kb" checkout -q -- .
check "push après commits sains : accepté" git -C "$kb" push -q origin main

# Le push vérifie chaque fichier modifié dans ce qui est poussé.
echo "x@exemple.org" >"$page"
git -C "$kb" add -A && git -C "$kb" commit -qm fuite --no-verify
echo "Autre page saine." >"$kb/wiki/saine.md"
git -C "$kb" add -A && git -C "$kb" commit -qm saine --no-verify # pre-commit relit tout le wiki
refuse "push dont un fichier modifié est fautif : refusé" git -C "$kb" push -q origin main
refuse "push d'une nouvelle branche : refusé" git -C "$kb" push -q origin main:autre
check "le dépôt distant n'a rien reçu" same \
  "$(git -C "$tmp/distant.git" log --all --oneline -S'x@exemple.org' -- wiki | wc -l | tr -d ' ')" 0
git -C "$kb" reset -q --hard HEAD~2

# Une version fautive corrigée par le commit suivant part quand même avec l'historique : le push
# relit chaque commit, et dit comment en sortir.
echo "x@exemple.org" >"$page"
git -C "$kb" add -A && git -C "$kb" commit -qm fuite --no-verify
echo "Corrigé." >"$page"
check "version corrigée par le commit suivant" commit corrige
refuse "push d'une version intermédiaire fautive : refusé" git -C "$kb" push -q origin main
cp "$tmp/sortie" "$tmp/refus" # check() réécrit $tmp/sortie
check "le refus nomme le commit fautif" grep -q "commit $(git -C "$kb" rev-parse --short=7 HEAD~1)" "$tmp/refus"
check "le refus dit comment passer outre" grep -q 'KB_HISTORIQUE=1' "$tmp/refus"
check "le dépôt distant n'a toujours rien reçu" same \
  "$(git -C "$tmp/distant.git" log --all --oneline -S'x@exemple.org' -- wiki | wc -l | tr -d ' ')" 0
git -C "$kb" reset -q --hard HEAD~2

# Un nom ajouté depuis à la liste, qui ne figure que dans une version ancienne : le push vers un
# nouveau dépôt distant le refuse aussi. KB_HISTORIQUE=1, décision de l'humain, ne relit que les
# dernières versions.
echo "Vu avec Lou Quintard." >"$page"
check "avant l'ajout à la liste" commit ancien
echo "Vu avec L.Q." >"$page"
check "version corrigée" commit corrige
echo "Lou Quintard" >>"$kb/raw/md/noms-connus.txt"
git init -q --bare -b main "$tmp/neuf.git"
git -C "$kb" remote add neuf "$tmp/neuf.git"
refuse "push vers un nouveau distant : une version ancienne fautive le refuse" git -C "$kb" push -q neuf main
check "KB_HISTORIQUE=0 : toujours refusé" bash -c '! KB_HISTORIQUE=0 git -C "$1" push -q neuf main' _ "$kb"
check "KB_HISTORIQUE=1 : les dernières versions seules" env KB_HISTORIQUE=1 git -C "$kb" push -q neuf main
# Une page inchangée dans ce qui est poussé n'est pas relue.
echo "Anatole Ancienpage" >"$kb/wiki/ancienne.md"
check "page ancienne" commit ancienne
check "page ancienne poussée" git -C "$kb" push -q neuf main
echo "Anatole Ancienpage" >>"$kb/raw/md/noms-connus.txt"
echo "Suite." >>"$page"
git -C "$kb" add -A && git -C "$kb" commit -qm suite --no-verify # pre-commit, lui, la relit
check "push : la page non modifiée n'est pas relue" git -C "$kb" push -q neuf main
git -C "$kb" rm -q "wiki/ancienne.md" && git -C "$kb" commit -qm retrait --no-verify
check "push d'une suppression : acceptée" git -C "$kb" push -q neuf main
# origin n'a pas encore le commit « ancien », dont le nom est entré depuis dans la liste.
check "push vers origin, dernières versions seules : accepté" env KB_HISTORIQUE=1 git -C "$kb" push -q origin main

# Fusion sans pre-commit : c'est pre-push qui l'arrête.
git -C "$kb" checkout -qb cote
echo "GSM 0470 12 34 56" >"$kb/wiki/cote.md"
git -C "$kb" add -A && git -C "$kb" commit -qm cote --no-verify
git -C "$kb" checkout -q main
check "fusion fautive : passe sans pre-commit" git -C "$kb" merge -q --no-ff --no-edit cote
refuse "push de la fusion : refusé" git -C "$kb" push -q origin main
git -C "$kb" reset -q --hard HEAD~1

# --- Hors du wiki aussi : notes, tickets, relais ; pas les fixtures fictives de tests/ -----
mkdir -p "$kb/docs/notes" "$kb/.scratch/sujet"
echo "Contact : x@exemple.org" >"$kb/docs/notes/réunion.md"
refuse "adresse dans une note : commit refusé" commit note
git -C "$kb" reset -q && rm "$kb/docs/notes/réunion.md"
echo "Vu avec Anatole de Brumagne." >"$kb/.scratch/sujet/ticket.md"
refuse "nom connu dans un ticket : commit refusé" commit ticket
git -C "$kb" reset -q && rm "$kb/.scratch/sujet/ticket.md"
echo 'From: Anatole de Brumagne <x@exemple.org>' >"$kb/tests/fixture.eml"
check "fixture fictive sous tests/ : commit accepté" commit fixture
echo "GSM 0470 12 34 56" >"$kb/HANDOFF.md"
git -C "$kb" add -A && git -C "$kb" commit -qm relais --no-verify
refuse "numéro dans un fichier hors wiki : push refusé" git -C "$kb" push -q origin main
git -C "$kb" reset -q --hard HEAD~1

# --- Worktree lié, sans raw/ : la liste vient de la copie de travail principale ---------
wt="$tmp/un worktree"
check "worktree : créé" git -C "$kb" worktree add -q "$wt" -b lie
echo "Vu avec Anatole de Brumagne." >"$wt/wiki/lie.md"
git -C "$wt" add -A
refuse "worktree : nom connu refusé" git -C "$wt" commit -qm nom
echo "Vu avec A.B." >"$wt/wiki/lie.md"
git -C "$wt" add -A
check "worktree : commit sain accepté" git -C "$wt" commit -qm sain

# --- Sans liste : refus clair, sauf renoncement explicite ---------------------
mv "$kb/raw/md/noms-connus.txt" "$tmp/liste"
sans_liste() { # sans_liste "description" commande... : échoue en disant quoi faire
  local what=$1; shift
  if "$@" >"$tmp/sortie" 2>&1 || ! grep -q 'noms-connus.txt' "$tmp/sortie" \
    || ! grep -q 'KB_SANS_NOMS=1' "$tmp/sortie"; then
    echo "ÉCHEC : $what"; cat "$tmp/sortie"; fails=$((fails + 1))
  fi
}
for dossier in "$kb" "$wt"; do
  echo "Suite." >>"$dossier/wiki/lie.md"
  git -C "$dossier" add -A
  sans_liste "sans liste : commit refusé" git -C "$dossier" commit -qm sans
  check "KB_SANS_NOMS=0 : toujours refusé" bash -c '! KB_SANS_NOMS=0 git -C "$1" commit -qm sans' _ "$dossier"
done
sans_liste "sans liste : push refusé" git -C "$wt" push -q origin lie
check "KB_SANS_NOMS=1 : commit accepté" env KB_SANS_NOMS=1 git -C "$wt" commit -qm sans
check "KB_SANS_NOMS=1 : push accepté" env KB_SANS_NOMS=1 git -C "$wt" push -q origin lie
echo "GSM 0470 12 34 56" >>"$wt/wiki/lie.md"
git -C "$wt" add -A
refuse "KB_SANS_NOMS=1 : les autres motifs restent bloqués" env KB_SANS_NOMS=1 git -C "$wt" commit -qm numero
mv "$tmp/liste" "$kb/raw/md/noms-connus.txt"
git -C "$kb" reset -q --hard

check "suppression d'une branche distante : acceptée" bash -c '
  git -C "$1" push -q origin origin/main:refs/heads/jetable && git -C "$1" push -q origin :jetable' _ "$kb"

# --- L'annuaire local (noms complets) n'entre jamais dans git ------------------
refus_annuaire() { # refus_annuaire "description" commande...
  local what=$1; shift
  if "$@" >"$tmp/sortie" 2>&1 || ! grep -q '^annuaire: ' "$tmp/sortie"; then
    echo "ÉCHEC : $what"; cat "$tmp/sortie"; fails=$((fails + 1))
  fi
}
echo "Tableau sans nom connu." >"$kb/raw/annuaire.md"
check "annuaire sous raw/ : ignoré par git" same "$(git -C "$kb" status --porcelain)" ""
check "commit avec l'annuaire en place : accepté" git -C "$kb" commit -qm vide --allow-empty
for chemin in annuaire.md wiki/annuaire.md "docs/mes notes/Annuaire.MD" wiki/annuaire.md.bak \
  "annuaire copie.md" "wiki/annuaire (2).md" "annuaire 2.md" "annuaire copy 3.md" "annuaire copie (2).md" \
  "annuaire(1).md" "annuaire - Copie.md" .annuaire.md.tmp annuaire.md~; do
  mkdir -p "$kb/$(dirname "$chemin")"
  cp "$kb/raw/annuaire.md" "$kb/$chemin"
  git -C "$kb" add -A
  refus_annuaire "commit de « $chemin » : refusé" git -C "$kb" commit -qm annuaire
  git -C "$kb" reset -q && rm "$kb/$chemin"
done
git -C "$kb" add -f raw/annuaire.md
refus_annuaire "annuaire ajouté de force depuis raw/ : refusé" git -C "$kb" commit -qm force
git -C "$kb" reset -q
for page in "annuaire des services" "annuaire 2025 bilan" "annuaire 2025" "annuaire (2025)" \
  "annuaire copie conforme" "mon annuaire"; do
  echo "Une page sur les annuaires." >"$kb/wiki/$page.md"
done
check "des pages qui parlent d'annuaires : acceptées" commit services
# Au push, toute version compte : la retirer ensuite ne l'efface pas de l'historique.
git -C "$kb" checkout -qb fuite
cp "$kb/raw/annuaire.md" "$kb/annuaire.md"
git -C "$kb" add -A && git -C "$kb" commit -qm ajout --no-verify
refus_annuaire "push de l'annuaire : refusé" git -C "$kb" push -q origin fuite
git -C "$kb" rm -q annuaire.md && git -C "$kb" commit -qm retrait --no-verify
refus_annuaire "push après son retrait : toujours refusé" git -C "$kb" push -q origin fuite
git -C "$kb" checkout -q main && git -C "$kb" branch -qD fuite

# --- raw/ et les listes locales n'entrent jamais dans git ----------------------
hors_git() { # hors_git "description" commande...
  local what=$1; shift
  if "$@" >"$tmp/sortie" 2>&1 || ! grep -q '^hors-git: ' "$tmp/sortie"; then
    echo "ÉCHEC : $what"; cat "$tmp/sortie"; fails=$((fails + 1))
  fi
}
source_forcee="raw/md/Anatole de Brumagne.md"
echo "Texte d'une source." >"$kb/$source_forcee"
git -C "$kb" add -f "$source_forcee"
hors_git "fichier ajouté de force sous raw/ : commit refusé" git -C "$kb" commit -qm force
cp "$tmp/sortie" "$tmp/refus"
check "le chemin sous raw/ n'est pas réaffiché" bash -c '! grep -q Brumagne "$1"' _ "$tmp/refus"
git -C "$kb" reset -q
for chemin in noms-connus.txt "docs/mes notes/noms-connus.txt.bak" wiki/termes-prives.txt; do
  mkdir -p "$kb/$(dirname "$chemin")"
  echo "Sans nom." >"$kb/$chemin"
  git -C "$kb" add -A
  hors_git "commit de « $chemin » : refusé" git -C "$kb" commit -qm liste
  git -C "$kb" reset -q && rm "$kb/$chemin"
done
# Les mêmes fonctions, appelées seules : la casse et les noms de copie ne font pas passer.
appel() { # appel <chemin> <fonction de commun.sh> : lui donne ce chemin à lire, dans un sous-shell
  (cd "$kb" && source scripts/hooks/commun.sh && printf '%s\0' "$1" | "$2")
}
for chemin in "Raw/x.md" raw "docs/Noms-Connus.TXT" "termes-prives 2.txt" "termes-prives copie.txt" \
  "wiki/Termes-Prives.txt" .noms-connus.txt.swp "noms-connus (1).txt"; do
  hors_git "refuser_hors_git « $chemin »" appel "$chemin" refuser_hors_git
done
for chemin in wiki/rawdata.md "wiki/noms connus du projet.md" docs/termes.txt tests/raw/x.md; do
  check "refuser_hors_git laisse passer « $chemin »" appel "$chemin" refuser_hors_git
done
# Une erreur du filtre n'est pas prise pour « rien à vérifier ».
filtre_casse() { (cd "$kb" && source scripts/hooks/commun.sh && hors_controle='(' && printf 'a\0' | hors_du_controle); }
check "hors_du_controle : aucun chemin retenu n'est pas une erreur" appel tests/a hors_du_controle
echoue() { ! "$@"; }
check "hors_du_controle : une erreur de grep remonte" echoue filtre_casse

# Au push, toute version compte, comme pour l'annuaire.
git -C "$kb" checkout -qb force
git -C "$kb" add -f "$source_forcee" && git -C "$kb" commit -qm ajout --no-verify
hors_git "push d'un fichier sous raw/ : refusé" git -C "$kb" push -q origin force
git -C "$kb" rm -q --cached "$source_forcee" && git -C "$kb" commit -qm retrait --no-verify
hors_git "push après son retrait : toujours refusé" git -C "$kb" push -q origin force
git -C "$kb" checkout -q main && git -C "$kb" branch -qD force
rm "$kb/$source_forcee"

# --- install-hooks.sh : relançable, et il n'écrase pas un réglage existant ----
check "relance : sans effet" bash "$kb/scripts/install-hooks.sh"
git -C "$kb" config core.hooksPath mes-hooks
check "autre core.hooksPath : échec" bash -c '! bash "$1/scripts/install-hooks.sh"' _ "$kb"
check "autre core.hooksPath : laissé tel quel" same "$(git -C "$kb" config core.hooksPath)" mes-hooks

# --- setup.sh installe les hooks (outils simulés ; rien n'est installé ni indexé) ---
clone="$tmp/clone"
git clone -q "$tmp/distant.git" "$clone"
mkdir -p "$tmp/faux" "$tmp/nvm"
echo 'nvm() { :; }' >"$tmp/nvm/nvm.sh"
for outil in node brew uvx cwebp; do printf '#!/bin/sh\nexit 0\n' >"$tmp/faux/$outil"; done
# Les deux clones partagent le même index, comme deux bases sur la même machine.
export QMD_TEST="$tmp/index"
mkdir "$QMD_TEST"
cat >"$tmp/faux/qmd" <<'QMD'
#!/bin/sh
set -eu
if [ "$1" = collection ] && [ "$2" = show ]; then
  if [ ! -f "$QMD_TEST/$3" ]; then
    echo "Collection not found: $3" >&2
    exit "${QMD_TEST_CODE_ABSENCE:-1}"
  fi
  cat "$QMD_TEST/$3"
  if [ -f "$QMD_TEST/$3.erreur" ]; then
    cat "$QMD_TEST/$3.erreur" >&2
    exit 1
  fi
  exit 0
fi
echo "$*" >>"$QMD_TEST/ecritures"
case "$1" in
  collection)
    [ "$2" = add ] && [ "$4" = --name ] && [ "$#" -eq 5 ] || exit 2
    [ ! -e "$QMD_TEST/$5" ] || exit 1
    # setup.sh utilise toujours le même motif par défaut.
    chemin=$(cd "$3" && pwd -P)
    if grep -Fxq "  Path: $chemin" "$QMD_TEST"/*; then exit 1; fi
    echo "  Path: $chemin" >"$QMD_TEST/$5" ;;
  context)
    [ "$2" = add ] || exit 2
    nom=${3#qmd://}
    echo "  Contexts: 1" >>"$QMD_TEST/${nom%/}" ;;
  update|embed) ;;
  *) exit 2 ;;
esac
QMD
printf '#!/bin/sh\necho pptx\n' >"$tmp/faux/pandoc"
printf '#!/bin/sh\nexit 0\n' >"$clone/scripts/site.sh"
chmod +x "$tmp/faux"/* "$clone/scripts/site.sh"
check "clone : sans hooks au départ" same "$(git -C "$clone" config core.hooksPath)" ""
check "setup.sh : réussit" env PATH="$tmp/faux:$PATH" NVM_DIR="$tmp/nvm" bash "$clone/scripts/setup.sh"
check "setup.sh : hooks installés" same "$(git -C "$clone" config --local core.hooksPath)" scripts/hooks

# Les hooks d'abord : un prérequis manquant ne laisse pas la base sans protection.
clone2="$tmp/clone2"
git clone -q "$tmp/distant.git" "$clone2"
cp "$clone/scripts/site.sh" "$clone2/scripts/site.sh"
mkdir -p "$tmp/sans-pandoc" "$tmp/vieux-node" "$tmp/sans-nvm"
cp "$tmp/faux"/* "$tmp/sans-pandoc/" && printf '#!/bin/sh\nexit 0\n' >"$tmp/sans-pandoc/pandoc"
setup() { # setup <dossier d'outils factices> <NVM_DIR> <clone>
  env PATH="$1:$PATH" NVM_DIR="$2" bash "$3/scripts/setup.sh" >"$tmp/setup.out" 2>&1
}
check "setup.sh sans pandoc : échoue" echoue setup "$tmp/sans-pandoc" "$tmp/nvm" "$clone2"
check "setup.sh sans pandoc : le dit" grep -q 'pandoc' "$tmp/setup.out"
check "setup.sh sans pandoc : hooks installés quand même" \
  same "$(git -C "$clone2" config --local core.hooksPath)" scripts/hooks

# Node : celui du PATH convient s'il a la bonne version, sans nvm (Homebrew, fnm, paquet système).
check "setup.sh, Node du PATH et pas de nvm : réussit" setup "$tmp/faux" "$tmp/sans-nvm" "$clone"
cp "$tmp/faux"/* "$tmp/vieux-node/" && printf '#!/bin/sh\nexit 1\n' >"$tmp/vieux-node/node"
check "setup.sh, Node trop ancien et pas de nvm : échoue" echoue setup "$tmp/vieux-node" "$tmp/sans-nvm" "$clone2"
check "setup.sh, Node trop ancien : le dit" grep -q 'Node' "$tmp/setup.out"
# Python : la version annoncée est vérifiée, pas seulement la présence de python3.
mkdir "$tmp/vieux-python"
cp "$tmp/faux"/* "$tmp/vieux-python/"
printf '#!/bin/sh\ncase "$*" in *version_info*) exit 1 ;; esac\nexec "%s" "$@"\n' "$(command -v python3)" \
  >"$tmp/vieux-python/python3"
chmod +x "$tmp/vieux-python/python3"
check "setup.sh, Python trop ancien : échoue" echoue setup "$tmp/vieux-python" "$tmp/nvm" "$clone2"
check "setup.sh, Python trop ancien : le dit" grep -q 'python3, version 3\.9 ou plus' "$tmp/setup.out"

# --- Deux bases de même KB_NAME : aucune écriture dans l'index en cas de collision ----
check "setup.sh : wiki du premier clone" grep -Fx "  Path: $clone/wiki" "$QMD_TEST/demo-wiki"
check "setup.sh : sources du premier clone" grep -Fx "  Path: $clone/raw/md" "$QMD_TEST/demo-sources"
check "setup.sh : relance sans recréer les collections ni leurs contextes" \
  same "$(grep -c ' add ' "$QMD_TEST/ecritures")" 4
printf '  Path: %s/wiki\n' "$clone" >"$QMD_TEST/demo-wiki"
check "setup.sh : reprise après un ajout de contexte interrompu" setup "$tmp/faux" "$tmp/nvm" "$clone"
check "setup.sh : contexte manquant rétabli" grep -Fx '  Contexts: 1' "$QMD_TEST/demo-wiki"
for collection in demo-wiki demo-sources; do
  dossier=wiki
  if [[ $collection == demo-sources ]]; then
    # Si le wiki est déjà au bon endroit, seule la seconde vérification peut détecter le conflit.
    printf '  Path: %s/wiki\n  Contexts: 1\n' "$clone2" >"$QMD_TEST/demo-wiki"
    dossier=raw/md
  fi
  : >"$QMD_TEST/ecritures"
  check "collision $collection : setup.sh échoue" echoue setup "$tmp/faux" "$tmp/nvm" "$clone2"
  check "collision $collection : collection et chemin signalés" grep -F "$collection indexe « $clone/$dossier »" "$tmp/setup.out"
  check "collision $collection : changement de nom proposé" grep -F 'KB_NAME dans kb.env' "$tmp/setup.out"
  check "collision $collection : retrait si périmée proposé" grep -E 'retirer .*périmée' "$tmp/setup.out"
  check "collision $collection : ni modification, ni update, ni embed" test ! -s "$QMD_TEST/ecritures"
done

check "collision sources : retrait du wiki de cette base avant renommage" \
  grep -F "retirer d'abord demo-wiki si elle indexe cette base" "$tmp/setup.out"

# Cas d'une précédente installation interrompue : ni ajout de contexte ni création du wiki.
for etat in "sans contexte" "absente"; do
  if [[ $etat == "sans contexte" ]]; then
    printf '  Path: %s/wiki\n' "$clone2" >"$QMD_TEST/demo-wiki"
  else
    rm -f "$QMD_TEST/demo-wiki"
  fi
  : >"$QMD_TEST/ecritures"
  check "wiki $etat, sources prises : refus" echoue setup "$tmp/faux" "$tmp/nvm" "$clone2"
  check "wiki $etat, sources prises : aucune écriture" test ! -s "$QMD_TEST/ecritures"
done

# qmd peut échouer après avoir affiché le chemin. Le wiki absent ne doit pas être créé.
echo "Erreur SQLite sur les sources" >"$QMD_TEST/demo-sources.erreur"
: >"$QMD_TEST/ecritures"
check "show en erreur après Path : refus" echoue setup "$tmp/faux" "$tmp/nvm" "$clone2"
check "show en erreur après Path : cause affichée" grep -F 'Erreur SQLite sur les sources' "$tmp/setup.out"
check "show en erreur après Path : aucune écriture" test ! -s "$QMD_TEST/ecritures"
rm -f "$QMD_TEST/demo-sources.erreur" "$QMD_TEST/demo-wiki"

: >"$QMD_TEST/ecritures"
QMD_TEST_CODE_ABSENCE=2 check "absence avec un autre code : refus" echoue setup "$tmp/faux" "$tmp/nvm" "$clone"
check "absence avec un autre code : aucune écriture" test ! -s "$QMD_TEST/ecritures"

# Un changement de format ne justifie pas le retrait d'une collection.
echo '  Directory: /wiki' >"$QMD_TEST/demo-wiki"
: >"$QMD_TEST/ecritures"
check "Path illisible : refus" echoue setup "$tmp/faux" "$tmp/nvm" "$clone"
check "Path illisible : sortie incomprise signalée" grep -F 'sortie de qmd' "$tmp/setup.out"
check "Path illisible : aucun conseil de retrait" echoue grep -F 'retirer' "$tmp/setup.out"
check "Path illisible : aucune écriture" test ! -s "$QMD_TEST/ecritures"

# Deux chemins peuvent désigner le même dossier, même sur un volume sensible à la casse.
ln -s "$clone/wiki" "$tmp/alias wiki"
printf '  Path: %s/alias wiki\n  Contexts: 1\n' "$tmp" >"$QMD_TEST/demo-wiki"
check "wiki par lien symbolique : accepté" setup "$tmp/faux" "$tmp/nvm" "$clone"

check "qmd factice : nom déjà pris" echoue "$tmp/faux/qmd" collection add "$clone2/wiki" --name demo-wiki
check "qmd factice : dossier et motif déjà pris" echoue "$tmp/faux/qmd" collection add "$clone/raw/md" --name autre

# --- pre-push : l'état du serveur, les erreurs de git, les chemins des refus -----------------
kb3="$tmp/base trois"
check "troisième base : créée" bash "$repo/scripts/new-kb.sh" "$kb3" demo
git init -q --bare -b main "$tmp/trois.git"
git -C "$kb3" remote add origin "$tmp/trois.git"
check "troisième base : premier push" git -C "$kb3" push -q origin main
commit3() { git -C "$kb3" add -A && git -C "$kb3" commit -qm "$1"; }

# Un fichier remplacé par un dossier du même nom n'est pas une version fautive.
echo "Une note." >"$kb3/wiki/sujet"
check "fichier : commit" commit3 fichier
rm "$kb3/wiki/sujet" && mkdir "$kb3/wiki/sujet" && echo "Une note." >"$kb3/wiki/sujet/page.md"
check "fichier remplacé par un dossier : commit" commit3 dossier
check "fichier remplacé par un dossier : push accepté" git -C "$kb3" push -q origin main

# Une erreur de git n'est pas prise pour « ce fichier n'existe plus » : le hook s'arrête.
echo "Suite." >>"$kb3/wiki/sujet/page.md"
check "page saine : commit" commit3 suite
mkdir "$tmp/git-casse"
printf '#!/bin/sh\ncase " $* " in *" cat-file "*|*" ls-tree "*) exit 128 ;; esac\nexec "%s" "$@"\n' "$(command -v git)" \
  >"$tmp/git-casse/git"
chmod +x "$tmp/git-casse/git"
pre_push() { # pre_push <dossier d'outils en tête du PATH> : le hook, pour main vers une branche neuve
  (cd "$kb3" && printf 'refs/heads/main %s refs/heads/neuve %040d\n' "$(git rev-parse HEAD)" 0 \
    | PATH="$1:$PATH" bash scripts/hooks/pre-push origin "$tmp/trois.git")
}
mkdir "$tmp/git-sain"
check "pre-push appelé seul, git sain : accepte" pre_push "$tmp/git-sain"
check "pre-push, git en erreur : refuse" echoue pre_push "$tmp/git-casse"

# Le serveur, pas la copie locale de ses références : un dépôt distant recréé vide reçoit tout
# l'historique, que le hook relit donc en entier.
echo "GSM 0470 12 34 56" >"$kb3/wiki/sujet/page.md"
git -C "$kb3" add -A && git -C "$kb3" commit -qm fuite --no-verify
echo "Corrigé." >"$kb3/wiki/sujet/page.md"
check "version corrigée : commit" commit3 corrige
git -C "$kb3" update-ref refs/remotes/origin/main HEAD # comme après un push vers l'ancien dépôt
rm -rf "$tmp/trois.git" && git init -q --bare -b main "$tmp/trois.git"
refuse "dépôt distant recréé vide : l'historique est relu, la version fautive refusée" \
  git -C "$kb3" push -q origin main
check "dépôt distant recréé vide : rien n'est parti" \
  same "$(git -C "$tmp/trois.git" for-each-ref | wc -l | tr -d ' ')" 0

# Un refus ne réaffiche pas le chemin : un dossier peut porter un nom.
for cas in "docs/Anatole de Brumagne/noms-connus.txt:refuser_hors_git" "docs/Anatole de Brumagne/annuaire.md:refuser_annuaire"; do
  check "${cas##*:} refuse" echoue appel "${cas%%:*}" "${cas##*:}"
  appel "${cas%%:*}" "${cas##*:}" >"$tmp/refus" 2>&1 # check écrit dans $tmp/sortie
  check "${cas##*:} : le chemin n'est pas réaffiché" bash -c '! grep -q Brumagne "$1"' _ "$tmp/refus"
  check "${cas##*:} : dit comment trouver le fichier" grep -q 'git ls-files' "$tmp/refus"
done

if ((fails)); then echo "$fails vérification(s) en échec"; exit 1; fi
echo "hooks : toutes les vérifications passent"
