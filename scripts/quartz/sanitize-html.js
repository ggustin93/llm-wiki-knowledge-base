// Transformateur Quartz : retire de chaque page rendue ce qui peut exécuter du code ou charger un
// autre document. Le HTML d'une page de wiki est rendu tel quel par Quartz, et une page peut venir
// d'un document qui cherche à en injecter.
//
// Il agit sur l'arbre de la page, une fois le HTML analysé, et non sur le texte : ce qu'il voit
// est ce qui sera écrit. scripts/quartz_ts.py l'ajoute en dernier transformateur dans
// site/quartz.ts ; il ne figure pas dans quartz.config.yaml et ne s'y désactive pas.
// Sans dépendance : ce fichier est hors de site/, d'où aucun module de Quartz ne se résout.
//
// C'est une liste de refus. scripts/lint_wiki.py (html-actif) signale les mêmes constructions à
// l'écriture ; ici elles sont retirées même si une page a échappé au contrôle.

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

// Le schéma d'une adresse, lu comme un navigateur : espaces et caractères de contrôle retirés en
// tête, tabulations et fins de ligne retirées partout. "" pour une adresse relative.
function scheme(url) {
  const cleaned = String(url)
    .replace(/^[\u0000-\u0020]+/, "")
    .replace(/[\t\n\r]/g, "")
  const found = /^([a-z][a-z0-9+.-]*):/i.exec(cleaned)
  return found ? found[1].toLowerCase() : ""
}

function safeUrl(url) {
  const found = scheme(url)
  return found === "" || SAFE_SCHEMES.has(found)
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

function cleanProperties(properties) {
  for (const [name, value] of Object.entries(properties)) {
    const key = name.toLowerCase().replace(/[^a-z0-9]/g, "")
    const isUrl = (key === "srcset" || URL_ATTRIBUTES.has(key)) && value != null && typeof value !== "boolean"
    if (key.startsWith("on") || (isUrl && !urls(key, value).every(safeUrl))) delete properties[name]
  }
}

function clean(node) {
  if (node.type === "element" && node.properties) cleanProperties(node.properties)
  // <template> garde son contenu à part.
  for (const parent of [node, node.content]) {
    if (!parent || !Array.isArray(parent.children)) continue
    parent.children = parent.children.flatMap((child) => {
      if (child.type === "element" && REMOVED_ELEMENTS.has(String(child.tagName).toLowerCase())) {
        return []
      }
      // Du HTML resté sous forme de texte brut serait écrit tel quel : il devient du texte.
      if (child.type === "raw") return [{ type: "text", value: String(child.value ?? "") }]
      clean(child)
      return [child]
    })
  }
}

export function sanitizeTree(tree) {
  clean(tree)
  return tree
}

// Le transformateur, à placer en dernier : rien de ce qui suit ne doit rajouter du HTML de page.
export function SanitizeHtml() {
  return {
    name: "SanitizeHtml",
    htmlPlugins() {
      return [() => sanitizeTree]
    },
  }
}
