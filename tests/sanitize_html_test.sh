#!/usr/bin/env bash
# Test de scripts/quartz/sanitize-html.js, le transformateur qui retire le HTML actif des pages
# rendues, de son branchement par scripts/quartz_ts.py, et des plugins que quartz.config.yaml doit
# laisser désactivés. Lançable seul : tests/sanitize_html_test.sh
# Hors ligne et sans Quartz : le transformateur est appliqué à des arbres de page écrits à la main.
# Le rendu par le vrai Quartz se vérifie dans tests/site_test.sh, sur demande.
set -uo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/sanitize-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fails=0

check() { # check "description" commande...
  local what=$1; shift
  "$@" >/dev/null 2>&1 || { echo "ÉCHEC : $what"; fails=$((fails + 1)); }
}

# --- Branchement : quartz.ts l'importe et l'ajoute en dernier, ou le build s'arrête ---------
mkdir -p "$tmp/base/site" "$tmp/base/scripts"
cp -R "$repo/scripts/quartz" "$tmp/base/scripts/"
echo "KB_NAME=demo" >"$tmp/base/kb.env"
check "quartz_ts.py : réussit" python3 -I "$repo/scripts/quartz_ts.py" "$tmp/base" "$tmp/base/site/quartz.ts"
ts="$tmp/base/site/quartz.ts"
check "quartz.ts importe le transformateur, par un chemin qui existe" \
  bash -c 'chemin=$(sed -n "s/^import { SanitizeHtml, SanitizeMarkdown } from \"\(.*\)\"$/\1/p" "$1") && [[ -f $(dirname "$1")/$chemin ]]' _ "$ts"
check "quartz.ts l'ajoute après le chargement de la config" \
  bash -c '[[ $(grep -n "transformers.push(SanitizeHtml())" "$1" | cut -d: -f1) -gt $(grep -n "await loadQuartzConfig" "$1" | cut -d: -f1) ]]' _ "$ts"
check "quartz.ts place le filtre du HTML écrit avant tous les autres transformateurs" \
  grep -qF 'transformers.unshift(SanitizeMarkdown())' "$ts"
check "quartz.ts s'arrête si la config n'a plus la forme attendue" grep -q 'throw new Error' "$ts"
# Quartz copierait dans le site tout fichier du wiki qui n'est pas une page, sans lint ni filtre.
check "quartz.ts retire l'émetteur qui copie les fichiers du wiki" \
  grep -qF 'config.plugins.emitters = emitters.filter((emitter) => emitter.name !== "Assets")' "$ts"
check "quartz.ts s'arrête si cet émetteur est introuvable" \
  bash -c '[[ $(grep -c "throw new Error" "$1") -ge 2 ]] && grep -q "emitter.name === \"Assets\"" "$1"' _ "$ts"

# --- Config : rien ne fabrique une page hors du chemin que le filtre et le lint couvrent -----
# canvas-page, bases-page et excalidraw rendent un fichier .canvas, .base ou .excalidraw que le lint
# ne lit pas ; encrypted-pages remet en place le contenu d'une page tel qu'avant son nettoyage.
for plugin in canvas-page bases-page obsidian-plugin-excalidraw encrypted-pages; do
  check "quartz.config.yaml : $plugin désactivé" \
    bash -c 'grep -A1 -F -- "- source: \"@quartz-community/$1\"" "$2" | grep -q "^ *enabled: false"' _ "$plugin" "$repo/quartz.config.yaml"
done

# --- Le transformateur ------------------------------------------------------------------------
if ! node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 18 ? 0 : 1)' 2>/dev/null; then
  echo "ignoré : transformateur (Node 18 ou plus absent du PATH)"
  if ((fails)); then echo "sanitize-html : $fails échec(s)"; exit 1; fi
  echo "sanitize-html : toutes les vérifications passent"
  exit 0
fi

