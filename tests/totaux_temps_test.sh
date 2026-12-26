#!/usr/bin/env bash
# Test de scripts/totaux_temps.py. Lançable seul : tests/totaux_temps_test.sh
# Feuilles d'exemple inventées, générées dans un dossier temporaire.
set -uo pipefail
script="$(cd "$(dirname "$0")/.." && pwd)/scripts/totaux_temps.py"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/totaux-test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
fails=0
check() { # check "description" commande...
  local what=$1; shift
  "$@" >/dev/null 2>&1 || { echo "ÉCHEC : $what"; cat "$tmp/out" "$tmp/err"; fails=$((fails + 1)); }
}
run() { python3 -I "$script" "$@" >"$tmp/out" 2>"$tmp/err"; rc=$?; }
ligne() { grep -qxF -- "$1" "$tmp/out"; }
sans_fuite() { # sans_fuite : ni nom, ni tarif, ni coût, sur aucune des deux sorties
  ! grep -qiE 'brumagne|anatole|vandersmissen|zoé|quintard|jean-pierre|95|110|9999|tarif|coût' "$tmp/out" "$tmp/err"
}

# Format long, comme le sort docling : une ligne par personne, lot et mois ; colonnes de coût.
cat >"$tmp/long.md" <<'MD'
---
source: "feuille.xlsx"
converted: 2026-12-01
---

| Nom                     | Équipe  | WP  | Mois    | Heures | Tarif | Coût |
|-------------------------|---------|-----|---------|--------|-------|------|
| Zoé Vandersmissen       | Données | WP1 | 2026-02 | 7,5    | 95    | 9999 |
| Brumagne, Anatole       | Infra   | WP1 | 2026-01 | 10     | 110   | 9999 |
| Zoé Vandersmissen       | Données | WP1 | 2026-01 | 4      | 95    | 9999 |
| Jean-Pierre Quintard    | Infra   | WP2 | 2026-01 | 1 000,25 | 95  | 9999 |
| Zoé  VANDERSMISSEN      | Données | WP2 | 2026-02 | 2.5    | 95    | 9999 |
| Brumagne, Anatole       | Infra   | WP2 | 2026-02 | -      | 110   | 9999 |
| Total                   |         |     |         | 9999   |       | 9999 |
MD
long() { run "$tmp/long.md" --personne Nom --equipe "Équipe" --lot WP --periode Mois --heures Heures "$@"; }
long
check "long : code 0" test "$rc" -eq 0
for attendu in "| WP1 | 2026-01 | 14 |" "| WP1 | 2026-02 | 7,5 |" "| WP2 | 2026-01 | 1000,25 |" \
  "| WP2 | 2026-02 | 2,5 |" "| WP1 | 21,5 |" "| WP2 | 1002,75 |" "| 2026-01 | 1014,25 |" "| 2026-02 | 10 |" \
  "| Z.V. | Données | 14 |" "| A.B. | Infra | 10 |" "| J.P.Q. | Infra | 1000,25 |" "Total : 1024,25 heures"; do
  check "long : « $attendu »" ligne "$attendu"
done
check "long : ni nom, ni tarif, ni coût" sans_fuite
check "long : pas d'avertissement" test ! -s "$tmp/err"

# La même personne, écrite « Prénom Nom » ici et « Nom, Prénom » plus haut : mêmes initiales.
sed 's/Brumagne, Anatole /Anatole Brumagne  /' "$tmp/long.md" >"$tmp/direct.md"
run "$tmp/direct.md" --personne Nom --equipe "Équipe" --lot WP --periode Mois --heures Heures
check "forme « Prénom Nom » : mêmes initiales" ligne "| A.B. | Infra | 10 |"
check "long : périodes dans l'ordre" test "$(grep -n -m1 '^| WP1 | 2026-01 ' "$tmp/out" | cut -d: -f1)" \
  -lt "$(grep -n -m1 '^| WP1 | 2026-02 ' "$tmp/out" | cut -d: -f1)"

# Format large : une colonne par période, sans colonne d'équipe ; l'ordre est celui demandé.
cat >"$tmp/large.md" <<'MD'
| Collaborateur     | Lot | Janvier | Février | Tarif |
|:------------------|:----|--------:|--------:|------:|
| Anatole Brumagne  | A   |       3 |       4 |   110 |
| Zoé Vandersmissen | A   |         |     5 h |    95 |
MD
run "$tmp/large.md" --personne Collaborateur --lot Lot --periodes "Janvier,Février"
check "large : code 0" test "$rc" -eq 0
for attendu in "| A | Janvier | 3 |" "| A | Février | 9 |" "| A.B. | non précisée | 7 |" \
  "| Z.V. | non précisée | 5 |" "Total : 12 heures"; do
  check "large : « $attendu »" ligne "$attendu"
