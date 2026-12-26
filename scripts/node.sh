# Node et nvm pour les scripts de ce dossier. À charger avec « source », ne s'exécute pas.
# Seul endroit où la version se règle : Quartz exige NODE_MIN ou plus, dans la même version majeure.
NODE_MIN=22.22
NODE_MAJEURE=${NODE_MIN%.*}

# --no-use : charger nvm sans activer la version par défaut, ce qui peut échouer sous set -e.
nvm_sh=${NVM_DIR:-$HOME/.nvm}/nvm.sh
if [[ -s $nvm_sh ]]; then
  source "$nvm_sh" --no-use
fi

# Active la dernière version NODE_MAJEURE installée via nvm ; échoue si elle est sous NODE_MIN.
activer_node() {
  nvm use "$NODE_MAJEURE" >/dev/null &&
    node -e 'const [a, b] = process.versions.node.split(".").map(Number);
      const [c, d] = process.argv[1].split(".").map(Number);
      process.exit(a === c && b >= d ? 0 : 1)' "$NODE_MIN"
}
