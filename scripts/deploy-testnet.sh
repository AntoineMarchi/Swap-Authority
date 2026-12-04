#!/usr/bin/env bash
# Founds the Republic on Unichain Sepolia with the wallet of `npm run wallet`, and gives gas to its agents.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.foundry/bin:$PATH"
set -a; . ./.env; set +a
RPC="${RPC_URL:-https://sepolia.unichain.org}"
[ "$(cast chain-id --rpc-url "$RPC")" = 1301 ] || { echo "$RPC is not Unichain Sepolia" >&2; exit 1; }
address() { cast wallet address --mnemonic "$MNEMONIC" --mnemonic-index "$1"; }
if [ "${1:-}" = --fund ]; then
  FUND_ONLY=1
elif [ -f deployments/1301.json ] && [ "${1:-}" != --again ]; then
  echo "Already deployed, see deployments/1301.json. Use --again to found a new Republic." >&2
  exit 1
fi

if [ -z "${FUND_ONLY:-}" ]; then
  export POOL_MANAGER=0x00B036B58a818B1BC34d502D3fE730Db729e62AC
  export LIQUIDITY_ROUTER=0x5fa728C0A5cfd51BEe4B060773f50554c0C8A7AB
  export LEGISLATOR=$(address 1) JUDGE=$(address 2) LOBBYING_WINDOW="${LOBBYING_WINDOW:-60}"
(cd contracts && forge script script/Deploy.s.sol --rpc-url "$RPC" --broadcast --slow \
  --mnemonics "$MNEMONIC" --mnemonic-indexes 0 --sender "$(address 0)") || {
  rm -f deployments/1301.json # forge writes it before it sends anything
  exit 1
}
fi

# Public RPCs can lag behind the deployment and report a stale nonce, so retry, and skip accounts that already have gas
fund() {
  for i in 1 2 3 4 5 6 7; do
    [ "$(cast balance "$(address "$i")" --rpc-url "$RPC")" != 0 ] && continue
    for try in 1 2 3 4 5; do
      cast send "$(address "$i")" --value 0.003ether --rpc-url "$RPC" --mnemonic "$MNEMONIC" --mnemonic-index 0 >/dev/null && break
      [ "$try" = 5 ] && { echo "Could not fund account $i, run: npm run deploy:testnet -- --fund" >&2; exit 1; }
      sleep 3
    done
    echo "Funded account $i"
  done
}
fund
