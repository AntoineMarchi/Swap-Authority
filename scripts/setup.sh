#!/usr/bin/env bash
# Fetches the Solidity dependencies we compile, without their history and without the ones we do not use.
set -euo pipefail
cd "$(dirname "$0")/.."
fetch() { git -C "$1" submodule update --init --depth 1 --jobs 4 -- "${@:2}"; }
fetch . contracts/lib/forge-std contracts/lib/v4-periphery
fetch contracts/lib/v4-periphery lib/v4-core
fetch contracts/lib/v4-periphery/lib/v4-core lib/solmate lib/openzeppelin-contracts
