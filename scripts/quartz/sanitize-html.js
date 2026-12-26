// Deux transformateurs Quartz, pour que le HTML d'une page de wiki ne puisse rien exécuter ni
// charger. Une page peut venir d'un document qui cherche à en injecter, et Quartz rend le HTML
// d'une page tel quel.
//
// SanitizeMarkdown, avant tous les autres : du HTML écrit dans la page, seules des balises nues
// d'une courte liste restent du HTML (<br>, <details>, <kbd>…) et les commentaires sont retirés ;
// tout le reste, dès qu'il porte un attribut, devient du code affiché tel qu'écrit. Une liste
// d'autorisation, donc : pas d'attribut, pas de classe ni de data-* que les scripts de Quartz
// évalueraient.
//
// SanitizeHtml, après tous les autres : sur l'arbre de la page, une fois le HTML analysé, retire
// ce que les autres transformateurs auraient laissé ou produit (éléments actifs, attributs on…,
// adresses hors http, https, mailto et tel). Une liste de refus, en seconde barrière.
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

function cleanMarkdown(node) {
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
    cleanMarkdown(child)
    return [child]
  })
}

export function sanitizeMarkdown(tree) {
  cleanMarkdown(tree)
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
