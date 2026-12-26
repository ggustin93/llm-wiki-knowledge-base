#!/usr/bin/env bash
# Test de scripts/site.sh : installation de Quartz reprise après un échec, écoute limitée à
# 127.0.0.1, préparation sans serveur. Lançable seul : tests/site_test.sh
# Hors ligne : git, node, npm et npx sont des outils factices, aucun Quartz n'est téléchargé.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/site-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)
fails=0
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=test@example.invalid

check() { # check "description" commande...
  local what=$1; shift
  "$@" >/dev/null 2>&1 || { echo "ÉCHEC : $what"; fails=$((fails + 1)); }
}
same() { [[ "$1" == "$2" ]]; }
absent() { [[ ! -e $1 && ! -L $1 ]]; }

kb="$tmp/base"
check "new-kb.sh : réussit" bash "$repo/scripts/new-kb.sh" "$kb" demo

# --- Outils factices ----------------------------------------------------------
# git clone écrit un Quartz réduit aux lignes que site.sh retouche ; npm et npx notent leurs appels.
faux="$tmp/faux" journal="$tmp/journal"
mkdir -p "$faux" "$tmp/nvm"
: >"$journal"
cat >"$faux/git" <<'EOF'
#!/bin/sh
[ "$1" = clone ] || exit 1
for cible; do :; done
echo "git $*" >>"$JOURNAL"
[ -z "${CLONE_ECHEC:-}" ] || { mkdir -p "$cible"; exit 1; }
mkdir -p "$cible/quartz/cli" "$cible/quartz/styles" "$cible/content" "$cible/.git"
if [ -n "${QUARTZ_CHANGE:-}" ]; then
  echo 'server.listen({ port: argv.port })' >"$cible/quartz/cli/handlers.js"
else
  printf '%s\n' '    server.listen(argv.port)' \
    '    const wss = new WebSocketServer({ port: argv.wsPort })' >"$cible/quartz/cli/handlers.js"
fi
EOF
cat >"$faux/npm" <<'EOF'
#!/bin/sh
echo "npm $* dans $(basename "$PWD")" >>"$JOURNAL"
[ -z "${NPM_ECHEC:-}" ]
EOF
cat >"$faux/npx" <<'EOF'
#!/bin/sh
echo "npx $*" >>"$JOURNAL"
EOF
printf '#!/bin/sh\nexit "${NODE_ECHEC:-0}"\n' >"$faux/node" # 0 : la version convient
chmod +x "$faux"/*

site() { # site [variables…] -- [arguments de site.sh] : sortie dans $tmp/sortie, code dans $code
  local env=()
  while [[ $1 != -- ]]; do env+=("$1"); shift; done
  shift
  env ${env[@]+"${env[@]}"} JOURNAL="$journal" NVM_DIR="$tmp/nvm" PATH="$faux:$PATH" \
    bash "$kb/scripts/site.sh" "$@" >"$tmp/sortie" 2>&1
  code=$?
}
appels() { grep -c -- "$1" "$journal" || true; }

# --- Sans Node : rien n'est installé ------------------------------------------
site NODE_ECHEC=1 -- --prepare
check "sans Node : échoue" same "$code" 1
check "sans Node : le dit" grep -q 'Node' "$tmp/sortie"
check "sans Node : aucun clone" same "$(appels '^git clone')" 0

# --- Installation interrompue : la relance reprend tout -------------------------
site NPM_ECHEC=1 -- --prepare
check "npm ci en échec : échoue" test "$code" -ne 0
check "npm ci en échec : pas de site/ à moitié installé" absent "$kb/site"
check "npm ci en échec : npm lancé hors de site/" same "$(appels '^npm ci .* dans site$')" 0

site CLONE_ECHEC=1 -- --prepare
check "clone en échec : échoue" test "$code" -ne 0
check "clone en échec : pas de site/" absent "$kb/site"

: >"$journal"
site -- --prepare
check "relance : réussit" same "$code" 0
check "relance : site/ installé" test -d "$kb/site/quartz"
check "relance : plus de dossier partiel" absent "$kb/site.partiel"
check "relance : un seul clone, un seul npm ci" same "$(appels '^git clone')$(appels '^npm ci')" 11
check "site.partiel ignoré par git" git -C "$kb" check-ignore -q site.partiel/fichier
check "base propre pour git" same "$(git -C "$kb" status --porcelain)" ""

# --- Ce que la préparation pose -------------------------------------------------
h="$kb/site/quartz/cli/handlers.js"
check "écoute HTTP sur 127.0.0.1" grep -qF 'server.listen(argv.port, "127.0.0.1")' "$h"
check "écoute WebSocket sur 127.0.0.1" grep -qF '{ port: argv.wsPort, host: "127.0.0.1" }' "$h"
check "content pointe vers le wiki" same "$(readlink "$kb/site/content")" ../wiki
check "contenu d'origine de Quartz retiré" test -f "$kb/site/content/index.md"
check "config de la base liée" same "$(readlink "$kb/site/quartz.config.yaml")" ../quartz.config.yaml
check "quartz.ts écrit" test -s "$kb/site/quartz.ts"
check "plugins installés d'après la config" grep -qx 'npx quartz plugin install --from-config' "$journal"
check "--prepare : pas de serveur" same "$(appels '^npx quartz build')" 0

# --- Déjà installé : ni clone ni npm ci, et les retouches se refont sans dégât ---
: >"$journal"
site -- --port 8081
check "site installé : réussit" same "$code" 0
check "site installé : ni clone ni npm ci" same "$(appels '^git clone')$(appels '^npm ci')" 00
check "serveur lancé avec les options passées" grep -qx 'npx quartz build --serve --port 8081' "$journal"
check "retouche d'écoute appliquée une seule fois" same "$(grep -c '127.0.0.1' "$h")" 2

# --- Quartz changé : la retouche d'écoute impossible arrête tout -----------------
rm -rf "$kb/site"
: >"$journal"
site QUARTZ_CHANGE=1 -- --prepare
check "Quartz changé : échoue" same "$code" 1
check "Quartz changé : le dit" grep -q '127.0.0.1\|loopback' "$tmp/sortie"
check "Quartz changé : aucun serveur, aucun plugin" same "$(appels '^npx')" 0

if ((fails)); then echo "site : $fails échec(s)"; exit 1; fi
echo "site : toutes les vérifications passent"