# Exécuter le quartz.ts produit, sans les modules du site. Le faux Head commence
# par une ressource pour que le test voie si la politique vient trop tard.
cat >"$tmp/config.mjs" <<'JS'
const ExternalPlugin = { Explorer() {} }
const SanitizeHtml = () => ({}), SanitizeMarkdown = () => ({})
const loadQuartzConfig = () => ({ plugins: { transformers: [], emitters: [{ name: "Assets" }] } })
const h = (type, props) => ({ type, props })
const cloneElement = (node, props, ...children) => h(node.type, { ...props, children })
const loadQuartzLayout = (overrides) => overrides ?? {
  defaults: { head: ({ tag }) => h(tag, { children: [h("link", { rel: "preload" })] }) },
  byPageType: {},
}
JS
sed '/^import .* from "\./d; /^import .* from "preact"/d' "$ts" >>"$tmp/config.mjs"
cat >>"$tmp/config.mjs" <<'JS'
import assert from "node:assert/strict"
function render(tag, argv) {
  const js = [{ contentType: "inline", script: "abc" }]
  return layout.defaults.head({ tag, ctx: { argv }, externalResources: { js } })
}
assert.throws(() => render("div", {}), /CSP/)
assert.throws(() => render("head", { serve: true, wsPort: "*" }), /CSP/)
const expected = [
  "default-src 'self'", "base-uri 'none'", "object-src 'none'", "form-action 'none'",
  "script-src 'self' 'unsafe-eval' 'sha256-ungWv48Bz+pBQUDeXa4iI7ADYaOWF3qctBD/YfIAFa0='",
  "style-src-attr 'unsafe-inline'", "img-src 'self' data:",
]
for (const serve of [false, true]) {
  const [meta] = render("head", { serve, wsPort: 4321 }).props.children
  assert.equal(meta.type, "meta")
  assert.equal(meta.props["http-equiv"], "Content-Security-Policy")
  const socket = "connect-src 'self' ws://localhost:4321 ws://127.0.0.1:4321"
  assert.deepEqual(meta.props.content.split("; ").sort(), (serve ? [...expected, socket] : [...expected]).sort())
}
JS
node "$tmp/config.mjs" || fails=$((fails + 1))

cat >"$tmp/essai.mjs" <<'JS'
import { pathToFileURL } from "node:url"
const { sanitizeTree, sanitizeMarkdown, SanitizeHtml, SanitizeMarkdown } = await import(pathToFileURL(process.argv[2]).href)

let fails = 0
const el = (tagName, properties = {}, ...children) => ({ type: "element", tagName, properties, children })
const text = (value) => ({ type: "text", value })
const page = (...children) => sanitizeTree({ type: "root", children })
const tags = (node) =>
  (node.children ?? []).flatMap((child) => (child.type === "element" ? [child.tagName, ...tags(child)] : []))
function check(what, ok) {
  if (!ok) {
    console.log(`ÉCHEC : ${what}`)
    fails += 1
  }
}

// Éléments retirés, où qu'ils soient et quelle que soit la casse.
for (const tag of ["script", "iframe", "frame", "object", "embed", "applet", "base", "meta", "link",
  "style", "form", "noscript", "xmp", "SCRIPT", "animate", "animateTransform", "set"]) {
  const out = page(el("div", {}, el("p", {}, text("avant"), el(tag, {}, text("x")), text("après"))))
  check(`<${tag}> retiré`, tags(out).join() === "div,p")
  check(`<${tag}> : le texte voisin reste`, out.children[0].children[0].children.length === 2)
}
check("<script> dans un <svg> retiré", tags(page(el("svg", {}, el("script", {}, text("x")), el("circle")))).join() === "svg,circle")
check("<script> à la racine retiré", page(el("script", {}, text("x"))).children.length === 0)

// Attributs d'événement.
for (const name of ["onClick", "onclick", "onError", "ONLOAD", "onmouseover", "on-click"]) {
  const out = page(el("img", { [name]: "alert(1)", alt: "x" }))
  check(`attribut ${name} retiré`, Object.keys(out.children[0].properties).join() === "alt")
}
check("attribut data-online gardé", "dataOnline" in page(el("p", { dataOnline: "1" })).children[0].properties)

// Adresses : seuls http, https, mailto, tel et les adresses relatives restent.
const refused = ["javascript:alert(1)", "JaVaScRiPt:alert(1)", " \t javascript:alert(1)", "java\nscript:alert(1)",
  "java\tscript:alert(1)", "\u0001javascript:alert(1)", "vbscript:x", "data:text/html,<script>x</script>",
  "file:///etc/passwd", "blob:x"]
