#!/usr/bin/env bash
# Test du point n° 2 de la spec : la vérification du wiki (ticket 02).
# Un mini-wiki de fixtures sain passe (code 0), puis chaque catégorie de problème
# est injectée une à une et doit être signalée seule, avec un code de sortie non nul.
# Aucun document réel, aucune dépendance : fixtures générées dans un dossier temporaire.
set -uo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
check="$repo/scripts/lint-wiki.sh"
# Les sections attendues viennent du gabarit, seul endroit où la liste existe.
gabarit="$repo/scripts/templates/page-source.md"
sections() { grep '^## ' "$gabarit"; }
titre() { sections | sed -n "$1s/^## //p"; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/lint-wiki.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd) # sans « // » : les chemins signalés sont comparés tels quels

passed=0
failed=0
out=""
code=0

ok() { passed=$((passed + 1)); printf 'ok    %s\n' "$1"; }
ko() {
  failed=$((failed + 1))
  printf 'FAIL  %s\n' "$1"
  printf '      code=%s sortie=%s\n' "$code" "$(printf '%s' "$out" | tr '\n' '|')"
  [ -s "$tmp/stderr" ] && printf '      stderr=%s\n' "$(tr '\n' '|' <"$tmp/stderr")"
  return 0
}

# Construit un wiki sain sous $1 (wiki/ + raw/md/).
# L'index liste les pages mais ses liens ne comptent pas comme liens entrants :
# les pages se lient donc entre elles, comme dans un vrai wiki.
build_fixture() {
  root=$1
  rm -rf "$root"
  mkdir -p "$root/wiki/concepts" "$root/wiki/acteurs" "$root/wiki/sources" "$root/raw/md/dossier"

  cat >"$root/wiki/index.md" <<'MD'
# Index du wiki

Une ligne par page : `[[page]]` — résumé en une phrase.

## Acteurs

- [[organisme-alpha]] — le client.

## Concepts

- [[archives]] — le fonds documentaire.

## Sources ingérées

- [[note]]
MD

  cat >"$root/wiki/log.md" <<'MD'
# Journal

## 2026-12-01 ingest | note de cadrage
MD

  cat >"$root/wiki/concepts/archives.md" <<'MD'
---
title: "Page de test"
type: concept
sources:
  - raw/md/dossier/note.md
updated: 2026-12-01
---

# Archives

Les archives techniques (technisch archief) relèvent d'Alpha, voir [[organisme-alpha]].

Synthèse de la source : [[note]].

Source : [[raw/md/dossier/note#Résumé|la note de cadrage]].
MD

  cat >"$root/wiki/acteurs/organisme-alpha.md" <<'MD'
---
title: "Page de test"
type: acteur
sources: []
updated: 2026-12-01
---

# Organisme Alpha

Organisme. Responsable de [[archives]], voir [[raw/md/dossier/note]].
MD

  cat >"$root/wiki/sources/note.md" <<'MD'
---
title: "Page de test"
type: source
sources: [raw/md/dossier/note.md]
updated: 2026-12-01
---

# Note de cadrage

Résumé du document, points clés, citations vers [[raw/md/dossier/note]].
MD

  sections >>"$root/wiki/sources/note.md"

  cat >"$root/raw/md/dossier/note.md" <<'MD'
---
source: "dossier/note.docx"
converted: 2026-12-01
---

# Note de cadrage

Contenu converti.
MD
}

# Lance la vérification sur un fixture ; alimente $out, $code et $tmp/stderr.
run() {
  out=$(bash "$check" "$1/wiki" "$1/raw/md" 2>"$tmp/stderr")
  code=$?
}

expect_clean() {
  name=$1 root=$2
  run "$root"
  if [ "$code" -eq 0 ] && [ -z "$out" ]; then ok "$name"; else ko "$name"; fi
}

# Vérifie : code non nul, catégorie présente, une ligne par problème préfixée.
expect_problem() {
  name=$1 root=$2 category=$3
  run "$root"
  if [ "$code" -eq 0 ]; then
    ko "$name (code 0 alors qu'un problème était attendu)"
    return 0
  fi
  if ! printf '%s\n' "$out" | grep -q "^$category: "; then
    ko "$name (catégorie $category absente)"
    return 0
  fi
  if printf '%s\n' "$out" | grep -qv '^[a-z-]*: '; then
    ko "$name (ligne sans catégorie dans la sortie)"
    return 0
  fi
  ok "$name"
}

# Vérifie qu'une catégorie ne figure pas dans la dernière sortie obtenue.
expect_category_absent() {
  name=$1 category=$2
  if printf '%s\n' "$out" | grep -q "^$category: "; then
    ko "$name (catégorie $category présente)"
  else
    ok "$name"
  fi
}

# 1. Le mini-wiki de fixtures est sain.
build_fixture "$tmp/sain"
expect_clean "fixture saine : code 0, aucune sortie" "$tmp/sain"

# 2. Le wiki de départ d'une nouvelle base (index et journal des gabarits) passe aussi. Le wiki du
# repo cite des conversions réelles (raw/md, absent d'un clone neuf) : il n'est pas un fixture stable.
mkdir -p "$tmp/sans-conversions"
out=$(cd "$repo" && bash "$check" scripts/templates/wiki "$tmp/sans-conversions" 2>"$tmp/stderr")
code=$?
if [ "$code" -eq 0 ] && [ -z "$out" ]; then
  ok "wiki de départ (index + journal) : code 0"
else
  ko "wiki de départ (index + journal)"
fi

# 3. Liens morts entre pages.
build_fixture "$tmp/lien-mort"
printf '\nVoir aussi [[concept-qui-nexiste-pas]].\n' >>"$tmp/lien-mort/wiki/concepts/archives.md"
expect_problem "lien mort signalé" "$tmp/lien-mort" lien-mort

# 4. Page sans lien entrant, listée dans l'index : seule la règle d'orphelin joue,
#    puisque le lien de l'index vers la page ne compte pas comme lien entrant.
build_fixture "$tmp/orpheline"
cat >"$tmp/orpheline/wiki/concepts/page-perdue.md" <<'MD'
---
title: "Page de test"
type: concept
sources: []
updated: 2026-12-01
---

# Page perdue

Listée dans l'index, mais aucune autre page ne pointe ici.
MD
printf '\n- [[page-perdue]]\n' >>"$tmp/orpheline/wiki/index.md"
expect_problem "page orpheline signalée" "$tmp/orpheline" orpheline
expect_category_absent "orpheline : pas de faux hors-index" hors-index

# 5. Page absente de l'index, mais liée depuis une autre page.
build_fixture "$tmp/hors-index"
cat >"$tmp/hors-index/wiki/concepts/hors-index.md" <<'MD'
---
title: "Page de test"
type: concept
sources: []
updated: 2026-12-01
---

# Concept hors index

Liée depuis les archives, mais pas listée dans index.md.
MD
printf '\nVoir [[hors-index]].\n' >>"$tmp/hors-index/wiki/concepts/archives.md"
expect_problem "page hors index signalée" "$tmp/hors-index" hors-index
expect_category_absent "hors-index : pas de faux orphelin" orpheline

# 6. Frontmatter incomplet (updated retiré).
build_fixture "$tmp/frontmatter"
grep -v -e '^updated:' "$tmp/frontmatter/wiki/acteurs/organisme-alpha.md" \
  >"$tmp/frontmatter/page.md"
mv "$tmp/frontmatter/page.md" "$tmp/frontmatter/wiki/acteurs/organisme-alpha.md"
expect_problem "frontmatter incomplet signalé" "$tmp/frontmatter" frontmatter

# Le titre affiché par l'interface web fait partie du contrat.
build_fixture "$tmp/sans-titre"
grep -v -e '^title:' "$tmp/sans-titre/wiki/acteurs/organisme-alpha.md" >"$tmp/sans-titre/page.md"
mv "$tmp/sans-titre/page.md" "$tmp/sans-titre/wiki/acteurs/organisme-alpha.md"
expect_problem "titre manquant signalé" "$tmp/sans-titre" frontmatter

# Un chemin de sources avec des crochets, sans guillemets, casse le YAML de l'interface web.
build_fixture "$tmp/crochets"
mkdir -p "$tmp/crochets/raw/md/dossier"
printf -- '---\nsource: x\n---\nTexte.\n' >"$tmp/crochets/raw/md/dossier/[V1] note.md"
sed -i.bak 's|^sources: \[\]|sources: [raw/md/dossier/[V1] note.md]|' "$tmp/crochets/wiki/acteurs/organisme-alpha.md"
rm -f "$tmp/crochets/wiki/acteurs/organisme-alpha.md.bak"
expect_problem "chemin de sources à crochets sans guillemets signalé" "$tmp/crochets" frontmatter

# 7. Source convertie sans page de synthèse.
build_fixture "$tmp/source-sans-page"
cat >"$tmp/source-sans-page/raw/md/dossier/autre-note.md" <<'MD'
---
source: "dossier/autre-note.docx"
converted: 2026-12-01
---

# Autre note

Conversion sans page type: source dans le wiki.
MD
expect_problem "source sans page signalée" "$tmp/source-sans-page" source-sans-page

# 8. Citation vers une conversion disparue.
build_fixture "$tmp/source-disparue"
printf '\nSource retirée : [[raw/md/dossier/note-disparue]].\n' \
  >>"$tmp/source-disparue/wiki/concepts/archives.md"
expect_problem "citation vers une source disparue signalée" "$tmp/source-disparue" source-disparue

# 9. Résolution en chemin le plus court, départage Quartz : à longueur égale,
#    le candidat du dossier de la page liante gagne. Ici a/voisine pointe [[Note]]
#    et b/voisine pointe [[note]] ; les deux notes doivent recevoir leur lien,
#    sinon la perdante devient orpheline. Vérifie aussi les minuscules (Quartz).
mkdir -p "$tmp/departage/wiki/a" "$tmp/departage/wiki/b" "$tmp/departage/raw/md"
cat >"$tmp/departage/wiki/index.md" <<'MD'
# Index

- [[a/note]]
- [[b/note]]
- [[a/voisine]]
- [[b/voisine]]
MD
cat >"$tmp/departage/wiki/a/note.md" <<'MD'
---
title: "Page de test"
type: concept
sources: []
updated: 2026-12-01
---

# Note A
MD
cat >"$tmp/departage/wiki/b/note.md" <<'MD'
---
title: "Page de test"
type: concept
sources: []
updated: 2026-12-01
---

# Note B
MD
cat >"$tmp/departage/wiki/a/voisine.md" <<'MD'
---
title: "Page de test"
type: concept
sources: []
updated: 2026-12-01
---

# Voisine A

Voir [[Note]] et [[b/voisine]].
MD
cat >"$tmp/departage/wiki/b/voisine.md" <<'MD'
---
title: "Page de test"
type: concept
sources: []
updated: 2026-12-01
---

# Voisine B

Voir [[note]] et [[a/voisine]].
MD
expect_clean "départage Quartz : dossier de la page liante et minuscules" "$tmp/departage"

# 10. Arguments relatifs depuis un autre dossier que la racine du repo.
build_fixture "$tmp/relatif"
out=$(cd "$tmp" && bash "$check" relatif/wiki relatif/raw/md 2>"$tmp/stderr")
code=$?
if [ "$code" -eq 0 ] && [ -z "$out" ]; then
  ok "chemins relatifs depuis un autre dossier"
else
  ko "chemins relatifs depuis un autre dossier"
fi

# 11. `type` est comparé exactement au contrat : une casse ou un accent en trop
#     est signalé, pas absorbé.
build_fixture "$tmp/type-contrat"
sed 's/^type: concept$/type: Synthèse/' "$tmp/type-contrat/wiki/concepts/archives.md" \
  >"$tmp/type-contrat/page.md"
mv "$tmp/type-contrat/page.md" "$tmp/type-contrat/wiki/concepts/archives.md"
expect_problem "type hors contrat signalé" "$tmp/type-contrat" frontmatter

# 12. Virgule dans une valeur de liste entre guillemets : le parseur maison
#     découpe hors guillemets, sinon la conversion `note, v2.md` paraîtrait sans page.
build_fixture "$tmp/virgule"
cat >"$tmp/virgule/raw/md/dossier/note, v2.md" <<'MD'
---
source: "dossier/note, v2.docx"
converted: 2026-12-01
---

# Note, v2
MD
cat >"$tmp/virgule/wiki/sources/note-v2.md" <<'MD'
---
title: "Page de test"
type: source
sources: ["raw/md/dossier/note, v2.md"]
updated: 2026-12-01
---

# Note, v2

Synthèse de la seconde version.
MD
sections >>"$tmp/virgule/wiki/sources/note-v2.md"
printf '\n- [[note-v2]]\n' >>"$tmp/virgule/wiki/index.md"
printf '\nVoir la synthèse [[note-v2]].\n' >>"$tmp/virgule/wiki/concepts/archives.md"
expect_clean "virgule dans une liste entre guillemets" "$tmp/virgule"

# 13. Sans dossier de conversions (clone frais, raw/ absent), un wiki sain passe.
mkdir -p "$tmp/sans-raw/wiki"
printf '# Index\n\n- [[page]]\n- [[autre]]\n' >"$tmp/sans-raw/wiki/index.md"
printf '# Journal\n' >"$tmp/sans-raw/wiki/log.md"
cat >"$tmp/sans-raw/wiki/page.md" <<'MD'
---
title: "Page de test"
type: concept
sources: []
updated: 2026-12-01
---

# Page

Analyse sans source : ceci est une interprétation, pas un fait du client.
Voir [[autre]].
MD
cat >"$tmp/sans-raw/wiki/autre.md" <<'MD'
---
title: "Page de test"
type: concept
sources: []
updated: 2026-12-01
---

# Autre

Voir [[page]].
MD
run "$tmp/sans-raw"
if [ "$code" -eq 0 ] && [ -z "$out" ]; then
  ok "conversions absentes : pas d'erreur"
else
  ko "conversions absentes : pas d'erreur"
fi

# 14. Un .md extrait d'un zip, sous raw/md/.zips/, est un original et non une conversion :
#     il ne réclame pas de page de synthèse.
build_fixture "$tmp/zips"
mkdir -p "$tmp/zips/raw/md/.zips/dossier/archive.zip"
echo "# Original extrait" >"$tmp/zips/raw/md/.zips/dossier/archive.zip/original.md"
expect_clean "originaux sous raw/md/.zips ignorés" "$tmp/zips"

# 15. Sources exclues par .kbignore et copies : la conversion les liste dans l'inventaire, leurs
#     conversions antérieures ne réclament pas de page de synthèse.
build_fixture "$tmp/exclues"
conversion() { # conversion <chemin sous raw/md> <source, échappée comme dans le frontmatter>
  printf -- '---\nsource: "%s"\nconverted: 2026-12-01\n---\n\nContenu.\n' "$2" >"$tmp/exclues/raw/md/$1"
}
conversion exclu.md 'Archives/avis \"final\".docx'
conversion copie.md 'dossier/copie.docx'
conversion zippe.md 'lot.zip/dedans.docx'
conversion export.md 'dossier/note.pdf'
printf 'plan.dwg\nexclu : Archives/avis "final".docx\ncopie : dossier/copie.docx\t(converti : dossier/note.md)\nexport : dossier/note.pdf\t(export PDF de → dossier/note.docx)\nexclu : lot.zip\n' \
  >"$tmp/exclues/raw/md/inventaire.txt"
expect_clean "exclues, copies et exports PDF : pas de page réclamée" "$tmp/exclues"
conversion autre.md 'dossier/autre.docx'
expect_problem "les autres sources restent signalées" "$tmp/exclues" source-sans-page

# 16. Vérification limitée à des lots (préfixes de chemins, avec espaces et accents).
#     Le premier lot est ingéré, le second non ; « Lot 1 » ne couvre pas « Lot 10 ».
build_fixture "$tmp/lots"
mkdir -p "$tmp/lots/raw/md/Appel à idées" "$tmp/lots/raw/md/Étude préalable/Sous dossier" \
  "$tmp/lots/raw/md/Étude préalable bis"
mv "$tmp/lots/raw/md/dossier/note.md" "$tmp/lots/raw/md/Appel à idées/note.md"
find "$tmp/lots/wiki" -name '*.md' -exec python3 -I -c '
import sys
for p in sys.argv[1:]:
    s = open(p, encoding="utf-8").read().replace("raw/md/dossier/note", "raw/md/Appel à idées/note")
    open(p, "w", encoding="utf-8").write(s)' {} +
echo "# Pas encore ingéré" >"$tmp/lots/raw/md/Étude préalable/Sous dossier/rapport été.md"
echo "# Autre lot" >"$tmp/lots/raw/md/Étude préalable bis/autre.md"

run_lot() { # run_lot <fixture> <options...>
  local root=$1; shift
  out=$(bash "$check" "$@" "$root/wiki" "$root/raw/md" 2>"$tmp/stderr")
  code=$?
}
verdict() { if "${@:2}"; then ok "$1"; else ko "$1"; fi; }
sort_propre() { [ "$code" -eq 0 ] && [ -z "$out" ]; }
signale() { # signale <nombre de lignes> <motif>...
  local n=$1 m; shift
  [ "$code" -eq 1 ] && [ "$(printf '%s\n' "$out" | grep -c .)" -eq "$n" ] || return 1
  for m in "$@"; do printf '%s\n' "$out" | grep -qF -- "$m" || return 1; done
}
refuse() { [ "$code" -eq 2 ]; }
lot_inconnu() {
  refuse && [ -z "$out" ] &&
    [ "$(cat "$tmp/stderr")" = "--lot n° $1 : aucune conversion pour [chemin masqué]" ]
}

run_lot "$tmp/lots" --lot "Appel à idées"
verdict "lot ingéré : sain" sort_propre
run_lot "$tmp/lots" --lot "Étude préalable"
verdict "lot non ingéré : ses sources seules sont signalées" signale 1 "source-sans-page" "rapport été.md"
run_lot "$tmp/lots" --lot="raw/md/Appel à idées/" --lot "Étude préalable"
verdict "plusieurs lots, préfixe raw/md/ et « / » final acceptés" signale 1 "rapport été.md"
run "$tmp/lots"
verdict "sans --lot : tout est signalé" signale 2 "rapport été.md" "autre.md"
run_lot "$tmp/lots" --lot "$(python3 -I -c 'import unicodedata;print(unicodedata.normalize("NFD","Étude préalable"))')"
verdict "lot écrit en NFD, dossier en NFC" signale 1 "rapport été.md"
run_lot "$tmp/lots" --lot "Lot inconnu"
verdict "premier lot inconnu : refusé sans réafficher son nom" lot_inconnu 1
run_lot "$tmp/lots" --lot "Appel à idées" --lot="Lot lot@example.invalid"
verdict "deuxième lot inconnu : refusé sans divulguer le lot ni le dossier des conversions" lot_inconnu 2
run_lot "$tmp/lots" --lot ""
verdict "lot vide : refusé" refuse
printf '\nVoir [[raw/md/Étude préalable/disparue]].\n' >>"$tmp/lots/wiki/concepts/archives.md"
run_lot "$tmp/lots" --lot "Appel à idées"
verdict "citation disparue hors du lot : ignorée" sort_propre
run_lot "$tmp/lots" --lot "Étude préalable"
verdict "citation disparue dans le lot : signalée" signale 2 "source-disparue"
printf '\nVoir [[page-inexistante]].\n' >>"$tmp/lots/wiki/concepts/archives.md"
run_lot "$tmp/lots" --lot "Appel à idées"
verdict "les autres contrôles portent sur tout le wiki" signale 1 "lien-mort"

# Un chemin passé en argument peut lui aussi contenir une donnée personnelle.
prive="$tmp/dossier@example.invalid"
sans_chemin_prive() {
  [ "$code" -eq "$1" ] && grep -Fq "$2" "$tmp/stderr" &&
    [[ "$out" != *"dossier@example.invalid"* && "$(cat "$tmp/stderr")" != *"dossier@example.invalid"* ]]
}
run "$prive"
verdict "wiki introuvable : chemin masqué" sans_chemin_prive 2 "dossier wiki introuvable"
mkdir -p "$prive/wiki"
run_lot "$prive" --lot "Lot inconnu"
verdict "conversions absentes : chemin masqué" sans_chemin_prive 2 "dossier des conversions absent"
build_fixture "$prive"
echo "x@example.invalid" >>"$prive/wiki/log.md"
echo "# Autre" >"$prive/raw/md/autre.md"
run "$prive"
verdict "dossiers privés : les deux problèmes sont signalés" signale 2 "donnee-perso" "source-sans-page"
verdict "dossiers privés : chemins masqués dans les problèmes et la note" sans_chemin_prive 1 "pas de liste de noms connus"

# 17. donnee-perso : chaque motif, un par un. La valeur fautive n'est jamais réaffichée.
build_fixture "$tmp/perso"
printf '# Noms connus\nZoé Vandersmissen-Roux\nAnatole de Brumagne\nJ.S.\n' >"$tmp/perso/raw/md/noms-connus.txt"
cp "$tmp/perso/wiki/concepts/archives.md" "$tmp/archives.sain"
perso() { # perso <description> <texte ajouté à une page>
  cp "$tmp/archives.sain" "$tmp/perso/wiki/concepts/archives.md"
  printf '\n%s\n' "$2" >>"$tmp/perso/wiki/concepts/archives.md"
  run "$tmp/perso"
  verdict "donnee-perso : $1" signale 1 "donnee-perso: $tmp/perso/wiki/concepts/archives.md:"
}
perso "adresse e-mail" "Écrire à prenom.nom+x@exemple.org."
verdict "donnee-perso : valeur non réaffichée" bash -c '! grep -qF prenom.nom <<<"$1"' _ "$out"
# Un nom de fichier en « @2x » n'est pas une adresse, mais celle qui le suit sans espace en est une.
perso "adresse collée à un nom de fichier" "Voir logo@2x.png%20prenom.nom@exemple.org"
perso "mobile belge" "GSM 0470 12 34 56"
perso "mobile belge collé" "GSM 0470123456"
perso "mobile belge à barre et points" "GSM 0470/12.34.56"
perso "fixe bruxellois" "Tél. 02 123 45 67"
perso "fixe bruxellois à points" "Tél. 02.123.45.67"
perso "fixe de province" "Tél. 081/23.45.67"
perso "préfixe +32" "Appeler le +32 470 12 34 56."
perso "préfixe +32 (0)" "Appeler le +32 (0)2 123 45 67."
perso "international" "Appeler le +33 1 23 45 67 89."
perso "international en 00" "Appeler le 0031 20 123 4567."
perso "numéro après « n° », hors préfixe 00" "GSM n° 0470 12 34 56"
perso "mobile précédé du mot « Belgique »" "Belgique : 0470 12 34 56"
perso "numéro après le mot « be »" "It will be 0470 12 34 56"
perso "numéro en +32 après « BE »" "BE +32 470 12 34 56"
perso "IBAN belge espacé" "Compte BE68 5390 0754 7034."
perso "IBAN belge collé" "Compte BE68539007547034."
perso "registre national" "NRN 85.07.30-033.28"
perso "registre national collé" "NRN 85073003328"
perso "nom connu" "Contact : Zoé Vandersmissen-Roux."
verdict "donnee-perso : nom non réaffiché" bash -c '! grep -qF Vandersmissen <<<"$1"' _ "$out"
perso "nom connu, sans accents, en capitales" "ZOE VANDERSMISSEN ROUX"
perso "nom connu inversé" "de Brumagne, Anatole"
perso "nom connu coupé par un retour à la ligne" $'Vu avec Anatole de\nBrumagne hier.'
perso "dans un bloc de code (Mermaid)" $'```mermaid\nA[Anatole de Brumagne]\n```'
perso "dans le frontmatter ou un commentaire" "<!-- 0470 12 34 56 -->"

# Chemin cité : la conversion existe, mais son nom contient un nom de personne.
cp "$tmp/archives.sain" "$tmp/perso/wiki/concepts/archives.md"
echo "# CV" >"$tmp/perso/raw/md/dossier/CV_Anatole_de_Brumagne.md"
sed 's|^sources: \[raw/md/dossier/note.md\]|sources: [raw/md/dossier/note.md, raw/md/dossier/CV_Anatole_de_Brumagne.md]|' \
  "$tmp/perso/wiki/sources/note.md" >"$tmp/page" && cp "$tmp/page" "$tmp/perso/wiki/sources/note.md"
run "$tmp/perso"
verdict "donnee-perso : chemin cité" signale 1 "donnee-perso: $tmp/perso/wiki/sources/note.md:"

# Chemin d'une page, journal et index compris.
build_fixture "$tmp/perso-chemin"
echo "Anatole de Brumagne" >"$tmp/perso-chemin/raw/md/noms-connus.txt"
printf '\n- vu avec x@exemple.org\n' >>"$tmp/perso-chemin/wiki/log.md"
mkdir -p "$tmp/perso-chemin/wiki/divers"
echo "x" >"$tmp/perso-chemin/wiki/divers/anatole-de-brumagne.txt"
run "$tmp/perso-chemin"
verdict "donnee-perso : journal et chemin d'un fichier du wiki" signale 2 "wiki/log.md:" "(nom connu dans le chemin)"
verdict "donnee-perso : chemin masqué" bash -c '! grep -qi brumagne <<<"$1"' _ "$out"

# Aucun faux positif : initiales, organisations, dates, montants, numéros d'entreprise.
cp "$tmp/archives.sain" "$tmp/perso/wiki/concepts/archives.md"
build_fixture "$tmp/sans-perso"
cp "$tmp/perso/raw/md/noms-connus.txt" "$tmp/sans-perso/raw/md/"
cat >>"$tmp/sans-perso/wiki/concepts/archives.md" <<'MD'

J.S., account manager, Google ; A.B., équipe Données ; Équipe Infra et réseaux ; Z.V.R. (Direction) ; Brumagne Consulting SA ; Atelier Zoé.
Réunions du 2026-12-01, du 01/12/2026 au 31/12/2026, le 01.12.2026 à 09:30.
Budget 1 250 000 EUR, soit +15 % ; TVA BE 0123.456.789 ; entreprise 0123.456.789.
Marché 2024-0123456, version react@18.3.1, article 12.04.01, 85.07.30 et 12345678901.
MD
run "$tmp/sans-perso"
verdict "donnee-perso : aucun faux positif" sort_propre

cp "$tmp/sans-perso/wiki/concepts/archives.md" "$tmp/avant"
cat >>"$tmp/sans-perso/wiki/concepts/archives.md" <<'MD'
TVA BE 0456.789.123, BCE 0456 789 123, KBO: 0478 123 456, btw 0488.123.456, BE0499 123 456.
N° BCE : 0456 789 123 ; ondernemingsnummer 0456.789.123 ; TVA n° BE 0456.789.123.
Images logo@2x.png, photo@3x.final.jpeg, icone@2x.svg et ![](media/plan@2x.png.webp).
Réf. 0012345678, ref 0031201234567, n° 0031 20 123 4567, référence : 0032470123456, code 0012345678.
MD
run "$tmp/sans-perso"
verdict "donnee-perso : ni numéro d'entreprise, ni nom de fichier, ni référence en 00" sort_propre

# Exclusion : une ligne « - Nom » retire un nom de la liste, quels que soient l'ordre et les accents.
printf -- '- Vandersmissen-Roux, Zoe\n' >>"$tmp/sans-perso/raw/md/noms-connus.txt"
printf '\nAtelier partenaire : Zoé Vandersmissen-Roux.\n' >>"$tmp/sans-perso/wiki/concepts/archives.md"
run "$tmp/sans-perso"
verdict "donnee-perso : nom exclu de la liste, plus cherché" sort_propre

# Option des hooks : donnee-perso et lien-symbolique, les autres problèmes sont ignorés.
printf '\nVoir [[page-inexistante]].\n' >>"$tmp/sans-perso/wiki/concepts/archives.md"
run_lot "$tmp/sans-perso" --donnees-perso
verdict "--donnees-perso : ignore les autres contrôles" sort_propre
run_lot "$tmp/perso-chemin" --donnees-perso
verdict "--donnees-perso : signale" signale 2 "donnee-perso"

# Un dossier lié n'est pas parcouru par le lint, mais Quartz en publie les pages.
build_fixture "$tmp/liens"
mkdir "$tmp/hors-wiki"
echo "contact@example.invalid" >"$tmp/hors-wiki/prive.md"
ln -s "$tmp/hors-wiki" "$tmp/liens/wiki/concepts/annexes"
run "$tmp/liens"
verdict "dossier lié sous le wiki : refusé" signale 1 "lien-symbolique: $tmp/liens/wiki/concepts/annexes"

ln -s "$tmp/hors-wiki/prive.md" "$tmp/liens/wiki/renvoi.md"
ln -s "$tmp/hors-wiki/absent.md" "$tmp/liens/wiki/masque@example.invalid.md"
liens_refuses() {
  local wiki="$tmp/liens/wiki"
  signale 3 "lien-symbolique: $wiki/concepts/annexes" "lien-symbolique: $wiki/renvoi.md" \
    "lien-symbolique: $wiki/[chemin masqué]" &&
    ! grep -Fq -e "hors-wiki" -e "prive.md" -e "absent.md" -e "example.invalid" "$tmp/stderr" - <<<"$out"
}
run "$tmp/liens"
verdict "liens symboliques : dossier, fichier et lien cassé refusés sans divulguer les cibles" liens_refuses
run_lot "$tmp/liens" --donnees-perso
verdict "--donnees-perso : mêmes refus et même masquage des liens symboliques" liens_refuses

build_fixture "$tmp/racine"
mv "$tmp/racine/wiki" "$tmp/racine/pages"
ln -s pages "$tmp/racine/wiki"
expect_clean "lien symbolique vers la racine du wiki : accepté" "$tmp/racine"
ln -s . "$tmp/racine/wiki/.boucle"
run "$tmp/racine"
verdict "lien symbolique caché sous la racine liée : refusé" signale 1 "lien-symbolique: $tmp/racine/wiki/.boucle"

# 18. Sections du gabarit d'une page de synthèse : présentes et dans l'ordre.
verdict "gabarit : au moins deux sections" test "$(sections | grep -c .)" -ge 2
premier=$(titre 1) second=$(titre 2)
note() { printf '%s' "$tmp/$1/wiki/sources/note.md"; }
reecrire() { # reecrire <fixture> <programme python sur s, le texte de la page>
  python3 - "$(note "$1")" "$premier" "$second" "$2" <<'PY'
import sys
page, premier, second, programme = sys.argv[1:]
s = open(page, encoding="utf-8").read()
exec(programme)
open(page, "w", encoding="utf-8").write(s)
PY
}
build_fixture "$tmp/section-absente"
reecrire section-absente 's = s.replace(f"## {second}\n", "")'
run "$tmp/section-absente"
verdict "section absente signalée" signale 1 "sections:" "absente : $second"
build_fixture "$tmp/section-desordre"
reecrire section-desordre 's = s.replace(f"## {premier}\n", "## TMP\n").replace(f"## {second}\n", f"## {premier}\n").replace("## TMP\n", f"## {second}\n")'
run "$tmp/section-desordre"
verdict "sections dans le désordre signalées" signale 1 "sections:" "ordre"
build_fixture "$tmp/section-code"
reecrire section-code 's = s.replace(f"## {second}\n", f"```\n## {second}\n```\n") + "\n## Annexe libre\n"'
run "$tmp/section-code"
verdict "un titre dans un bloc de code ne compte pas, un titre en plus est permis" \
  signale 1 "absente : $second"

# 20. source-disparue : un chemin de sources: (frontmatter) vers une conversion absente.
build_fixture "$tmp/source-frontmatter"
reecrire source-frontmatter 's = s.replace("sources: [raw/md/dossier/note.md]", "sources: [raw/md/dossier/note.md, raw/md/dossier/absente.md]")'
run "$tmp/source-frontmatter"
verdict "chemin de sources: vers une conversion absente : signalé" \
  signale 1 "source-disparue: $tmp/source-frontmatter/wiki/sources/note.md -> sources: raw/md/dossier/absente.md"

# Une apostrophe dans un chemin sans guillemets n'en ouvre pas un : en YAML, un guillemet ne compte
# qu'en tête d'élément. Sinon les chemins suivants se fondent en un seul, introuvable.
build_fixture "$tmp/apostrophe"
for nom in "l'autre note" "d'ailleurs"; do
  printf -- '---\nsource: "dossier/%s.docx"\nconverted: 2026-12-01\n---\n\nTexte.\n' "$nom" \
    >"$tmp/apostrophe/raw/md/dossier/$nom.md"
done
reecrire apostrophe 's = s.replace("sources: [raw/md/dossier/note.md]", "sources: [raw/md/dossier/note.md, raw/md/dossier/l\x27autre note.md, raw/md/dossier/d\x27ailleurs.md]")'
expect_clean "apostrophes dans des chemins de sources: sans guillemets" "$tmp/apostrophe"
reecrire apostrophe 's = s.replace("d\x27ailleurs.md]", "d\x27ailleurs.md, \x27raw/md/dossier/a, b.md\x27, \"raw/md/dossier/c, d.md\"]")'
run "$tmp/apostrophe"
verdict "une virgule entre guillemets, simples ou doubles, ne coupe toujours pas" signale 2 \
  "sources: raw/md/dossier/a, b.md" "sources: raw/md/dossier/c, d.md"

# 21. html-actif : le HTML d'une page est rendu tel quel par l'interface web.
build_fixture "$tmp/html"
cp "$tmp/html/wiki/concepts/archives.md" "$tmp/archives.html"
html() { # html <texte ajouté à une page>
  cp "$tmp/archives.html" "$tmp/html/wiki/concepts/archives.md"
  printf '\n%s\n' "$1" >>"$tmp/html/wiki/concepts/archives.md"
  run "$tmp/html"
}
actif() { signale 1 "html-actif: $tmp/html/wiki/concepts/archives.md:"; }
actif_au_moins() { # une ligne ou plus, toutes html-actif : un guillemet non fermé peut en donner deux
  [ "$code" -eq 1 ] && printf '%s\n' "$out" | grep -qF "html-actif: $tmp/html/wiki/concepts/archives.md:" \
    && ! printf '%s\n' "$out" | grep -qv '^html-actif: '
}
html '<script>alert(1)</script>'
verdict "html-actif : <script>" actif
html '< SCRIPT src="https://exemple.org/x.js">'
verdict "html-actif : <script> en capitales, avec espace" actif
html '<iframe src="https://exemple.org"></iframe>'
verdict "html-actif : <iframe>" actif
html '<object data="x.swf"></object>'
verdict "html-actif : <object>" actif
html '<img src="x" onerror="alert(1)">'
verdict "html-actif : attribut on…" actif
html '[cliquer](javascript:alert(1))'
verdict "html-actif : lien javascript:" actif
html '<a href="JavaScript:alert(1)">cliquer</a>'
verdict "html-actif : href javascript:" actif
html '<img/onerror=alert(1) src=x>'
verdict "html-actif : attribut on… après une barre" actif
html '<svg/onload=alert(1)>'
verdict "html-actif : <svg/onload>" actif
html '<a href="java&#115;cript:alert(1)">cliquer</a>'
verdict "html-actif : javascript: écrit avec une entité" actif
html $'<a href="java\tscript:alert(1)">cliquer</a>'
verdict "html-actif : javascript: coupé par une tabulation" actif
html '[cliquer][ref]'$'\n\n''[ref]: javascript:alert(1)'
verdict "html-actif : javascript: dans une définition de lien" actif
html '<javascript:alert(1)>'
verdict "html-actif : javascript: en lien automatique" actif
html '[cliquer](javascript\:alert(1))'
verdict "html-actif : javascript: avec un échappement Markdown" actif
html '<img alt=">" src=x onerror=alert(1)>'
verdict "html-actif : attribut on… après un « > » entre guillemets" actif
# Ce qui précède ne cache pas ce qui suit : ni un <style> ou un <textarea> cités, ni un commentaire ouvert.
for avant in '`<style>`' '`<textarea>`' '`<!--`' '<a title="'; do
  html "$avant"$'\n\n''<img src=x onerror=alert(1)>'
  verdict "html-actif : attribut on… après $avant" actif
  for valeur in '>' '<'; do
    html "$avant"$'\n\n''<img alt="'"$valeur"'" src=x onerror=alert(1)>'
    verdict "html-actif : attribut on… après $avant, avec « $valeur » entre guillemets" actif_au_moins
  done
done
# Une valeur n'est entre guillemets que si le guillemet suit le « = » et des blancs ASCII : sinon
# elle s'arrête au premier blanc, et ce qui suit est un attribut, comme le lit un navigateur.
html '<div a=="<1 onmouseover=alert(1) c">texte</div>'
verdict "html-actif : attribut on… après un double « = »" actif
html '<div a='$'\302\240''"<1 onmouseover=alert(1) c">texte</div>'
verdict "html-actif : attribut on… après une espace insécable et un guillemet" actif
html '<div =a onmouseover=alert(1)>texte</div>'
verdict "html-actif : attribut on… après un nom qui commence par « = »" actif
# Markdown retire les « > » de citation avant de lire le HTML : ils ne ferment pas la balise.
html '> <div'$'\n''> onmouseover=alert(1)>texte</div>'
verdict "html-actif : attribut on… sur la ligne suivante d'une citation" actif_au_moins
html '- point'$'\n''  > > <div title="a'$'\n''  > > " onmouseover=alert(1)>texte</div>'
verdict "html-actif : attribut on… dans une citation imbriquée, sous une liste" actif_au_moins
html '> <a href="java'$'\n''> script:alert(1)">lien</a>'
verdict "html-actif : javascript: coupé par une marque de citation" actif
html '> > <a href="java'$'\n''> > script:alert(1)">lien</a>'
verdict "html-actif : javascript: coupé par deux marques de citation" actif
# Markdown retire aussi l'indentation d'une suite de liste ou de paragraphe.
html '- <a href="java'$'\n''  script:alert(1)">lien</a>'
verdict "html-actif : javascript: coupé par l'indentation d'une liste" actif
html 'Texte <a href="java'$'\n''   script:alert(1)">lien</a>'
verdict "html-actif : javascript: coupé par une suite de paragraphe indentée" actif
html '> - <a href="java'$'\n''>   script:alert(1)">lien</a>'
verdict "html-actif : javascript: coupé dans une liste sous une citation" actif
# Une page piégée ne doit pas bloquer le lint, donc les hooks : chaque caractère d'une coupure
# d'adresse ne se lit que d'une façon. Dix secondes de délai, pour un contrôle qui prend un instant.
borne() { # borne <expression Python donnant le texte>
  python3 -I -c 'import signal, sys
sys.path.insert(0, sys.argv[1])
signal.alarm(10)
import lint_wiki
lint_wiki.active_html(eval(sys.argv[2]))' "$repo/scripts" "$1" 2>/dev/null
}
verdict "html-actif : suite de lignes indentées après un j, sans blocage" borne '"j" + "\n\t" * 50 + "x"'
verdict "html-actif : longue suite de balises ouvertes, sans blocage" borne '"<a " * 20000'
verdict "html-actif : longue balise jamais fermée, sans blocage" borne '"<a " + "b=c " * 200000'
html '<details><summary>Détail</summary>Texte, et a < b puis one = 2 > c.</details>'
verdict "html-actif : le HTML inerte passe" sort_propre
html 'La balise &lt;script&gt; et le mot onclick= sont refusés ; un lien javascript : aussi.'
verdict "html-actif : en parler, « < » écrit en entité, passe" sort_propre
# Le code n'est pas exempté : ce que ce script tiendrait pour du code, l'interface web peut le rendre
# (accent grave échappé, bloc à l'intérieur d'un bloc HTML).
html $'```html\n<script>alert(1)</script>\n```'
verdict "html-actif : refusé aussi dans un bloc de code" actif
html 'La balise `<iframe>` est refusée.'
verdict "html-actif : refusé aussi dans un segment de code" actif
html '\`<script>alert(1)</script>\`'
verdict "html-actif : accents graves échappés" actif
html $'<div>\n```\n<script>alert(1)</script>\n```\n</div>'
verdict "html-actif : bloc de code dans un bloc HTML" actif
printf '\n<script>x</script>\n' >>"$tmp/html/wiki/log.md"
html 'Rien.'
verdict "html-actif : le journal et l'index sont lus aussi" signale 1 "html-actif: $tmp/html/wiki/log.md:"

# 22. donnee-perso : un octet nul ne sort pas un fichier du contrôle. Seule une vraie image, reconnue
# à sa signature et non à son extension, n'est pas lue.
build_fixture "$tmp/nul"
printf 'Contact : prenom.nom@exemple.org\0\n' >"$tmp/nul/wiki/notes.txt"
run "$tmp/nul"
verdict "donnee-perso : fichier texte avec un octet nul" signale 1 "donnee-perso: $tmp/nul/wiki/notes.txt:1"
python3 -I -c 'import sys; open(sys.argv[1], "wb").write("Ligne\nGSM 0470 12 34 56\n".encode("utf-16"))' \
  "$tmp/nul/wiki/notes.txt"
run "$tmp/nul"
verdict "donnee-perso : fichier en UTF-16" signale 1 "donnee-perso: $tmp/nul/wiki/notes.txt:2"
printf 'Zoé Vandersmissen-Roux\n' >"$tmp/nul/raw/md/noms-connus.txt"
for codage in utf-16 utf-16-le utf-16-be; do
  python3 -I -c 'import sys; open(sys.argv[1], "wb").write("Ligne\nVu avec Zoé Vandersmissen-Roux.\n".encode(sys.argv[2]))' \
    "$tmp/nul/wiki/notes.txt" "$codage"
  run "$tmp/nul"
  verdict "donnee-perso : nom accentué en $codage" signale 1 "donnee-perso: $tmp/nul/wiki/notes.txt:2 (nom connu)"
done
rm "$tmp/nul/wiki/notes.txt" "$tmp/nul/raw/md/noms-connus.txt"
printf 'prenom.nom@exemple.org\0' >"$tmp/nul/wiki/fausse.png"
run "$tmp/nul"
verdict "donnee-perso : l'extension .png ne suffit pas" signale 1 "donnee-perso: $tmp/nul/wiki/fausse.png:1"
rm "$tmp/nul/wiki/fausse.png"
printf '\x89PNG\r\n\x1a\n\0\0prenom.nom@exemple.org' >"$tmp/nul/wiki/image.png"
printf '\xff\xd8\xff\xe0\0prenom.nom@exemple.org' >"$tmp/nul/wiki/photo.jpg"
printf 'RIFF\0\0\0\0WEBPprenom.nom@exemple.org' >"$tmp/nul/wiki/schema.webp"
printf 'GIF89a\0prenom.nom@exemple.org' >"$tmp/nul/wiki/anim.gif"
run "$tmp/nul"
verdict "donnee-perso : une image n'est pas lue" sort_propre

# Un octet nul entre deux champs : le retirer les collerait (« Appel+32… » n'a plus la forme d'un
# numéro), le fichier est donc aussi lu avec une espace à sa place.
printf 'Appel\0+32 470 12 34 56\n' >"$tmp/nul/wiki/notes.txt"
run "$tmp/nul"
verdict "donnee-perso : octet nul entre deux champs" signale 1 "donnee-perso: $tmp/nul/wiki/notes.txt:1"
rm "$tmp/nul/wiki/notes.txt"

# Un fichier piégé ne bloque ni le lint ni les hooks : chaque lecture est linéaire.
borne_py() { # borne_py <expression Python, lint_wiki importé> : évaluée en moins de dix secondes
  python3 -I -c 'import signal, sys
sys.path.insert(0, sys.argv[1])
signal.alarm(10)
import lint_wiki
eval(sys.argv[2])' "$repo/scripts" "$1" 2>/dev/null
}
verdict "html-actif : 50 000 balises actives, une par ligne, sans blocage" \
  borne_py 'lint_wiki.active_html("<script>\n" * 50000)'
verdict "frontmatter : 75 000 apostrophes dans une liste, sans blocage" \
  borne_py 'lint_wiki.split_inline_list("a\x27" * 75000)'
verdict "donnee-perso : long mot sans arobase, sans blocage" \
  borne_py 'lint_wiki.personal_data("a" * 50000 + "\0", [])'
verdict "donnee-perso : 50 000 adresses, une par ligne, sans blocage" \
  borne_py 'lint_wiki.personal_data("x@exemple.org\n" * 50000, [])'
verdict "donnee-perso : 20 000 numéros sur une ligne, sans blocage" \
  borne_py 'lint_wiki.personal_data("+32 470 12 34 56 " * 20000, [])'
# Un retour à la ligne écrit en entité ne décale pas les lignes signalées, et ne cache rien.
html_lignes() { # html_lignes <expression Python donnant le texte> : ce que active_html en dit
  python3 -I -c 'import sys
sys.path.insert(0, sys.argv[1])
import lint_wiki
print(lint_wiki.active_html(eval(sys.argv[2])))' "$repo/scripts" "$1"
}
verdict "html-actif : la ligne signalée ne compte pas un retour écrit en entité" \
  test "$(html_lignes '"&#10;\n[x](javascript:test)"')" = "[(2, 'adresse javascript:')]"
verdict "html-actif : javascript: coupé par un retour écrit en entité" \
  test "$(html_lignes '"[x](java&#10;script:test)"')" = "[(1, 'adresse javascript:')]"
lignes() {
  python3 -I -c 'import sys
sys.path.insert(0, sys.argv[1])
import lint_wiki
print(lint_wiki.personal_data("a\n\nx@exemple.org et TVA 0470 12 34 56\nGSM 0470 12 34 56\n", []))' "$repo/scripts"
}
verdict "donnee-perso : les lignes restent justes" \
  test "$(lignes)" = "[(3, 'adresse e-mail'), (4, 'numéro de téléphone')]"

# Un chemin de sources: se lit à la lettre : ce n'est pas un wikilink, il n'a ni « #titre » ni
# « |alias », ne sort pas du dossier des conversions et désigne un fichier .md.
declarer() { # declarer <page> <programme python sur s, le texte de la page, et chemin>
  CHEMIN=$chemin python3 -I -c 'import os, sys
chemin = os.environ["CHEMIN"]
s = open(sys.argv[1], encoding="utf-8").read()
exec(sys.argv[2])
open(sys.argv[1], "w", encoding="utf-8").write(s)' "$1" "$2"
}
build_fixture "$tmp/source-stricte"
cp "$tmp/source-stricte/wiki/concepts/archives.md" "$tmp/archives.declare"
echo "retiré : x" >"$tmp/source-stricte/raw/md/inventaire.txt"
for chemin in 'raw/md/dossier/note.md#absent' 'raw/md/dossier/note.md.md' 'raw/md/../md/dossier/note.md' \
  'raw/md/inventaire.txt' 'raw/md/dossier/note.md|alias' '/raw/md/dossier/note.md'; do
  cp "$tmp/archives.declare" "$tmp/source-stricte/wiki/concepts/archives.md"
  declarer "$tmp/source-stricte/wiki/concepts/archives.md" \
    's = s.replace("  - raw/md/dossier/note.md\n", f"  - raw/md/dossier/note.md\n  - \"{chemin}\"\n")'
  run "$tmp/source-stricte"
  verdict "chemin de sources: « $chemin » : signalé" \
    signale 1 "source-disparue: $tmp/source-stricte/wiki/concepts/archives.md -> sources: $chemin"
done
for chemin in 'raw/md/dossier/note' 'dossier/note.md' 'dossier/note'; do
  cp "$tmp/archives.declare" "$tmp/source-stricte/wiki/concepts/archives.md"
  declarer "$tmp/source-stricte/wiki/concepts/archives.md" \
    's = s.replace("  - raw/md/dossier/note.md\n", f"  - \"{chemin}\"\n")'
  run "$tmp/source-stricte"
  verdict "chemin de sources: « $chemin » : accepté" sort_propre
done

# Un chemin ou un lien qui contient une donnée personnelle n'est réaffiché par aucun contrôle.
build_fixture "$tmp/perso-cible"
echo "Anatole de Brumagne" >"$tmp/perso-cible/raw/md/noms-connus.txt"
chemin="raw/md/Anatole de Brumagne/absente.md"
declarer "$tmp/perso-cible/wiki/concepts/archives.md" \
  's = s.replace("  - raw/md/dossier/note.md\n", f"  - raw/md/dossier/note.md\n  - \"{chemin}\"\n")
s += "\nVoir [[raw/md/dossier/CV Anatole de Brumagne]] et [[Anatole de Brumagne]].\n"'
mkdir -p "$tmp/perso-cible/wiki/acteurs/anatole de brumagne" "$tmp/perso-cible/raw/md/Anatole de Brumagne"
# Une valeur de frontmatter hors contrat est citée par le contrôle : pas si c'est une adresse.
sed -e 's/^type: acteur$/type: prenom.nom@exemple.org/' -e 's/^updated: .*/updated: autre.nom@exemple.org/' \
  "$tmp/perso-cible/wiki/acteurs/organisme-alpha.md" >"$tmp/perso-cible/wiki/acteurs/anatole de brumagne/fiche.md"
echo "# CV" >"$tmp/perso-cible/raw/md/Anatole de Brumagne/cv.md" # une conversion sans page
run "$tmp/perso-cible"
verdict "donnée personnelle dans une cible, un chemin ou une valeur : les contrôles signalent" bash -c '
  for c in source-disparue source-sans-page lien-mort orpheline hors-index frontmatter donnee-perso; do
    grep -q "^$c: " <<<"$1" || exit 1
  done
  [[ $(grep -c "^frontmatter: " <<<"$1") -eq 2 ]]' _ "$out"
verdict "donnée personnelle dans une cible, un chemin ou une valeur : jamais réaffichée" \
  bash -c '! grep -qiE "brumagne|exemple\.org" <<<"$1"' _ "$out"

printf '\n%d test(s) réussi(s), %d échec(s)\n' "$passed" "$failed"
[ "$failed" -eq 0 ]
