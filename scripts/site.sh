#!/usr/bin/env bash
# Interface web locale du wiki (Quartz 5) sur http://localhost:8080.
# Seules notre config (quartz.config.yaml) et nos retouches d'affichage (quartz.custom.scss), à la racine, sont versionnées ; site/ est régénéré au besoin.
# Usage : scripts/site.sh [--prepare | options de « quartz build »]
set -euo pipefail
# -h, --help : l'en-tête de ce fichier, et rien d'autre.
case ${1:-} in -h | --help) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac
cd "$(dirname "$0")/.."
QUARTZ_VERSION=v5.4.2

source scripts/node.sh
activer_node || {
  echo "Node $NODE_MAJEURE, version $NODE_MIN ou plus, introuvable dans le PATH comme par nvm" \
    "(détail : scripts/setup.sh)" >&2
  exit 1
}

if [[ ! -d site ]]; then
  # Installé dans site.partiel, renommé une fois complet : un clone ou un « npm ci » interrompu ne
  # laisse pas un site/ à moitié installé, que la relance prendrait pour bon.
  rm -rf site.partiel
  git clone --quiet --depth 1 --branch "$QUARTZ_VERSION" https://github.com/jackyzha0/quartz.git site.partiel
  # Il garde son propre .git : sinon Quartz applique notre .gitignore (qui exclut site/) et ne voit aucune page.
  rm -rf site.partiel/content
  (cd site.partiel && npm ci --silent)
  mv site.partiel site
fi

cd site
# Quartz écoute sur toutes les interfaces, sans option pour changer l'adresse : on force
# 127.0.0.1 (HTTP et WebSocket de rechargement), sinon tout le réseau local voit le wiki.
# Idempotent ; s'arrête si une montée de version de Quartz change ces lignes.
h=quartz/cli/handlers.js
sed -i.bak -e 's/server\.listen(argv\.port)$/server.listen(argv.port, "127.0.0.1")/' \
          -e 's/new WebSocketServer({ port: argv\.wsPort })/new WebSocketServer({ port: argv.wsPort, host: "127.0.0.1" })/' "$h"
rm -f "$h.bak" # -i.bak : la seule écriture que le sed de macOS et celui de Linux acceptent tous deux
grep -q 'listen(argv.port, "127.0.0.1")' "$h" && grep -q 'wsPort, host: "127.0.0.1"' "$h" \
  || { echo "Patch loopback impossible sur $h (version de Quartz changée ?)" >&2; exit 1; }

ln -sfn ../wiki content
ln -sf ../quartz.config.yaml quartz.config.yaml
ln -sf ../../../quartz.custom.scss quartz/styles/custom.scss # retouches d'affichage, versionnées à la racine
python3 -I ../scripts/quartz_ts.py .. quartz.ts # nom du site (kb.env) et noms lisibles des dossiers
npx quartz plugin install --from-config
# Cette commande n'écrit l'index des plugins, que quartz.ts importe, que si elle installe un plugin :
# il manquerait à une installation neuve et resterait celui d'une configuration modifiée depuis.
# Le « prebuild » de Quartz le réécrit, hors ligne.
npm run --silent install-plugins
# --prepare : tout préparer sans lancer le serveur (utilisé par scripts/setup.sh).
[[ ${1:-} == --prepare ]] && exit 0
exec npx quartz build --serve "$@"
