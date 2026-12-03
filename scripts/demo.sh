#!/usr/bin/env bash
# Everything in one terminal: local chain, agents and interface. Ctrl-C stops it all.
# Usage: demo.sh [scripted|claude-code|api]
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.foundry/bin:$PATH" CHAIN_ID=31337 VITE_CHAIN_ID=31337 BRAIN="${1:-scripted}"
command -v anvil >/dev/null || { echo "Foundry is missing: https://getfoundry.sh" >&2; exit 1; }

for port in 8545 5173; do
  if lsof -tiTCP:$port -sTCP:LISTEN >/dev/null; then
    echo "Port $port is busy: another demo, or \`npm run local\` or \`npm run web\`, still runs. Stop it first (Ctrl-C)." >&2
    exit 1
  fi
done

PIDS=()
stop() {
  trap - EXIT INT TERM
  for p in "${PIDS[@]}"; do pkill -P "$p" 2>/dev/null || true; kill "$p" 2>/dev/null || true; done
  exit 0
}
trap stop EXIT INT TERM

echo "Founding the Republic…"
rm -f deployments/31337.json
bash scripts/local.sh & PIDS+=($!)
until [ -f deployments/31337.json ]; do
  kill -0 "${PIDS[0]}" 2>/dev/null || exit 1
  sleep 0.5
done
# forge writes the file before it sends the transactions
until [ "$(cast call "$(node -p 'require("./deployments/31337.json").tribunal')" 'caseCount()(uint256)' --rpc-url http://127.0.0.1:8545 2>/dev/null)" = 0 ] &&
  [ "$(cast call "$(node -p 'require("./deployments/31337.json").tokens.BRRRR')" 'balanceOf(address)(uint256)' "$(node -p 'require("./deployments/31337.json").poolManager')" --rpc-url http://127.0.0.1:8545 2>/dev/null | cut -d' ' -f1)" != 0 ]; do sleep 0.5; done

(cd web && exec npx vite --strictPort) & PIDS+=($!)
(cd agents && exec npx tsx src/main.ts) & PIDS+=($!)
sleep 2
echo "Open http://localhost:5173 (Ctrl-C to stop everything)"
command -v open >/dev/null && [ -z "${NO_OPEN:-}" ] && open http://localhost:5173
wait
