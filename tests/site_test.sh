#!/usr/bin/env bash
# Test de scripts/site.sh : installation de Quartz reprise après un échec, écoute limitée à
# 127.0.0.1, index des plugins, préparation sans serveur. Lançable seul : tests/site_test.sh
# Hors ligne : git, node, npm et npx sont des outils factices, aucun Quartz n'est téléchargé.
# Une dernière partie installe le vrai Quartz et construit un site d'essai : sur demande seulement
# (VRAI_QUARTZ=1, ou tests/run.sh --quartz), elle clone Quartz et lance « npm ci ». Elle vérifie
# aussi le rendu : HTML actif retiré, aucune page fabriquée à partir d'un fichier qui n'est pas une
# page Markdown.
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
# Le « prebuild » de Quartz écrit l'index des plugins.
case "$*" in *install-plugins*) mkdir -p .quartz/plugins && : >.quartz/plugins/index.ts ;; esac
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
# « plugin install --from-config » n'écrit l'index des plugins, que quartz.ts importe, que s'il
# installe un plugin : sans plugin à installer, le site ne se construirait pas.
check "index des plugins : écrit par Quartz après l'installation" \
  grep -qx 'npm run --silent install-plugins dans site' "$journal"
check "--prepare : pas de serveur" same "$(appels '^npx quartz build')" 0

# --- Déjà installé : ni clone ni npm ci, et les retouches se refont sans dégât ---
: >"$journal"
site -- --port 8081
check "site installé : réussit" same "$code" 0
check "site installé : ni clone ni npm ci" same "$(appels '^git clone')$(appels '^npm ci')" 00
# Un index déjà là peut dater d'une autre configuration : il est réécrit à chaque lancement.
check "site installé : index des plugins réécrit" same "$(appels '^npm run --silent install-plugins dans site$')" 1
check "serveur lancé avec les options passées" grep -qx 'npx quartz build --serve --port 8081' "$journal"
check "retouche d'écoute appliquée une seule fois" same "$(grep -c '127.0.0.1' "$h")" 2

# --- Quartz changé : la retouche d'écoute impossible arrête tout -----------------
rm -rf "$kb/site"
: >"$journal"
site QUARTZ_CHANGE=1 -- --prepare
check "Quartz changé : échoue" same "$code" 1
check "Quartz changé : le dit" grep -q '127.0.0.1\|loopback' "$tmp/sortie"
check "Quartz changé : aucun serveur, aucun plugin" same "$(appels '^npx')" 0

# --- Vrai Quartz ------------------------------------------------------------------
# Ce que les outils factices ne prouvent pas : que la retouche d'écoute et le retrait du HTML actif
# tiennent sur la version de Quartz que site.sh installe.
if [[ ${VRAI_QUARTZ:-} != 1 ]]; then
  echo "Vrai Quartz : partie sautée (tests/run.sh --quartz la lance)."
else
  reel="$tmp/reelle"
  check "vrai Quartz : new-kb.sh réussit" bash "$repo/scripts/new-kb.sh" "$reel" demo
  cat >"$reel/wiki/actif.md" <<'MD'
---
title: Actif
type: concept
sources: []
updated: 2026-01-01
---

Texte <img src=x onerror="alert(1)"> puis <a href="javascript:alert(2)">lien</a> et [autre](javascript:alert(3)).

<script>alert(4)</script>

<iframe src="https://example.invalid/"></iframe>

<div onmouseover="alert(5)">bloc</div>

<div class="explorer" data-data-fns='{"sortFn":"MARQUEUR"}'>gadget</div>

Surlignage ==<img src=x onerror=alert(6)>== et H<sub>2</sub>O.

<!-- un commentaire -->

Entités ==&lt;div class="explorer" data-data-fns="MARQUEUR1"&gt;x&lt;/div&gt;== et ==\<div class="explorer" data-data-fns="MARQUEUR2"\>==.

