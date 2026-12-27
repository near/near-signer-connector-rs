#!/usr/bin/env bash
# Checks this crate against the other two implementations of the camera transfer: the JavaScript
# one, code for code, and the app's own core (near-signer-sim, Swift), which signs what it receives.
# Needs Node.js and two checkouts, next to this one by default:
#
#   git clone https://github.com/near/near-connect-near-signer ../near-connect-near-signer
#   git clone https://github.com/near/near-signer-ios ../near-signer-ios
#   swift build --package-path ../near-signer-ios --product near-signer-sim
#
# NEAR_CONNECT_NEAR_SIGNER names another checkout, NEAR_SIGNER_SIM another binary.
set -euo pipefail
cd "$(dirname "$0")/.."

js="${NEAR_CONNECT_NEAR_SIGNER:-$PWD/../near-connect-near-signer}"
sim="${NEAR_SIGNER_SIM:-$PWD/../near-signer-ios/.build/debug/near-signer-sim}"
if [ ! -f "$js/near-signer-qr.mjs" ] || [ ! -x "$sim" ]; then
    echo "needs $js and $sim: see the top of $0" >&2
    exit 1
fi

cargo build --release --quiet
rust_qr="${CARGO_TARGET_DIR:-target}/release/near-signer-qr"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# The BIP-39 test phrase's key, the simulator's default.
public_key=ed25519:EHk3HArKPRpX7564aTMD7VJdbQRoWA9JvJaEvbta2iSz
session=(--session-id 0badcafe)
transfer_tx="DQAAAGFsaWNlLnRlc3RuZXQAxXHjPi42wsco1hfqd6iOIyDIaX6si0Y638ASi5aCXL8HAAAAAAAAAAsAAABib2IudGVzdG5ldDlKvrNecHYJ3o9ztj1DvRo3b/5nk1yqaJN90pvATmc8AQAAAAMAAIBxZDO2KaM9AQAAAAAA"

echo "== JavaScript sender -> Rust receiver"
node "$js/near-signer-qr.mjs" sign-tx --tx "$transfer_tx" --frames-out 60 --loss 0.3 --shuffle "${session[@]}" --seed 7 \
    | "$rust_qr" receive | tee "$work/received.json"
grep -q "\"path\": \"m/44'/397'/0'/0'/1'\"" "$work/received.json"
grep -q "\"payload\": \"$transfer_tx\"" "$work/received.json"

echo "== the same codes from both senders"
# Uncompressed: the two DEFLATE implementations may pack the same bytes differently.
same=(sign-tx --tx "$transfer_tx" --no-compress --frames-out 30 "${session[@]}" --fragment-size 50)
"$rust_qr" "${same[@]}" > "$work/rust.txt"
node "$js/near-signer-qr.mjs" "${same[@]}" > "$work/js.txt"
diff "$work/rust.txt" "$work/js.txt"

echo "== Rust sender -> near-signer-sim -> Rust verify: a transfer, 30% of the codes lost"
response="$("$rust_qr" sign-tx --tx "$transfer_tx" --frames-out 400 --loss 0.3 --shuffle "${session[@]}" --seed 7 \
    | "$sim" optical --auto-approve)"
"$rust_qr" verify --response "$response" "${session[@]}" --tx "$transfer_tx" --public-key "$public_key"

echo "== a public key, a message and a delegate action: the same codes from both senders, then signed"
# borsh of a NEP-413 payload, and of a delegate action (NEP-366) that names the test phrase's key.
message="EwAAAFNpZ24gaW4gdG8gdGhlIHRlc3QJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQkJCQsAAABhcHAudGVzdG5ldAA="
delegate="DQAAAGFsaWNlLnRlc3RuZXQLAAAAYm9iLnRlc3RuZXQBAAAAAwAAAKHtzM4bwtMAAAAAAAAHAAAAAAAAAOgDAAAAAAAAAMVx4z4uNsLHKNYX6neojiMgyGl+rItGOt/AEouWgly/"
check() { # command [payload option, payload]
    local request=("$1" ${2:+"$2" "$3"})
    "$rust_qr" "${request[@]}" --no-compress --frames-out 10 "${session[@]}" --fragment-size 50 > "$work/rust.txt"
    node "$js/near-signer-qr.mjs" "${request[@]}" --no-compress --frames-out 10 "${session[@]}" --fragment-size 50 \
        > "$work/js.txt"
    diff "$work/rust.txt" "$work/js.txt"
    response="$("$sim" optical --auto-approve < "$work/rust.txt")"
    "$rust_qr" verify --response "$response" "${session[@]}" ${2:+"$2" "$3" --public-key "$public_key"} \
        > "$work/verified.json"
}
check pubkey
grep "\"publicKey\": \"$public_key\"" "$work/verified.json"
check sign-message --payload "$message"
grep '"verified": true' "$work/verified.json"
check sign-delegate --delegate "$delegate"
grep '"verified": true' "$work/verified.json"

echo "== a 300 KB contract deployment, compressed, 20% lost"
node "$js/scripts/make-deploy-tx.mjs" > "$work/deploy-tx.b64"
response="$("$rust_qr" sign-tx --tx-file "$work/deploy-tx.b64" --frames-out 3000 --loss 0.2 --shuffle \
    --fragment-size 800 "${session[@]}" --seed 7 | "$sim" optical --auto-approve)"
"$rust_qr" verify --response "$response" "${session[@]}" --tx-file "$work/deploy-tx.b64" --public-key "$public_key"

echo "== a quantum-safe account: the ML-DSA-65 signature verified"
pq_key="$("$sim" pubkey --key-type ml-dsa-65 2> /dev/null)"
pq_tx="$(cd "$js" && node --input-type=module -e '
import { buildTransaction } from "./borsh.mjs";
const [key] = process.argv.slice(1);
const tx = buildTransaction({ signerId: "alice.testnet", publicKey: key, nonce: 7n, receiverId: "bob.testnet",
    blockHash: new Uint8Array(32).fill(9), actions: [{ type: "Transfer", params: { deposit: 10n ** 24n } }] });
process.stdout.write(Buffer.from(tx).toString("base64"));
' "$pq_key")"
response="$("$rust_qr" sign-tx --tx "$pq_tx" --frames-out 400 --loss 0.3 --shuffle "${session[@]}" --seed 7 \
    | "$sim" optical --auto-approve)"
"$rust_qr" verify --response "$response" "${session[@]}" --tx "$pq_tx" --public-key "$pq_key" > "$work/verified.json"
grep '"verified": true' "$work/verified.json"

echo "== the same answer as the phone's loop of codes, read from its fourth code on"
"$rust_qr" sign-tx --tx "$pq_tx" --frames-out 60 "${session[@]}" \
    | "$sim" optical --auto-approve --answer-frames > "$work/answer.txt"
tail -n +4 "$work/answer.txt" > "$work/loop.txt"
grep -q '^NSR1:' "$work/loop.txt"
response="$("$rust_qr" receive < "$work/loop.txt" | sed -n 's/^ *"response": "\(.*\)".*$/\1/p')"
"$rust_qr" verify --response "$response" "${session[@]}" --tx "$pq_tx" --public-key "$pq_key" > "$work/verified.json"
grep '"verified": true' "$work/verified.json"