for (const url of refused) {
  for (const name of ["href", "src", "xLinkHref", "xlink:href", "action", "formAction", "poster", "data"]) {
    const out = page(el("a", { [name]: url, title: "t" }))
    check(`${name}=${JSON.stringify(url)} retiré`, Object.keys(out.children[0].properties).join() === "title")
  }
}
for (const url of ["https://exemple.test/a", "http://exemple.test", "mailto:contact", "tel:+3200", "page",
  "./dossier/page#titre", "../x.md", "#ancre", "/absolu", "?q=1", "dossier/a:b", ""]) {
  check(`href=${JSON.stringify(url)} gardé`, page(el("a", { href: url })).children[0].properties.href === url)
}
check("srcset avec une adresse refusée retiré",
  !("srcSet" in page(el("img", { srcSet: "a.png 1x, javascript:alert(1) 2x" })).children[0].properties))
check("srcset en liste avec une adresse refusée retiré",
  !("srcSet" in page(el("img", { srcSet: ["a.png 1x", "data:image/png;base64,AAAA 2x"] })).children[0].properties))
check("srcset sain gardé", "srcSet" in page(el("img", { srcSet: "a.png 1x, ../b.png 2x" })).children[0].properties)
check("attribut booléen ou numérique intact",
  JSON.stringify(page(el("a", { href: true, tabIndex: 0, download: true })).children[0].properties) === '{"href":true,"tabIndex":0,"download":true}')

// Une adresse de ressource doit être locale, même sans schéma.
for (const src of ["http://example.org/a", "   HttPS://example.org/b", "\t//example.org/c",
  "\\\\example.org/d", "/\\example.org/e", "\\/example.org/f", "/\t/example.org/g",
  "ht\ntps://example.org/h", "https:example.org/i"]) {
  const out = page(el("img", { src, alt: "Portrait" }))
  check("image bloquée et texte alternatif visible " + JSON.stringify(src),
    out.children.some((n) => n.type === "text" && n.value.includes("Ressource distante bloquée") && n.value.includes("Portrait"))
      && !tags(out).includes("img"))
}
const distant = "//example.org/x"
for (const [tag, props] of [
  ["source", { src: distant }], ["audio", { src: distant }], ["video", { src: distant }],
  ["VIDEO", { POSTER: distant }], ["td", { background: distant }], ["span", { src: distant }],
  ["image", { href: distant }], ["image", { "xlink:href": distant }], ["use", { xLinkHref: distant }],
  ["img", { srcset: "a.png 1x, //example.org/x 2x" }],
  ["source", { srcSet: ["a.png 1x", "https://example.org/x 2x"] }],
  ["div", { style: "background: URL(//example.org/x)" }],
  ["span", { style: "background:u\\72l(//example.org/x)" }],
  ["path", { fill: "url(//example.org/x)" }],
]) {
  const what = tag + " " + JSON.stringify(props)
  const out = page(el(tag, props))
  check(what + " : adresse retirée", !JSON.stringify(out).includes("example.org"))
}
const embed = page(el("iframe", { className: ["external-embed", "youtube"], src: "https://example.org/embed/aaaaaaaaaaa" }))
check("intégration vidéo remplacée par une mention", !tags(embed).includes("iframe")
  && embed.children[0]?.value === "[Ressource distante bloquée]")
check("lien externe sans schéma gardé", page(el("a", { href: distant })).children[0].properties.href === distant)

// HTML resté brut : écrit comme du texte.
const brut = page(el("p", {}, { type: "raw", value: "<script>alert(1)</script>" }))
check("nœud brut devenu texte", JSON.stringify(brut.children[0].children) === '[{"type":"text","value":"<script>alert(1)</script>"}]')

// <template> : son contenu est nettoyé aussi.
const modele = el("template")
modele.content = { type: "root", children: [el("script"), el("a", { href: "javascript:x" }, text("lien"))] }
page(modele)
check("contenu d'un <template> nettoyé", tags(modele.content).join() === "a" && !("href" in modele.content.children[0].properties))