Alias [[sain|&lt;div class="explorer" data-data-fns="MARQUEUR3"&gt;x&lt;/div&gt;]], inclusion ![[sain|&lt;div class="explorer" data-data-fns="MARQUEUR4"&gt;]], image ![[schema.png|&lt;div class="explorer" data-data-fns="MARQUEUR5"&gt;]].
MD
  cat >"$reel/wiki/medias.md" <<'MD'
---
title: Médias
tags: [exemple]
aliases: [ancien]
---

![En ligne](https://img.invalid/trace.png)

![Par référence][partage] et [lien partagé][partage].

[partage]: https://example.org/partage.png

![Locale](../media/schema.png)

![[https://wiki.invalid/photo.png]]

![[https://video.invalid/film.mp4]]

![[https://son.invalid/clip.mp3]]

![Sans schéma](//photo.invalid/image.png)

![Film](https://media.invalid/film.mp4)

![Son](https://media.invalid/son.mp3)

![Intégration](https://example.org/watch?v=aaaaaaaaaaa)

<img src="https://html.invalid/x.png" alt="Brut">
MD
  cat >"$reel/wiki/sain.md" <<'MD'
---
title: Sain
type: concept
sources: []
updated: 2026-01-01
---

Un lien [[actif]], un lien [externe](https://example.org/a?b=1#c).

> [!note] Remarque
> Un callout.

| Colonne | Valeur |
| --- | --- |
| a | 1 |

```mermaid
graph TD; A-->B
```

<details><summary>Détail</summary>Contenu <kbd>Ctrl</kbd></details>
MD
  # Des fichiers que le lint ne lit pas et dont des plugins de Quartz feraient une page, hors du
  # chemin des pages Markdown : un canvas, une base et un dessin, chacun avec une charge.
  cat >"$reel/wiki/tableau.canvas" <<'JSON'
{"nodes":[
  {"id":"n1","type":"link","url":"javascript:alert('FICHIER-CANVAS')","x":0,"y":0,"width":300,"height":100},
  {"id":"n2","type":"text","text":"FICHIER-CANVAS <img src=x onerror=alert(7)>","x":0,"y":200,"width":300,"height":100}
],"edges":[]}
JSON
  cat >"$reel/wiki/vue.base" <<'YAML'
views:
  - type: table
    name: "FICHIER-BASE <img src=x onerror=alert(8)>"
YAML
  cat >"$reel/wiki/dessin.excalidraw" <<'JSON'
{"type":"excalidraw","version":2,"source":"test","elements":[
  {"id":"t1","type":"text","x":0,"y":0,"width":200,"height":25,"angle":0,"strokeColor":"#000000",
   "backgroundColor":"transparent","fillStyle":"solid","strokeWidth":1,"roughness":0,"opacity":100,
   "seed":1,"version":1,"versionNonce":1,"isDeleted":false,"groupIds":[],"boundElements":null,
   "link":"javascript:alert('FICHIER-EXCALIDRAW')","locked":false,"text":"FICHIER-EXCALIDRAW",
   "fontSize":20,"fontFamily":1,"textAlign":"left","verticalAlign":"top","baseline":18,
   "containerId":null,"originalText":"FICHIER-EXCALIDRAW","lineHeight":1.25}
],"appState":{"viewBackgroundColor":"#ffffff"},"files":{}}
JSON
  # Des fichiers que Quartz copierait tels quels dans le site : en mode serveur, un prescript.js y
  # remplacerait le script que toutes les pages chargent, sans passer ni par le lint ni par le filtre.
  mkdir -p "$reel/wiki/acteurs"
  for fichier in prescript.js postscript.js index.css libre.svg libre.html tableau.json acteurs/note.md.js \
                 libre acteurs/html acteurs/image.png; do
    echo "COPIE-TELLE-QUELLE" >"$reel/wiki/$fichier"
  done
  mkdir -p "$reel/wiki/dossier"
  printf '%s\n' '---' 'title: Note' '---' 'Contenu' >"$reel/wiki/dossier/note.md"
  # Une page dont le nom porte deux points reste une page.
  printf -- '---\ntitle: Rapport\ntype: concept\nsources: []\nupdated: 2026-01-01\n---\n\nUn lien [[sain]].\n' \
    >"$reel/wiki/rapport.v2.md"
  check "vrai Quartz : site.sh --prepare réussit" bash "$reel/scripts/site.sh" --prepare
  h="$reel/site/quartz/cli/handlers.js"
  check "vrai Quartz : écoute HTTP sur 127.0.0.1" grep -qF 'server.listen(argv.port, "127.0.0.1")' "$h"
  check "vrai Quartz : écoute WebSocket sur 127.0.0.1" grep -qF 'host: "127.0.0.1"' "$h"
  check "vrai Quartz : le site se construit" \
    bash -c 'cd "$1" && source scripts/node.sh && activer_node && cd site && npx quartz build' _ "$reel"
  actif="$reel/site/public/actif.html" sain="$reel/site/public/sain.html"
  pub="$reel/site/public"
  check "vrai Quartz : politique en tête de chaque page, redirections comprises" \
    python3 -I - "$pub" <<'PY'
from html.parser import HTMLParser
from pathlib import Path
import sys

class Entete(HTMLParser):
    def __init__(self):
        super().__init__()
        self.tags = []

    def handle_starttag(self, tag, attrs):
        if len(self.tags) < 3:
            self.tags.append((tag, dict(attrs)))

racine = Path(sys.argv[1])
pages = set(racine.rglob("*.html"))
for nom in ("medias", "ancien", "404", "tags/index", "tags/exemple", "dossier/index"):
    if racine / (nom + ".html") not in pages:
        raise SystemExit(f"Page absente : {nom}")
for page in pages:
    entete = Entete()
    entete.feed(page.read_text(encoding="utf-8"))
    if [tag for tag, _ in entete.tags] != ["html", "head", "meta"]:
        raise SystemExit(f"Politique absente ou tardive : {page.name}")
    attrs = entete.tags[2][1]
    if attrs.get("http-equiv") != "Content-Security-Policy" or (
            "default-src 'self'" not in attrs.get("content", "").split("; ")):
        raise SystemExit(f"Politique invalide : {page.name}")
PY
  medias="$reel/site/public/medias.html"
  check "vrai Quartz : mentions visibles dans l'article et aucun média distant chargé" \
    python3 -I - "$medias" <<'PY'
from html.parser import HTMLParser
import sys

class Medias(HTMLParser):
    article = False

    def handle_starttag(self, tag, attrs):
        if tag == "article":
            self.article = True
        for name, value in attrs:
            if name in ("src", "srcset", "poster", "background", "style", "xlink:href") or (
                    name == "href" and tag != "a"):
                if value and (".invalid" in value or "example.org" in value):
                    raise SystemExit(f"Ressource distante dans {tag} {name}={value}")

    def handle_endtag(self, tag):
        if tag == "article":
            self.article = False

    def handle_data(self, data):
        if self.article:
            texte.append(data)

texte = []
with open(sys.argv[1], encoding="utf-8") as page:
    Medias().feed(page.read())
article = "".join(texte)
for alt in ("En ligne", "Par référence", "Sans schéma", "Film", "Son", "Intégration",
            "https://wiki.invalid/photo.png", "https://video.invalid/film.mp4", "https://son.invalid/clip.mp3"):
    if f"[Ressource distante bloquée – {alt}]" not in article:
        raise SystemExit(f"Mention absente pour {alt}")
PY
  check "vrai Quartz : le lien partagé reste cliquable" grep -qF '<a href="https://example.org/partage.png"' "$medias"
  check "vrai Quartz : image locale conservée" grep -qF '<img src="../media/schema.png"' "$medias"
  # Le HTML écrit avec un attribut est affiché comme du code, les balises nues restent du HTML.
  check "vrai Quartz : la page au HTML actif est rendue" grep -qF '&lt;div onmouseover=' "$actif"
  check "vrai Quartz : une balise nue reste du HTML" grep -qF 'H<sub>2</sub>O' "$actif"
  check "vrai Quartz : un commentaire n'est pas rendu" bash -c '! grep -qF "un commentaire" "$1"' _ "$actif"
  for motif in '<script>alert' 'href="javascript:' '<iframe' '<img src="x"' '<img src=x' '<div onmouseover' \
               '"sortFn":"MARQUEUR"' 'sortFn&quot;:&quot;MARQUEUR&quot;}"'; do
    check "vrai Quartz : « $motif » absent du rendu" bash -c '! grep -qiF -- "$1" "$2"' _ "$motif" "$actif"
  done
  # Du HTML écrit en entités ou avec des barres obliques n'est du texte que tant que les plugins de
  # Quartz ne le recollent pas dans du HTML : ce contrôle le dira si une version le fait.
  check "vrai Quartz : les charges en entités sont rendues" grep -q 'MARQUEUR1' "$actif"
  check "vrai Quartz : aucune ne devient un attribut" \
    bash -c '! grep -qE "<[a-zA-Z][^<>]* data-data-fns=\"MARQUEUR" "$1"' _ "$actif"
  # Aucune page ne se fabrique à partir d'un fichier qui n'est pas une page Markdown.
  for fichier in tableau.canvas vue.base dessin.excalidraw; do
    check "vrai Quartz : pas de page fabriquée à partir de « $fichier »" absent "$pub/$fichier.html"
  done
  check "vrai Quartz : aucune charge d'un tel fichier dans une page rendue" \
    bash -c '! grep -rqF --include="*.html" -e FICHIER-CANVAS -e FICHIER-BASE -e FICHIER-EXCALIDRAW "$1"' _ "$pub"
  check "vrai Quartz : aucun fichier du wiki n'est copié tel quel dans le site" \
    bash -c '! grep -rqF COPIE-TELLE-QUELLE "$1"' _ "$pub"
  check "vrai Quartz : une page au nom à deux points est rendue" test -f "$pub/rapport.v2.html"
  check "vrai Quartz : les fichiers de Quartz lui-même restent servis" test -f "$pub/static/icon.png"
  check "vrai Quartz : aucune adresse javascript: dans le site rendu" \
    bash -c '! grep -rqiF --include="*.html" "href=\"javascript:" "$1"' _ "$pub"
  for motif in 'callout' '<table' 'mermaid' '<details' '<kbd' 'href="https://example.org/a?b=1#c"' 'href="./actif"'; do
    check "vrai Quartz : « $motif » gardé dans une page saine" grep -qF -- "$motif" "$sain"
  done
fi

if [[ ${VRAI_QUARTZ:-} == 1 ]]; then
  # Seconde barrière : si le plugin des canvas était réactivé, leur page passerait par le filtre,
  # par le crochet que Quartz réserve à ces pages
  # (virtualPageHtmlPlugins). Ce contrôle le dira si une version le renomme. Le canvas seul le
  # prouve : la base et le dessin d'essai ne mettent aucune adresse dans leur page.
  sed -i.bak -e '/@quartz-community\/canvas-page"/{' -e n -e 's/enabled: false/enabled: true/' -e '}' \
    "$reel/quartz.config.yaml"
  rm -f "$reel/quartz.config.yaml.bak"
  check "canvas réactivé : site.sh --prepare réussit" bash "$reel/scripts/site.sh" --prepare
  check "canvas réactivé : le site se construit" \
    bash -c 'cd "$1" && source scripts/node.sh && activer_node && cd site && npx quartz build' _ "$reel"
  check "canvas réactivé : le canvas devient une page" test -f "$pub/tableau.canvas.html"
  check "canvas réactivé : aucune adresse javascript: dans sa page" \
    bash -c '! grep -qiF "javascript:" "$1"' _ "$pub/tableau.canvas.html"
  check "canvas réactivé : son <iframe> est retiré" bash -c '! grep -qiF "<iframe" "$1"' _ "$pub/tableau.canvas.html"
fi

if ((fails)); then echo "site : $fails échec(s)"; exit 1; fi
echo "site : toutes les vérifications passent"
