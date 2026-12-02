#!/usr/bin/env bash
# Verification probe for the solana-keygen and solana CLI surfaces.
# Runs the official v4.4.2 linux release binaries. Every setup step is asserted.
# Keypairs are generated inside this run and never leave the CI runner.
set -u

EXPECT_SHA=165d29fa81f8a0bce57c647124e38b3e0f1a03fedbb29c2d197df1a780467b1b
URL=https://github.com/anza-xyz/agave/releases/download/v4.4.2/solana-release-x86_64-unknown-linux-gnu.tar.bz2

W="$HOME/r4probe"
rm -rf "$W"
mkdir -p "$W/k" "$W/c" || { echo "SETUP FAIL: mkdir"; exit 1; }

curl -fsSL -o "$W/rel.tar.bz2" "$URL" || { echo "SETUP FAIL: download"; exit 1; }
GOT=$(sha256sum "$W/rel.tar.bz2" | cut -d' ' -f1)
echo "SETUP sha256 got=$GOT expect=$EXPECT_SHA"
[ "$GOT" = "$EXPECT_SHA" ] || { echo "SETUP FAIL: sha256 mismatch"; exit 1; }
tar xjf "$W/rel.tar.bz2" -C "$W" || { echo "SETUP FAIL: untar"; exit 1; }
B="$W/solana-release/bin"
[ -x "$B/solana-keygen" ] && [ -x "$B/solana" ] || { echo "SETUP FAIL: binaries missing"; ls -R "$W" | head -40; exit 1; }
echo "SETUP $("$B/solana" --version) | $("$B/solana-keygen" --version)"

probe() {
  # probe NAME CMD...  (stdin is /dev/null, stdout and stderr are both captured)
  local name="$1"; shift
  local out rc
  out=$("$@" 2>&1 </dev/null); rc=$?
  echo "### $name rc=$rc"
  printf '%s\n' "$out" | head -200
  LAST_RC=$rc
}

fail_setup() { echo "SETUP FAIL: $1"; exit 1; }

K="$B/solana-keygen"
S="$B/solana"
cd "$W/k" || fail_setup "cd k"

# ---------- solana-keygen ----------
probe K1-new-silent-outfile "$K" new --no-bip39-passphrase --silent -o a.json
[ -s a.json ] || fail_setup "K1 did not create a.json"
cp a.json a.before

probe K2-new-existing-no-force "$K" new --no-bip39-passphrase --silent -o a.json
cmp -s a.json a.before && echo "K2 file unchanged=yes" || echo "K2 file unchanged=NO"

probe K3-new-existing-with-force "$K" new --no-bip39-passphrase --silent -o a.json -f
cmp -s a.json a.before && echo "K3 file unchanged=yes (unexpected)" || echo "K3 file changed=yes"

probe K4-new-no-outfile-conflicts-outfile "$K" new --no-bip39-passphrase --no-outfile -o x.json
probe K5-new-word-count-13 "$K" new --no-bip39-passphrase --silent --word-count 13 -o w13.json
[ -e w13.json ] && echo "K5 file created=YES" || echo "K5 file created=no"

probe K6-new-word-count-15-phrase "$K" new --no-bip39-passphrase --word-count 15 -o w15.json
[ -s w15.json ] || fail_setup "K6 did not create w15.json"
PHRASE=$("$K" new --no-bip39-passphrase --word-count 15 -o w15b.json 2>/dev/null </dev/null | awk '/keypair:$/{getline; print; exit}')
echo "K6 phrase word count=$(echo "$PHRASE" | wc -w) (expect 15)"
rm -f w15b.json

probe K7-new-stdout-token "$K" new --no-bip39-passphrase --silent -o -
[ -e ./- ] && echo "K7 literal file named '-' created=YES" || echo "K7 literal file named '-' created=no"

probe K8-pubkey-outfile-dash "$K" pubkey a.json -o -
[ -e ./- ] && echo "K8 literal file named '-' created=YES" || echo "K8 literal file named '-' created=no"
rm -f ./-

probe K9-pubkey-outfile-new "$K" pubkey a.json -o pk.json
[ -s pk.json ] || fail_setup "K9 did not create pk.json"
echo "K9 pk.json content: $(cat pk.json)"
probe K10-pubkey-outfile-existing-no-force "$K" pubkey a.json -o pk.json
probe K11-pubkey-plain "$K" pubkey a.json
PK=$("$K" pubkey a.json 2>/dev/null </dev/null)
[ -n "$PK" ] || fail_setup "K11 empty pubkey"

probe K12-new-without-no-bip39-flag-eof-stdin "$K" new --silent -o p.json
probe K13-recover-accepts-no-bip39-flag "$K" recover --no-bip39-passphrase -o r.json
probe K14-recover-outfile-existing-no-force "$K" recover -o a.json

