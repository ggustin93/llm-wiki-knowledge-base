#!/usr/bin/env python3
"""Écrit site/quartz.ts : le nom du site et les noms lisibles des dossiers de l'explorateur.

Le nom du site vient de SITE_TITLE dans kb.env (propre à la base) ; à défaut, celui de
quartz.config.yaml, générique, s'applique.

Les dossiers du wiki portent des slugs (« 00-appel-a-projet ») ; l'explorateur affiche à la place
le nom du dossier d'origine sous raw/md/ (« 00. Appel à projet »), retrouvé en appliquant au chemin
la règle de nommage du gabarit (scripts/templates/page-source.md), et un libellé pour les dossiers
de premier niveau. Sans raw/md/ (clone neuf), seuls ces libellés s'appliquent.

Il y branche aussi les deux transformateurs de scripts/quartz/sanitize-html.js : le premier filtre
le HTML écrit dans une page, le dernier nettoie la page rendue. Et il retire l'émetteur de Quartz
qui copie dans le site les fichiers du wiki qui ne sont pas des pages. La politique de sécurité
est posée dans la tête des pages, y compris les redirections.

Usage : python3 -I scripts/quartz_ts.py <racine du dépôt> <fichier quartz.ts à écrire>
"""

from __future__ import annotations

import json
import re
import sys
import unicodedata
from pathlib import Path

LIBELLES = {
    "acteurs": "Acteurs",
    "concepts": "Concepts",
    "lots": "Lots",
    "projets": "Projets",
    "sources": "Sources",
    "synthese": "Synthèses",
}


def slug(part: str) -> str:
    """Règle du gabarit : minuscules, sans accents, chaque suite hors a-z0-9 devient un tiret."""
    ligatures = part.replace("œ", "oe").replace("Œ", "OE").replace("æ", "ae").replace("Æ", "AE").replace("ß", "ss")
    sans_accents = "".join(
        c for c in unicodedata.normalize("NFKD", ligatures) if unicodedata.category(c) != "Mn"
    )
    return re.sub(r"[^a-z0-9]+", "-", sans_accents.lower()).strip("-")


def noms(racine: Path) -> dict[str, str]:
    table = dict(LIBELLES)
    conversions = racine / "raw" / "md"
    if conversions.is_dir():
        for dossier in sorted(p for p in conversions.rglob("*") if p.is_dir()):
            relatif = dossier.relative_to(conversions)
            if any(part.startswith(".") or part == "media" for part in relatif.parts):
                continue
            cle = "sources/" + "/".join(slug(part) for part in relatif.parts)
            # Seulement les dossiers qui ont des pages : un nom de dossier pas encore ingéré, qui
            # peut contenir celui d'une personne, n'a pas passé le contrôle donnee-perso.
            if (racine / "wiki" / cle).is_dir():
                table.setdefault(cle, relatif.parts[-1])
    return table


def titre(racine: Path) -> str | None:
    """SITE_TITLE de kb.env, guillemets retirés ; None s'il manque."""
    env = racine / "kb.env"
    if env.is_file():
        for ligne in env.read_text(encoding="utf-8").splitlines():
            if ligne.startswith("SITE_TITLE="):
                return ligne.split("=", 1)[1].strip().strip("\"'") or None
    return None


def quartz_ts(table: dict[str, str], nom: str | None) -> str:
    # mapFn est sérialisée et s'exécute dans le navigateur : la table y est écrite en littéral.
    surcharges = json.dumps({"pageTitle": nom}, ensure_ascii=False) if nom else ""
    return f"""// Écrit par scripts/quartz_ts.py à chaque lancement de scripts/site.sh : ne pas modifier.
import {{ loadQuartzConfig, loadQuartzLayout }} from "./quartz/plugins/loader/config-loader"
import * as ExternalPlugin from "./.quartz/plugins"
import {{ SanitizeHtml, SanitizeMarkdown }} from "../scripts/quartz/sanitize-html.js"

ExternalPlugin.Explorer({{
  mapFn: (node) => {{
    if (node.isFolder) {{
      const noms = {json.dumps(table, ensure_ascii=False)}
      const cle = String(node.slug).replace(/\\/index$/, "")
      if (noms[cle]) node.displayName = noms[cle]
    }}
    return node
  }},
}})

const config = await loadQuartzConfig({surcharges})
// Le HTML écrit dans une page est filtré avant tous les autres transformateurs, et la page rendue
// est nettoyée après eux. Si la config n'a plus cette forme (version de Quartz changée), le build
// s'arrête plutôt que de rendre des pages non nettoyées.
if (!Array.isArray(config?.plugins?.transformers)) {{
  throw new Error("quartz.ts : config.plugins.transformers introuvable, le HTML des pages ne serait pas nettoyé")
}}
config.plugins.transformers.unshift(SanitizeMarkdown())
config.plugins.transformers.push(SanitizeHtml())
// Quartz copie dans le site, tel quel, tout fichier du wiki qui n'est pas une page : ni le lint ni
// le filtre ne le voient, et en mode serveur un prescript.js y remplacerait le script que toutes
// les pages chargent. Son émetteur « Assets » est retiré ; introuvable, le build s'arrête.
const emitters = config.plugins.emitters
if (!Array.isArray(emitters) || !emitters.some((emitter) => emitter.name === "Assets")) {{
  throw new Error("quartz.ts : émetteur Assets introuvable, les fichiers du wiki seraient copiés dans le site sans contrôle")
}}
config.plugins.emitters = emitters.filter((emitter) => emitter.name !== "Assets")
export default config
""" + POLITIQUE