// Ce qu'une page de wiki emploie reste intact.
const sain = () => [
  el("details", {}, el("summary", {}, text("Détail")), el("p", {}, text("Contenu"))),
  el("pre", {}, el("code", { className: ["mermaid"], dataLanguage: "mermaid" }, text("graph TD; A-->B"))),
  el("a", { href: "./page", className: ["internal"], dataSlug: "page" }, text("page")),
  el("img", { src: "../media/schema.png.webp", alt: "Schéma", width: 300 }),
  el("span", { style: "--shiki-light:#000" }, text("code")),
  el("svg", { viewBox: "0 0 1 1" }, el("path", { d: "M0 0" })),
  { type: "comment", value: "page 3" },
]
check("page saine inchangée", JSON.stringify(page(...sain()).children) === JSON.stringify(sain()))

// La forme attendue par Quartz.
const plugin = SanitizeHtml()
const [attacher] = plugin.htmlPlugins()
const arbre = { type: "root", children: [el("script"), el("p")] }
attacher()(arbre)
check("transformateur : un nom, et un plugin qui nettoie l'arbre", plugin.name === "SanitizeHtml" && tags(arbre).join() === "p")
// Une page que Quartz fabrique à partir d'un fichier (.canvas, .base…) ne passe pas par htmlPlugins
// mais par virtualPageHtmlPlugins : le même nettoyage s'y applique.
const [attacherFichier] = plugin.virtualPageHtmlPlugins?.() ?? [() => (tree) => tree]
const fichier = { type: "root", children: [el("a", { href: "javascript:x" }, text("lien")), el("iframe")] }
attacherFichier()(fichier)
check("page fabriquée à partir d'un fichier : nettoyée aussi",
  tags(fichier).join() === "a" && !("href" in fichier.children[0].properties))

// --- Le HTML écrit dans une page, avant tout autre transformateur ------------------------------
// Arbre Markdown : seules des balises nues d'une courte liste restent du HTML ; le reste devient
// du code, affiché tel qu'écrit.
const md = (...children) => sanitizeMarkdown({ type: "root", children })
const para = (...children) => ({ type: "paragraph", children })
const html = (value) => ({ type: "html", value })
const keptHtml = ["<b>", "</b>", "<br>", "<br/>", "<BR />", "<kbd>", "<sub>", "</sup>", "<details>", "</details>",
  "<details><summary>Titre</summary>", "<details>\n<summary>Titre</summary>\n\nTexte &lt;b&gt; et a > b\n</details>",
  "<table><tr><td>a</td></tr></table>"]
for (const value of keptHtml) {
  check(`HTML nu gardé : ${JSON.stringify(value)}`, md(para(html(value))).children[0].children[0].type === "html")
}
const refusedHtml = ["<script>alert(1)</script>", "<img src=x onerror=alert(1)>", "<b title=\"x\">", "<details open>",
  "<a href=\"https://exemple.test\">", "<div class=\"explorer\" data-data-fns='{\"sortFn\":\"alert(1)\"}'>",
  "<!-->", "<!--->", "<!-- a -- b -->", "<!-- a > b -->", "<!-- <script>x</script> -->", "<!-- a --!>", "<!-- a", "<br", "<b\n>x<", "<svg>", "<iframe>", "<style>", "<b onclick=x>", "<br/ >", "<x-y>", "<?php ?>",
  "<details><summary>T</summary><img src=x onerror=1></details>"]
for (const value of refusedHtml) {
  const inline = md(para({ type: "text", value: "avant " }, html(value))).children[0].children[1]
  check(`HTML refusé dans un paragraphe, devenu code : ${JSON.stringify(value)}`,
    inline.type === "inlineCode" && inline.value === value)
  for (const parent of ["root", "blockquote", "listItem"]) {
    const tree = parent === "root" ? md(html(value)) : md({ type: parent, children: [html(value)] })
    const block = parent === "root" ? tree.children[0] : tree.children[0].children[0]
    check(`HTML refusé en bloc sous ${parent}, devenu bloc de code : ${JSON.stringify(value)}`,
      block.type === "code" && block.value === value)
  }
}
// Un commentaire strict (ni « -- », ni « < », ni « > » dedans) est retiré : il n'atteint pas le rendu.
check("commentaire seul : nœud retiré", md(para({ type: "text", value: "a" }, html("<!-- page 3 -->"))).children[0].children.length === 1)
check("commentaire en bloc : nœud retiré", md(html("<!-- note\nsur deux lignes -->\n")).children.length === 0)
check("commentaire vide : nœud retiré", md(html("<!---->")).children.length === 0)
const commente = md(html("<!-- note interne --><script>x</script>")).children[0]
check("commentaire devant une balise refusée : le code montré ne le contient pas",
  commente.type === "code" && commente.value === "<script>x</script>")
