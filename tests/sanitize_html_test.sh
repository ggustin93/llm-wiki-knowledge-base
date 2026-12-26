#!/usr/bin/env bash
# Test de scripts/quartz/sanitize-html.js, le transformateur qui retire le HTML actif des pages
# rendues, et de son branchement par scripts/quartz_ts.py. Lançable seul : tests/sanitize_html_test.sh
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
  bash -c 'chemin=$(sed -n "s/^import { SanitizeHtml } from \"\(.*\)\"$/\1/p" "$1") && [[ -f $(dirname "$1")/$chemin ]]' _ "$ts"
check "quartz.ts l'ajoute après le chargement de la config" \
  bash -c '[[ $(grep -n "transformers.push(SanitizeHtml())" "$1" | cut -d: -f1) -gt $(grep -n "await loadQuartzConfig" "$1" | cut -d: -f1) ]]' _ "$ts"
check "quartz.ts s'arrête si la config n'a plus la forme attendue" grep -q 'throw new Error' "$ts"

# --- Le transformateur ------------------------------------------------------------------------
if ! node -e 'process.exit(Number(process.versions.node.split(".")[0]) >= 18 ? 0 : 1)' 2>/dev/null; then
  echo "ignoré : transformateur (Node 18 ou plus absent du PATH)"
  if ((fails)); then echo "sanitize-html : $fails échec(s)"; exit 1; fi
  echo "sanitize-html : toutes les vérifications passent"
  exit 0
fi

cat >"$tmp/essai.mjs" <<'JS'
import { pathToFileURL } from "node:url"
const { sanitizeTree, SanitizeHtml } = await import(pathToFileURL(process.argv[2]).href)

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
check("srcset sain gardé", "srcSet" in page(el("img", { srcSet: "a.png 1x, https://exemple.test/b.png 2x" })).children[0].properties)
check("attribut booléen ou numérique intact",
  JSON.stringify(page(el("a", { href: true, tabIndex: 0, download: true })).children[0].properties) === '{"href":true,"tabIndex":0,"download":true}')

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

process.exit(fails ? 1 : 0)
JS
node "$tmp/essai.mjs" "$repo/scripts/quartz/sanitize-html.js" || fails=$((fails + 1))

if ((fails)); then echo "sanitize-html : $fails échec(s)"; exit 1; fi
echo "sanitize-html : toutes les vérifications passent"
