# shellcheck shell=bash
# Node pour les scripts de ce dossier. À charger avec « source », ne s'exécute pas.
# Seul endroit où la version se règle : Quartz exige NODE_MIN ou plus, dans la même version majeure.
NODE_MIN=22.22
NODE_MAJEURE=${NODE_MIN%.*}

nvm_sh=${NVM_DIR:-$HOME/.nvm}/nvm.sh

# Le node du PATH est-il de la version majeure voulue, à NODE_MIN ou plus ?
node_convient() {
  command -v node >/dev/null &&
    node -e 'const [a, b] = process.versions.node.split(".").map(Number);
      const [c, d] = process.argv[1].split(".").map(Number);
      process.exit(a === c && b >= d ? 0 : 1)' "$NODE_MIN"
}

# Garde le node du PATH s'il convient (Homebrew, fnm, paquet du système…) ; sinon active la dernière
# version NODE_MAJEURE installée par nvm. Échoue si aucun des deux ne donne NODE_MIN ou plus.
# nvm n'est chargé qu'ici, au besoin : son chargement peut échouer, ce qui arrêterait sous set -e le
# script qui charge ce fichier. --no-use : sans activer sa version par défaut.
activer_node() {
  node_convient && return 0
  [[ -s $nvm_sh ]] || return 1
  # shellcheck source=/dev/null
  source "$nvm_sh" --no-use >/dev/null && nvm use "$NODE_MAJEURE" >/dev/null && node_convient
}