// Retirer un commentaire peut en former un autre, ou une balise : le reste est relu sans exception.
check("commentaire formé par le retrait d'un autre : refusé",
  md(html("<!-<!-- a -->- b -->")).children[0].type === "code")
check("balise formée par le retrait d'un commentaire : refusée",
  md(html("<scr<!-- a -->ipt>x</script>")).children[0].type === "code")
check("commentaire et balises nues : le commentaire seul est retiré",
  md(html("<details><!-- note --><summary>T</summary>")).children[0].value === "<details><summary>T</summary>")

const profond = md({ type: "list", children: [{ type: "listItem", children: [para({ type: "emphasis", children: [html("<img onerror=x>")] })] }] })
check("HTML refusé en profondeur", profond.children[0].children[0].children[0].children[0].children[0].type === "inlineCode")
const tableau = md({ type: "table", children: [{ type: "tableRow", children: [{ type: "tableCell", children: [html("<img onerror=x>")] }] }] })
check("HTML refusé dans une cellule : code en ligne", tableau.children[0].children[0].children[0].children[0].type === "inlineCode")
const place = { start: { line: 3, column: 1 }, end: { line: 3, column: 17 } }
check("la position du nœud est gardée", md({ ...html("<img onerror=x>"), position: place }).children[0].position === place)
const code = { type: "code", lang: "mermaid", value: "graph TD; A[\"a<br>b\"]-->B" }
check("un bloc de code n'est pas touché", JSON.stringify(md(structuredClone(code)).children[0]) === JSON.stringify(code))

// Adresses des liens, images et définitions Markdown.
for (const type of ["link", "image", "definition"]) {
  for (const url of ["javascript:alert(1)", "JAVA\tSCRIPT:alert(1)", "data:text/html,x", "vbscript:x"]) {
    check(`${type} ${JSON.stringify(url)} : adresse vidée`, md(para({ type, url, children: [] })).children[0].children[0].url === "")
  }
  const kept = ["page", "../x.png", "#ancre"]
  if (type !== "image") kept.push("https://example.org/a", "mailto:contact")
  for (const url of kept) {
    check(`${type} ${JSON.stringify(url)} : adresse gardée`, md(para({ type, url, children: [] })).children[0].children[0].url === url)
  }
}

// Une définition partagée reste utilisable par un lien, même placée après les images.
const shared = md(para(
  { type: "image", url: "https://example.org/a.png", alt: "Illustration" },
  { type: "imageReference", identifier: "fig", alt: "Référence" },
  { type: "linkReference", identifier: "fig", children: [text("lien")] }),
  { type: "definition", identifier: "fig", url: "//example.org/b.png" })
const [direct, ref, link] = shared.children[0].children
check("image Markdown bloquée avec sa légende", direct.value?.includes("Illustration") && !direct.url)
check("image par référence bloquée avec sa légende", ref.value?.includes("Référence") && !ref.identifier)
check("lien et définition conservés", link.identifier === "fig" && shared.children[1].url === "//example.org/b.png")

// Temps borné sur une entrée piégée.
const debut = Date.now()
md(html("<b>".repeat(200000) + "<"), html("<".repeat(400000)), html("<b " + " ".repeat(400000)))
check("longue entrée lue en temps borné", Date.now() - debut < 5000)

const premier = SanitizeMarkdown()
const [attacherMd] = premier.markdownPlugins()
const arbreMd = { type: "root", children: [html("<script>x</script>")] }
attacherMd()(arbreMd)
check("transformateur Markdown : un nom, et un plugin qui filtre l'arbre",
  premier.name === "SanitizeMarkdown" && arbreMd.children[0].type === "code")

process.exit(fails ? 1 : 0)
JS
# Une copie en .mjs : sans « "type": "module" » à côté, un vieux Node lirait le .js en CommonJS.
cp "$repo/scripts/quartz/sanitize-html.js" "$tmp/sanitize-html.mjs"
node "$tmp/essai.mjs" "$tmp/sanitize-html.mjs" || fails=$((fails + 1))

if ((fails)); then echo "sanitize-html : $fails échec(s)"; exit 1; fi
echo "sanitize-html : toutes les vérifications passent"