"$K" new --no-bip39-passphrase --silent -o b.json >/dev/null 2>&1 </dev/null
[ -s b.json ] || fail_setup "setup b.json"
OTHER=$("$K" pubkey b.json 2>/dev/null </dev/null)
probe K15-verify-correct-key "$K" verify "$PK" a.json
probe K16-verify-other-key "$K" verify "$OTHER" a.json
probe K17-verify-short-pubkey "$K" verify 11 a.json
probe K18-verify-bad-base58 "$K" verify "0OIl" a.json
probe K19-verify-missing-keypair-file "$K" verify "$PK" nope.json

# ---------- solana CLI config ----------
cd "$W/c" || fail_setup "cd c"

probe C1-get-no-config-file "$S" --config "$W/c/none.yml" config get
[ -e "$W/c/none.yml" ] && echo "C1 config file created by get=YES" || echo "C1 config file created by get=no"

probe C2-set-devnet "$S" --config "$W/c/cfg.yml" config set --url d
[ -s "$W/c/cfg.yml" ] || fail_setup "C2 did not create cfg.yml"
echo "C2 cfg.yml:"; cat "$W/c/cfg.yml"
probe C3-get-after-devnet "$S" --config "$W/c/cfg.yml" config get
probe C4-get-field-json-rpc-url "$S" --config "$W/c/cfg.yml" config get json_rpc_url
probe C5-set-localhost-moniker "$S" --config "$W/c/cfg.yml" config set --url l
probe C6-set-https-port "$S" --config "$W/c/cfg.yml" config set --url https://example.com:8443
probe C7-set-mainnet-beta-warning "$S" --config "$W/c/cfg.yml" config set --url mainnet-beta
probe C8-output-json-ignored-by-config-get "$S" --output json --config "$W/c/cfg.yml" config get
python3 -c 'import json,sys; json.loads(sys.stdin.read())' <"$W/c/cfg.yml" >/dev/null 2>&1
probe C9-output-json-compact-config-set "$S" --output json-compact --config "$W/c/cfg.yml" config set --url t

printf 'json_rpc_url: [\n' > "$W/c/bad.yml"
BEFORE=$(md5sum "$W/c/bad.yml" | cut -d' ' -f1)
probe C10-get-malformed-config "$S" --config "$W/c/bad.yml" config get
AFTER=$(md5sum "$W/c/bad.yml" | cut -d' ' -f1)
[ "$BEFORE" = "$AFTER" ] && echo "C10 malformed file unchanged by get=yes" || echo "C10 malformed file unchanged by get=NO"

probe C11-set-over-malformed-config "$S" --config "$W/c/bad.yml" config set --url d
echo "C11 bad.yml after set:"; cat "$W/c/bad.yml"

probe C12-config-set-no-args "$S" --config "$W/c/cfg.yml" config set

PAYLOAD=$(python3 -c 'import base64; print(base64.b64encode(bytes([1])+bytes(64)+bytes([1,0,0])+bytes([1])+bytes(32)+bytes(32)+bytes([0])).decode())')
"$S" --output json decode-transaction "$PAYLOAD" base64 > "$W/c/dj.txt" 2>"$W/c/dj.err" </dev/null
echo "C13 json rc=$? bytes=$(wc -c < "$W/c/dj.txt") stderr=$(head -c 200 "$W/c/dj.err")"
"$S" --output json-compact decode-transaction "$PAYLOAD" base64 > "$W/c/djc.txt" 2>"$W/c/djc.err" </dev/null
echo "C14 json-compact rc=$? bytes=$(wc -c < "$W/c/djc.txt") stderr=$(head -c 200 "$W/c/djc.err")"
probe C15-decode-display "$S" decode-transaction "$PAYLOAD" base64
python3 - "$W/c/dj.txt" "$W/c/djc.txt" <<'EOF'
import json, sys
def load(p):
    text = open(p).read()
    start = text.index("{")
    return json.loads(text[start:])
def paths(o, p=""):
    if isinstance(o, dict):
        for k in o:
            yield from paths(o[k], p + "." + k)
    elif isinstance(o, list):
        for i, x in enumerate(o):
            yield from paths(x, p + "[%d]" % i)
    else:
        yield p
a = load(sys.argv[1]); b = load(sys.argv[2])
print("C16 top-level keys json     :", list(a.keys()))
print("C16 top-level keys json-comp:", list(b.keys()))
print("C16 same top-level key SET  :", set(a.keys()) == set(b.keys()))
print("C16 same leaf path SET      :", set(paths(a)) == set(paths(b)))
print("C16 same top-level key ORDER:", list(a.keys()) == list(b.keys()))
EOF

probe C17-address-json "$S" --output json address -k "$W/k/a.json"
probe C18-address-display "$S" address -k "$W/k/a.json"

echo "PROBES DONE"