done
check "large : ni nom, ni tarif" sans_fuite
check "sans --equipe : avertissement" grep -q "ATTENTION.*--equipe" "$tmp/err"

# Milliers : acceptés s'ils sont sans ambiguïté, refusés sinon (1.000 vaut-il 1 ou mille ?).
heures() { # heures <valeur>
  printf '| Qui | Lot | Mois |\n|---|---|---|\n| Anatole Brumagne | A | %s |\n' "$1" >"$tmp/h.md"
  run "$tmp/h.md" --personne Qui --lot Lot --periodes Mois
}
for paire in "1000=1000" "1 000=1000" "1.000,5=1000,5" "1,000.25=1000,25" "1.000.000=1000000" \
  "1,000,000=1000000" "7,25=7,25" "7.5=7,5" "0,125=0,125" "1000,125=1000,125"; do
  heures "${paire%=*}"
  check "heures « ${paire%=*} »" ligne "Total : ${paire#*=} heures"
done
for douteux in "1.000" "1,000" "12.500" "1.00.000" "1,00.5" "1.000,000.5"; do
  heures "$douteux"
  check "heures « $douteux » : refusées" test "$rc" -eq 1 -a ! -s "$tmp/out"
done

# Plusieurs tableaux conviennent (feuilles récapitulatives) : pas de double compte silencieux.
{ cat "$tmp/large.md"; echo; echo "Feuille 2"; echo; cat "$tmp/large.md"; } >"$tmp/deux.md"
run "$tmp/deux.md" --personne Collaborateur --lot Lot --periodes "Janvier,Février"
check "deux tableaux : refus" test "$rc" -eq 1
check "deux tableaux : rien sur la sortie" test ! -s "$tmp/out"
run "$tmp/deux.md" --personne Collaborateur --lot Lot --periodes "Janvier,Février" --table 2
check "--table 2 : un seul compté" ligne "Total : 12 heures"
run "$tmp/deux.md" --personne Collaborateur --lot Lot --periodes "Janvier,Février" --table 1 --table 2
check "--table répété : les deux" ligne "Total : 24 heures"

# En cas de doute, aucun total : et le message ne répète aucune cellule.
refus() { # refus "description" <ligne ajoutée au tableau long>
  cp "$tmp/long.md" "$tmp/fautif.md"
  printf '%s\n' "$2" | sed 's/^/|/' >"$tmp/ajout"
  sed "/^| Total/r $tmp/ajout" "$tmp/long.md" >"$tmp/fautif.md"
  run "$tmp/fautif.md" --personne Nom --equipe "Équipe" --lot WP --periode Mois --heures Heures
  check "$1 : refus" test "$rc" -eq 1
  check "$1 : rien sur la sortie" test ! -s "$tmp/out"
  check "$1 : message sans nom" sans_fuite
}
refus "heures illisibles" " Zoé Vandersmissen | Données | WP1 | 2026-01 | Anatole | | |"
refus "heures sans personne" " | Données | WP1 | 2026-01 | 3 | | |"
refus "heures sans lot" " Zoé Vandersmissen | Données | | 2026-01 | 3 | | |"
refus "nom dans la colonne des lots" " Zoé Vandersmissen | Données | Suivi Anatole Brumagne | 2026-01 | 3 | | |"
refus "nom dans la colonne des équipes" " Zoé Vandersmissen | Quintard Jean-Pierre | WP1 | 2026-01 | 3 | | |"
refus "e-mail dans la colonne des lots" " Zoé Vandersmissen | Données | x@exemple.org | 2026-01 | 3 | | |"

run "$tmp/long.md" --personne Nom --lot WP --periode Mois --heures Absente
check "colonne introuvable : refus" test "$rc" -eq 1
run "$tmp/long.md" --personne Nom --lot WP
check "ni --periode ni --periodes : usage" test "$rc" -eq 2

if ((fails)); then echo "$fails vérification(s) en échec"; exit 1; fi
echo "totaux_temps.py : toutes les vérifications passent"
