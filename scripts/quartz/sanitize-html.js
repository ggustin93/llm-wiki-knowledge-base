// Deux transformateurs Quartz filtrent le contenu du wiki. Les médias distants sont
// signalés dans la page, les liens externes et les chemins locaux restent utilisables.
// Après ces filtres, la Content Security Policy posée par scripts/quartz_ts.py bloque dans
// le navigateur les chargements externes, y compris ceux des diagrammes Mermaid.
//
// SanitizeMarkdown, avant tous les autres : du HTML écrit dans la page, seules des balises nues
// d'une courte liste restent du HTML (<br>, <details>, <kbd>…) et les commentaires sont retirés ;
// tout le reste, dès qu'il porte un attribut, devient du code affiché tel qu'écrit. Une liste
// d'autorisation, donc : pas d'attribut, pas de classe ni de data-* que les scripts de Quartz
// évalueraient. Les images distantes, directes ou par référence, deviennent du code en ligne.
//
// SanitizeHtml, après tous les autres : sur l'arbre de la page, une fois le HTML analysé, retire
// ce que les autres transformateurs auraient laissé ou produit (éléments actifs, attributs on…,
// ressources non locales et styles pouvant charger une ressource). Sur les liens, les schémas
// autorisés sont http, https, mailto et tel.
//
// Une page que Quartz fabrique à partir d'un autre fichier (.canvas, .base, .excalidraw) ne suit
// pas ce chemin : les plugins qui font ces pages sont désactivés dans quartz.config.yaml. Si l'un
// d'eux était réactivé, SanitizeHtml nettoierait encore le corps de ses pages, par le crochet que
// Quartz leur réserve ; pas une vue de base incluse dans une note, que son plugin rend après tout
// filtre. Aucun autre fichier du wiki n'atteint le site : scripts/quartz_ts.py retire l'émetteur
// de Quartz qui les y copierait tels quels.
//
// scripts/quartz_ts.py les place dans site/quartz.ts ; ils ne figurent pas dans quartz.config.yaml
// et ne s'y désactivent pas. Sans dépendance : ce fichier est hors de site/, d'où aucun module de
// Quartz ne se résout. scripts/lint_wiki.py (html-actif) signale le HTML actif à l'écriture.

// --- Arbre Markdown : le HTML écrit dans la page ------------------------------------------------

const BARE_TAGS =
  "abbr|b|blockquote|br|code|del|details|div|em|hr|i|ins|kbd|li|mark|ol|p|pre|s|small|span|strong|" +
  "sub|summary|sup|table|tbody|td|th|thead|tr|u|ul"
// Les commentaires que tout analyseur lit de la même façon : ni « -- », ni « < », ni « > » dedans.
const COMMENTS = /<!--(?:[^<>-]|-(?!-))*-->/g
// Du texte sans « < » et des balises de la liste sans aucun attribut, les commentaires une fois
// retirés. Chaque caractère ne s'y lit que d'une façon : le temps de lecture reste proportionnel à
// la longueur.
const BARE_HTML = new RegExp(`^(?:[^<]|</?(?:${BARE_TAGS})\\s*/?>)*$`, "i")
// Conteneurs de blocs : le HTML refusé y devient un bloc de code, ailleurs du code en ligne.
const BLOCK_PARENTS = new Set(["root", "blockquote", "listItem", "footnoteDefinition"])
const URL_NODES = new Set(["link", "image", "definition"])

// Une référence peut précéder sa définition. Comme en Markdown, la première
// définition l'emporte. Ne pas la vider si un lien la partage avec une image.
function collectDefinitions(node, definitions) {
  if (node.type === "definition" && !definitions.has(node.identifier)) {
    definitions.set(node.identifier, node.url)
  }
  for (const child of node.children ?? []) collectDefinitions(child, definitions)
}

function cleanMarkdown(node, definitions) {
  if (!Array.isArray(node.children)) return
  const codeType = BLOCK_PARENTS.has(node.type) ? "code" : "inlineCode"
  node.children = node.children.flatMap((child) => {
    if (child.type === "html") {
      // Les commentaires ne sont pas rendus, même à côté d'une balise refusée : un nœud qui
      // n'était que cela disparaît.
      const value = String(child.value ?? "").replace(COMMENTS, "")
      if (!BARE_HTML.test(value)) {
        // Du code, et non du texte : les transformateurs suivants ne le relisent pas.
        return [{ type: codeType, value, position: child.position }]
      }
      child.value = value
      return value.trim() === "" ? [] : [child]
    }
    if (URL_NODES.has(child.type) && !safeUrl(child.url ?? "")) child.url = ""
    // Quartz peut réécrire //hôte en chemin local ou perdre le texte alternatif
    // en transformant l'image en vidéo. Intervenir avant ces transformations.
    const src = child.type === "image" ? child.url :
      child.type === "imageReference" ? definitions.get(child.identifier) : null
    if (src && !localUrl(src)) return [blocked(child.alt, "inlineCode")]
    cleanMarkdown(child, definitions)
    return [child]
  })
}

export function sanitizeMarkdown(tree) {
  const definitions = new Map()
  collectDefinitions(tree, definitions)
  cleanMarkdown(tree, definitions)
  return tree
}

// À placer en premier : il ne doit voir que le HTML écrit dans la page, pas celui que les autres
// transformateurs produisent pour les encadrés, le surlignage ou les liens.
export function SanitizeMarkdown() {
  return {
    name: "SanitizeMarkdown",
    markdownPlugins() {
      return [() => sanitizeMarkdown]
    },
  }
}