# La ressource additionalHead de Quartz vient après ses préchargements et ses scripts.
# Remplacer le composant Head par l'API de mise en page pour passer avant eux.
POLITIQUE = r"""
import { h, cloneElement } from "preact"
import { createHash } from "node:crypto"
import { mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises"
import { dirname, join, relative } from "node:path"

function scriptHash(script) {
  return "'sha256-" + createHash("sha256").update(script).digest("base64") + "'"
}

function securityPolicy(argv, scripts) {
  // L'explorateur compile ses fonctions de tri et de libellé. Le script d'index
  // écrit dans la page est autorisé par son empreinte, qui dépend de la profondeur.
  const directives = [
    "default-src 'self'", "base-uri 'none'", "object-src 'none'", "form-action 'none'",
    "script-src 'self' 'unsafe-eval' " + scripts.map(scriptHash).join(" "),
    "style-src-attr 'unsafe-inline'", // styles SVG des diagrammes
    "img-src 'self' data:", // icônes SVG des encadrés
  ]
  if (argv.serve) {
    const port = argv.wsPort
    if (!Number.isInteger(port) || port < 1 || port > 65535) {
      throw new Error("quartz.ts : CSP, port WebSocket invalide")
    }
    directives.push(`connect-src 'self' ws://localhost:${port} ws://127.0.0.1:${port}`)
  }
  return directives.join("; ")
}

const initial = await loadQuartzLayout()
const Head = initial?.defaults?.head
if (typeof Head !== "function" || Object.values(initial.byPageType).some((page) => page.head)) {
  throw new Error("quartz.ts : CSP, tête commune des pages introuvable")
}
function protectedHead(props) {
  const head = Head(props)
  if (head?.type !== "head" || !head.props.children) {
    throw new Error("quartz.ts : CSP, élément head introuvable")
  }
  const scripts = props.externalResources.js.filter((r) => r.contentType === "inline").map((r) => r.script)
  const meta = h("meta", {
    "http-equiv": "Content-Security-Policy",
    content: securityPolicy(props.ctx.argv, scripts),
  })
  return cloneElement(head, {}, meta, head.props.children)
}
export const layout = await loadQuartzLayout({ defaults: { head: protectedHead } })
if (layout?.defaults?.head !== protectedHead) {
  throw new Error("quartz.ts : CSP, remplacement de la tête ignoré")
}

// Les deux émetteurs de redirections écrivent un document autonome, sans composant Head.
// Les faire écrire à côté du site pour ne jamais servir une page sans politique.
function redirectsWithPolicy(emit) {
  return async function* (ctx, ...args) {
    const output = ctx.argv.output
    const tmp = await mkdtemp(join(dirname(output), ".redirects-"))
    try {
      const staging = { ...ctx, argv: { ...ctx.argv, output: tmp } }
      for await (const file of emit(staging, ...args)) {
        const name = relative(tmp, file)
        if (!name.endsWith(".html") || name.startsWith("../")) {
          throw new Error("quartz.ts : CSP, sortie de redirection inattendue")
        }
        const html = await readFile(file, "utf8")
        const script = html.match(/^<script>(location\.replace\(.*)<\/script>$/m)
        if (!/^<!doctype html>\s*<html[^>]*>\s*<head>/i.test(html) || !script) {
          throw new Error("quartz.ts : CSP, format de redirection inconnu")
        }
        const policy = "default-src 'self'; base-uri 'none'; script-src " + scriptHash(script[1])
        const meta = `<meta http-equiv="Content-Security-Policy" content="${policy}">`
        const target = join(output, name)
        await mkdir(dirname(target), { recursive: true })
        await writeFile(target, html.replace(/<head>/i, "<head>" + meta))
        yield target
      }
    } finally {
      await rm(tmp, { recursive: true, force: true })
    }
  }
}

for (const emitter of config.plugins.emitters) {
  if (emitter.name === "AliasRedirects" || emitter.name === "SlugRedirects") {
    emitter.emit = redirectsWithPolicy(emitter.emit)
    emitter.partialEmit = redirectsWithPolicy(emitter.partialEmit)
  }
}
"""


def main() -> None:
    if sys.argv[1:] in (["-h"], ["--help"]):
        print(__doc__.strip())
        sys.exit(0)
    if len(sys.argv) != 3:
        print("usage : python3 -I scripts/quartz_ts.py <racine du dépôt> <fichier quartz.ts à écrire>",
              file=sys.stderr)
        sys.exit(2)
    racine, sortie = Path(sys.argv[1]), Path(sys.argv[2])
    sortie.write_text(quartz_ts(noms(racine), titre(racine)), encoding="utf-8")


if __name__ == "__main__":
    assert slug("PV n°3") == "pv-n-3" and slug("00. Appel à projet") == "00-appel-a-projet"
    assert slug("Mise en œuvre") == "mise-en-oeuvre"
    main()
