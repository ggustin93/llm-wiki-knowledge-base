#!/usr/bin/env bash
# Relance les tests de l'outillage dans un conteneur Ubuntu 24.04, pour vérifier qu'il tourne sous Linux.
# Usage : tests/linux.sh   (requiert Docker ; l'image est construite au premier lancement)
# Seuls les fichiers suivis par git sont copiés dans le conteneur : il ne voit ni raw/ ni site/.
set -euo pipefail
racine=$(cd "$(dirname "$0")/.." && pwd -P)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/kb-linux.XXXXXX")
trap 'rm -rf "$tmp"' EXIT

docker build -q -t kb-linux-test - >/dev/null <<'DOCKERFILE'
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
RUN apt-get update -qq \
 && apt-get install -y -qq --no-install-recommends bash git python3 curl ca-certificates webp >/dev/null \
 && rm -rf /var/lib/apt/lists/*
RUN curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR=/usr/local/bin sh >/dev/null 2>&1
# pandoc : le paquet publié par le projet, celui d'Ubuntu 24.04 ne lit pas les pptx.
RUN url=$(curl -fsSL https://api.github.com/repos/jgm/pandoc/releases/latest \
      | grep -o "https://[^\"]*-$(dpkg --print-architecture)\.deb" | head -1) \
 && curl -fsSL "$url" -o /tmp/pandoc.deb && dpkg -i /tmp/pandoc.deb >/dev/null && rm /tmp/pandoc.deb
RUN git config --global user.name test && git config --global user.email test@example.invalid
WORKDIR /repo
DOCKERFILE

(cd "$racine" && git ls-files -co --exclude-standard -z | tar --null -T - -cf -) | tar -xf - -C "$tmp"

docker run --rm -v "$tmp":/repo kb-linux-test bash -c '
  git init -q . && git add -A && git commit -qm base
  code=0
  export SANS_DOCLING=1  # le vrai docling pèserait plusieurs Go dans un conteneur jetable
  for t in tests/*_test.sh; do bash "$t" || code=1; done
  exit $code'
