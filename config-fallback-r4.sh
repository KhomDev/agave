#!/usr/bin/env bash
# Verification probe: how the solana CLI treats an unparseable config.yml.
# Runs the official v4.4.2 linux release binary. Every setup step is asserted.
set -u

EXPECT_SHA=165d29fa81f8a0bce57c647124e38b3e0f1a03fedbb29c2d197df1a780467b1b
URL=https://github.com/anza-xyz/agave/releases/download/v4.4.2/solana-release-x86_64-unknown-linux-gnu.tar.bz2

W="$HOME/r4cfg"
rm -rf "$W"
mkdir -p "$W/k" || { echo "SETUP FAIL: mkdir"; exit 1; }

curl -fsSL -o "$W/rel.tar.bz2" "$URL" || { echo "SETUP FAIL: download"; exit 1; }
GOT=$(sha256sum "$W/rel.tar.bz2" | cut -d' ' -f1)
echo "SETUP sha256 got=$GOT expect=$EXPECT_SHA"
[ "$GOT" = "$EXPECT_SHA" ] || { echo "SETUP FAIL: sha256 mismatch"; exit 1; }
tar xjf "$W/rel.tar.bz2" -C "$W" || { echo "SETUP FAIL: untar"; exit 1; }
B="$W/solana-release/bin"
[ -x "$B/solana" ] && [ -x "$B/solana-keygen" ] || { echo "SETUP FAIL: binaries missing"; exit 1; }
export PATH="$B:$PATH"
echo "SETUP $(solana --version)"

# Throwaway keypair, generated in this run and never printed.
solana-keygen new --no-bip39-passphrase --silent -o "$W/k/kp.json" </dev/null >/dev/null 2>&1
[ -s "$W/k/kp.json" ] || { echo "SETUP FAIL: keypair"; exit 1; }
KP_PUB=$(solana-keygen pubkey "$W/k/kp.json" </dev/null 2>/dev/null)
[ -n "$KP_PUB" ] || { echo "SETUP FAIL: pubkey"; exit 1; }
echo "SETUP keypair written under $W/k (pubkey printed for matching only)"

# Step 1: a valid config that points at an unreachable RPC and a known keypair.
cat > "$W/cfg.yml" <<EOF
---
json_rpc_url: http://127.0.0.1:9
websocket_url: ''
keypair_path: $W/k/kp.json
address_labels: {}
commitment: confirmed
EOF
[ -s "$W/cfg.yml" ] || { echo "SETUP FAIL: cfg.yml"; exit 1; }

echo "### S1 valid config: address (expect the probe keypair pubkey)"
OUT=$(solana --config "$W/cfg.yml" address 2>&1 </dev/null); RC=$?
echo "rc=$RC out=$OUT"
[ "$OUT" = "$KP_PUB" ] && echo "S1 matches keypair pubkey=yes" || echo "S1 matches keypair pubkey=NO"

echo "### S2 valid config: cluster-version (expect connection error, dead RPC)"
OUT=$(solana --config "$W/cfg.yml" cluster-version 2>&1 </dev/null); RC=$?
echo "rc=$RC out=$(echo "$OUT" | head -3)"

# Step 2: corrupt the same file. Nothing else changes.
printf 'json_rpc_url: [\n' >> "$W/cfg.yml"
echo "### S3 corrupted config (appended unterminated flow sequence): config get"
OUT=$(solana --config "$W/cfg.yml" config get 2>&1 </dev/null); RC=$?
echo "rc=$RC"; echo "$OUT"

echo "### S4 corrupted config: address (keypair from config should be used)"
OUT=$(solana --config "$W/cfg.yml" address 2>&1 </dev/null); RC=$?
echo "rc=$RC out=$(echo "$OUT" | head -3)"

echo "### S5 corrupted config: cluster-version (dead RPC from config should be used)"
OUT=$(solana --config "$W/cfg.yml" cluster-version 2>&1 </dev/null); RC=$?
echo "rc=$RC out=$(echo "$OUT" | head -3)"

echo "### S6 corrupted config: config set --url d, then read the file back"
BEFORE=$(md5sum "$W/cfg.yml" | cut -d' ' -f1)
OUT=$(solana --config "$W/cfg.yml" config set --url d 2>&1 </dev/null); RC=$?
echo "rc=$RC"; echo "$OUT" | head -4
AFTER=$(md5sum "$W/cfg.yml" | cut -d' ' -f1)
[ "$BEFORE" = "$AFTER" ] && echo "S6 file rewritten=no" || echo "S6 file rewritten=YES"
echo "S6 file now:"; cat "$W/cfg.yml"
grep -q 'json_rpc_url: \[' "$W/cfg.yml" && echo "S6 corrupt line survives=yes" || echo "S6 corrupt line survives=no"

echo "PROBES DONE"
