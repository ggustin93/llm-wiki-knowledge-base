#!/usr/bin/env bash
# Relance les tests de l'outillage dans un conteneur Ubuntu 24.04, pour vérifier qu'il tourne sous Linux.
# Usage : tests/linux.sh   (requiert Docker ; l'image est construite au premier lancement)
# Seuls les fichiers suivis par git sont copiés dans le conteneur, dans leur état de la copie de
# travail : il ne voit ni raw/, ni site/, ni un brouillon non suivi.
set -euo pipefail
# -h, --help : l'en-tête de ce fichier, et rien d'autre.
case ${1:-} in -h | --help) sed -n '2,/^[^#]/s/^# \{0,1\}//p' "$0"; exit 0 ;; esac
[[ $# -eq 0 ]] || { echo "usage : $0" >&2; exit 2; }
racine=$(cd "$(dirname "$0")/.." && pwd -P)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/kb-linux.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

# Le contexte de l'image : de quoi installer pandoc, et rien d'autre.
mkdir "$tmp/image" "$tmp/repo"
cp "$racine/tests/install-pandoc.sh" "$racine/tests/pandoc.sha256" "$tmp/image/"
docker build -q -t kb-linux-test -f - "$tmp/image" >/dev/null <<'DOCKERFILE'
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends bash git python3 curl ca-certificates webp >/dev/null \
 && rm -rf /var/lib/apt/lists/*
# uv n'est pas installé : hors ligne, les tests remplacent uvx par un outil factice.
COPY install-pandoc.sh pandoc.sha256 /tmp/pandoc/
RUN bash /tmp/pandoc/install-pandoc.sh >/dev/null && rm -rf /tmp/pandoc
RUN git config --global user.name test && git config --global user.email test@example.invalid
WORKDIR /repo
DOCKERFILE

(cd "$racine" && git ls-files -z | tar --null -T - -cf -) | tar -xf - -C "$tmp/repo"

docker run --rm -v "$tmp/repo":/repo kb-linux-test bash -c '
  git init -q . && git add -A && git commit -qm base
  tests/run.sh'
