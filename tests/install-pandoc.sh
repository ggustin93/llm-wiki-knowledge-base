#!/usr/bin/env bash
# Installe le pandoc des tests, pour la CI et tests/linux.sh : le paquet publié par le projet (celui
# d'Ubuntu 24.04 ne lit pas les pptx), à la version de tests/pandoc.sha256, vérifié par son empreinte
# avant d'être installé. Sur un poste de travail, le pandoc déjà installé suffit.
# Usage : tests/install-pandoc.sh   (Debian, Ubuntu ou macOS ; passe par sudo hors de root)
set -euo pipefail
# -h, --help : l'en-tête de ce fichier, et rien d'autre.
case ${1:-} in -h | --help) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac
[[ $# -eq 0 ]] || { echo "usage : $0" >&2; exit 2; }
empreintes=$(cd "$(dirname "$0")" && pwd)/pandoc.sha256

case $(uname -s)-$(uname -m) in
  Linux-x86_64) suffixe=-1-amd64.deb ;;
  Linux-aarch64 | Linux-arm64) suffixe=-1-arm64.deb ;;
  Darwin-arm64) suffixe=-arm64-macOS.pkg ;;
  Darwin-x86_64) suffixe=-x86_64-macOS.pkg ;;
  *) echo "plateforme non prévue : $(uname -sm)" >&2; exit 1 ;;
esac
ligne=$(grep -F -- "$suffixe" "$empreintes")
fichier=${ligne##* }
version=${fichier#pandoc-}
version=${version%%-*}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/pandoc.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
curl -fsSL -O "https://github.com/jgm/pandoc/releases/download/$version/$fichier"
if command -v sha256sum >/dev/null; then somme=(sha256sum); else somme=(shasum -a 256); fi
echo "$ligne" | "${somme[@]}" -c - >/dev/null

sudo=sudo
[[ $(id -u) -ne 0 ]] || sudo=
case $fichier in
  *.deb) $sudo dpkg -i "$fichier" >/dev/null ;;
  *.pkg) $sudo installer -pkg "$fichier" -target / >/dev/null ;;
esac
pandoc --version | head -1
