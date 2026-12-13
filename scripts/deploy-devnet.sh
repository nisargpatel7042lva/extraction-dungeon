#!/bin/bash
# Deploys or upgrades the program on devnet. Extends the program-data account first when the new
# binary is bigger than what's allocated. The IDL is bundled in the client, not stored on chain.
# Uses MagicBlock's devnet RPC: the public api.devnet.solana.com rate-limits (429).
set -uo pipefail
. "$(dirname "$0")/env.sh"
cd "$ED_ROOT"
# Devnet (Agave 4.5, Dec 2026) only accepts SBPF v3 programs for deploys and upgrades, and the
# Solana 3.x CLI can't read v3 files. Build v3 with platform-tools v1.54 and deploy with an Agave 4.x
# CLI (unpacked to ~/tools/agave-4.5.0, or set SOLANA_BIN).
SOLANA_BIN="${SOLANA_BIN:-$HOME/tools/agave-4.5.0/solana-release/bin/solana}"
[ -x "$SOLANA_BIN" ] || SOLANA_BIN="$(command -v solana)"
solana() { "$SOLANA_BIN" "$@"; }
if ! readelf -h target/deploy/extraction_dungeon.so 2>/dev/null | grep -q "Flags: *0x3"; then
  echo "building SBPF v3"
  cargo build-sbf --tools-version v1.54 --arch v3 --manifest-path programs/extraction_dungeon/Cargo.toml 2>&1 | tail -1
fi
URL="${DEVNET_RPC:-https://rpc.magicblock.app/devnet}"
PID="$(solana-keygen pubkey target/deploy/extraction_dungeon-keypair.json)"
SO=target/deploy/extraction_dungeon.so
echo "before: $(solana balance --url "$URL")"
if solana program show "$PID" --url "$URL" >/dev/null 2>&1; then
  HAVE=$(solana program show "$PID" --url "$URL" | awk '/Data Length/ {print $3}')
  NEED=$(stat -c %s "$SO")
  if [ "$NEED" -gt "$HAVE" ]; then
    EXTRA=$(( NEED - HAVE + 20000 ))
    echo "extending program data by $EXTRA bytes ($HAVE -> $((HAVE + EXTRA)))"
    solana program extend "$PID" "$EXTRA" --url "$URL" 2>&1 | tail -2
  fi
fi
solana program deploy "$SO" --program-id target/deploy/extraction_dungeon-keypair.json \
  --url "$URL" --with-compute-unit-price 10000 --max-sign-attempts 30 2>&1 | tail -4
echo "after:  $(solana balance --url "$URL")"
solana program show "$PID" --url "$URL" 2>&1 | grep -E "Last Deployed|Data Length|Balance"