// --- Arbre HTML : la page rendue ------------------------------------------------------------------

// Exécutent du code, chargent un document, changent la base des adresses ou la page entière,
// ou sont relus autrement par un navigateur que par l'analyseur (noscript, xmp…).
const REMOVED_ELEMENTS = new Set([
  "script", "iframe", "frame", "frameset", "object", "embed", "applet", "portal",
  "base", "meta", "link", "style", "form",
  "noscript", "noembed", "noframes", "plaintext", "xmp",
  // Animations SVG : elles peuvent donner à un lien une adresse javascript: après coup.
  "animate", "set", "animatemotion", "animatetransform",
])

// Attributs qui portent une adresse, en minuscules et sans ponctuation (xlink:href, xLinkHref).
const URL_ATTRIBUTES = new Set([
  "href", "xlinkhref", "src", "action", "formaction", "data", "poster", "cite",
  "background", "ping", "manifest", "codebase", "classid", "archive", "longdesc", "usemap",
  "icon", "profile", "dynsrc", "lowsrc",
])

const SAFE_SCHEMES = new Set(["http", "https", "mailto", "tel"])

// Comme dans le navigateur, retirer les espaces et contrôles en tête, les tabulations
// et fins de ligne partout.
function normalizeUrl(url) {
  return String(url)
    .replace(/^[\u0000-\u0020]+/, "")
    .replace(/[\t\n\r]/g, "")
}

const SCHEME = /^([a-z][a-z0-9+.-]*):/i

function localUrl(url) {
  // Les navigateurs traitent aussi deux barres inverses ou mixtes comme un hôte.
  const cleaned = normalizeUrl(url)
  return !SCHEME.test(cleaned) && !/^[/\\]{2}/.test(cleaned)
}

function safeUrl(url) {
  const found = SCHEME.exec(normalizeUrl(url))
  return !found || SAFE_SCHEMES.has(found[1].toLowerCase())
}

// Les adresses d'une valeur d'attribut : une seule, une liste, ou pour srcset des candidats
// « adresse descripteur » séparés par des virgules.
function urls(key, value) {
  const values = Array.isArray(value) ? value : [value]
  if (key !== "srcset") return values
  return values
    .flatMap((candidates) => String(candidates).split(","))
    .map((candidate) => candidate.trim().split(/\s+/)[0])
}

function blocked(alt, type = "text") {
  return { type, value: alt ? `[Ressource distante bloquée – ${alt}]` : "[Ressource distante bloquée]" }
}

// CSS et attributs de présentation SVG. Refuser aussi les échappements CSS et les
// fonctions qui acceptent une adresse entre guillemets sans url().
const CSS_ATTRIBUTES = new Set([
  "style", "fill", "stroke", "filter", "mask", "clippath", "cursor", "marker",
  "markerstart", "markermid", "markerend",
])

function cleanProperties(tag, properties) {
  let removed = false
  for (const [name, value] of Object.entries(properties)) {
    const key = name.toLowerCase().replace(/[^a-z0-9]/g, "")
    const isUrl = (key === "srcset" || URL_ATTRIBUTES.has(key)) && value != null && typeof value !== "boolean"
    const addresses = isUrl ? urls(key, value) : []
    const link = (tag === "a" || tag === "area") && (key === "href" || key === "xlinkhref")
    if (key.startsWith("on") || !addresses.every(safeUrl)) {
      delete properties[name]
    } else if ((!link && !addresses.every(localUrl)) ||
               (CSS_ATTRIBUTES.has(key) && /\\|(?:url|image|image-set)\s*\(/i.test(value))) {
      delete properties[name]
      removed = true
    }
  }
  return removed
}

function clean(node) {
  const tag = String(node.tagName).toLowerCase()
  if (node.type === "element" && REMOVED_ELEMENTS.has(tag)) {
    const src = node.properties?.src
    return tag === "iframe" && src && !localUrl(src) ? [blocked(node.properties.alt)] : []
  }
  // Du HTML resté sous forme de texte brut serait écrit tel quel : il devient du texte.
  if (node.type === "raw") return [{ type: "text", value: String(node.value ?? "") }]
  const removed = node.type === "element" && node.properties && cleanProperties(tag, node.properties)
  // <template> garde son contenu à part.
  for (const parent of [node, node.content]) {
    if (!parent || !Array.isArray(parent.children)) continue
    parent.children = parent.children.flatMap(clean)
  }
  if (!removed) return [node]
  const notice = blocked(node.properties.alt)
  // Quartz produit un span avec src et un message de fichier introuvable pour ![[https://…]].
  if ((tag === "img" && !node.properties.src) ||
      (tag === "span" && node.properties.className?.includes?.("mod-empty-attachment"))) return [notice]
  return [notice, node]
}

export function sanitizeTree(tree) {
  clean(tree)
  return tree
}

// À placer en dernier : rien de ce qui suit ne doit rajouter du HTML de page.
export function SanitizeHtml() {
  return {
    name: "SanitizeHtml",
    htmlPlugins() {
      return [() => sanitizeTree]
    },
    // Le corps rendu d'une page fabriquée à partir d'un fichier, que htmlPlugins ne voit pas.
    virtualPageHtmlPlugins() {
      return [() => sanitizeTree]
    },
  }
}
