#!/usr/bin/env bash
# Creates the testnet wallet of the Republic in .env, once, and prints the address to fund. Never prints the mnemonic.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.foundry/bin:$PATH"
[ -f .env ] || (umask 077 && cp .env.example .env && chmod 600 .env)
if ! grep -qE '^MNEMONIC=.+' .env; then
  words=$(cast wallet new-mnemonic --words 12 --json | node -p 'const j = JSON.parse(require("fs").readFileSync(0, "utf8")); (j.data ?? j).mnemonic')
  [ "$(wc -w <<<"$words")" -eq 12 ] || { echo "Could not create a mnemonic" >&2; exit 1; }
  WORDS="$words" node -e '
    const fs = require("fs");
    const env = fs.readFileSync(".env", "utf8").replace(/^MNEMONIC=.*\n?/m, "");
    fs.writeFileSync(".env", env.trimEnd() + `\nMNEMONIC="${process.env.WORDS}"\n`);'
fi
set -a; . ./.env; set +a
echo "Send test ETH on Unichain Sepolia to: $(cast wallet address --mnemonic "$MNEMONIC" --mnemonic-index 0)"
