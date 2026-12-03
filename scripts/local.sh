#!/usr/bin/env bash
# Starts a local chain and founds the Republic on it. Ctrl-C stops the chain.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.foundry/bin:$PATH"

# Anvil's public test mnemonic. It is printed by every `anvil` and holds nothing.
MNEMONIC="test test test test test test test test test test test junk"
address() { cast wallet address --mnemonic "$MNEMONIC" --mnemonic-index "$1"; }

if cast block-number --rpc-url http://127.0.0.1:8545 >/dev/null 2>&1; then
  echo "A chain already runs on port 8545. Stop it first." >&2
  exit 1
fi
anvil --silent & CHAIN=$!
trap 'kill $CHAIN 2>/dev/null' EXIT
until cast block-number --rpc-url http://127.0.0.1:8545 >/dev/null 2>&1; do sleep 0.2; done

export LEGISLATOR=$(address 1) JUDGE=$(address 2) LOBBYING_WINDOW="${LOBBYING_WINDOW:-20}"
(cd contracts && forge script script/Deploy.s.sol --rpc-url http://127.0.0.1:8545 --broadcast \
  --mnemonics "$MNEMONIC" --mnemonic-indexes 0 --sender "$(address 0)" --silent)
echo "The Republic is founded. Addresses: deployments/31337.json"
wait $CHAIN
