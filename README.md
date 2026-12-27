# near-signer-qr

The computer's side of NEAR Signer's camera transfer. [NEAR Signer](https://github.com/near/near-signer-ios)
is an iPhone app that keeps NEAR keys like a hardware wallet. Without Bluetooth, a request travels to
the phone as a loop of QR codes on the computer's screen, and the phone answers with one QR code
whose text is typed or pasted back (a loop of codes for a quantum-safe key, whose answers are longer).

The crate encodes the requests, parses and checks the answers, and runs the whole exchange in a
terminal, for command-line tools such as near-cli-rs. The request codes are `NS1:` frames of
base45 text carrying a fountain code, so the phone can start reading at any code and miss some. The
wire format is in the [NEAR Signer README](https://github.com/near/near-signer-ios#readme), "Camera
transfer (QR codes)"; the app (Swift) and
[near-connect-near-signer](https://github.com/near/near-connect-near-signer) (JavaScript) implement
the same bytes.

| Repository | What it is |
|---|---|
| [near-signer-ios](https://github.com/near/near-signer-ios) | the app, and the specification of the format |
| [near-connect-near-signer](https://github.com/near/near-connect-near-signer) | the camera transfer in JavaScript: the near-connect executor, a browser page and a Node.js command |
| [near-signer-connector-rs](https://github.com/near/near-signer-connector-rs) | this one: the `near-signer-qr` crate and command |

## Library

```rust
use near_signer_qr::{terminal, verify, Kind, Request};

/// Asks the phone to sign `transaction` (borsh-serialized) with the key at the default path.
fn sign(transaction: Vec<u8>, public_key: &[u8; 32]) -> Result<[u8; 64], Box<dyn std::error::Error>> {
    let request = Request::new(Kind::Transaction, "m/44'/397'/0'/0'/1'", transaction)?;
    // Draws the codes until the phone's answer is typed under them.
    let response = terminal::run(&request, &terminal::Options::default())?;
    let signature = response.signature().ok_or(response.status_message())?;
    let digest = request.digest().ok_or("a signing request has a digest")?;
    if !verify(public_key, &digest, &signature) {
        return Err("the signature doesn't verify against the public key".into());
    }
    Ok(signature)
}
```

`Kind` selects what the phone does, with the payload the Ledger NEAR app takes for the same
instruction: `PublicKey` (no payload), `Transaction` (`borsh(Transaction)`), `Nep413`
(`borsh(Payload)` of a NEP-413 message) and `Nep366` (`borsh(DelegateAction)`). The path is exactly
five hardened levels under `44'/397'`.

The pieces are public for tools that draw the codes themselves: `Request::message_for_transfer` and
`Sender` make the frame texts, `Response::parse` reads the answer, `terminal::Session` animates the
codes under a prompt of your own, and `Receiver` is the phone's side.

## Command line

```bash
cargo install near-signer-qr
near-signer-qr pubkey [--path "m/44'/397'/0'/0'/1'"] [--key-type ed25519|ml-dsa-65]
near-signer-qr sign-tx --tx BASE64 [--path …] [--public-key ed25519:…]
near-signer-qr sign-message --payload BASE64 [--path …] [--public-key ed25519:…]
near-signer-qr sign-delegate --delegate BASE64 [--path …] [--public-key ed25519:…]
```

Each command shows the request as QR codes and asks for the code under the phone's answer.
`--key-type` picks the classic or the quantum-safe key; signing follows the type of the key the request
or `--public-key` names. The top of `src/main.rs` lists every option. The commands and options match near-connect-near-signer's `near-signer-qr.mjs`.

## Development

This repository is near-signer-connector-rs; the crate it publishes is `near-signer-qr`.

```bash
cargo test
scripts/test-interop.sh
```

`cargo test` runs the unit tests: the wire format's shared vectors, NEP-645's and NEP-649's, and a
key, transaction and signature made with near-api-js. `scripts/test-interop.sh` checks the crate
against the other two implementations. The JavaScript sender's codes go into this receiver, both
senders must make the same codes, and `near-signer-sim` (the app's signing core) answers every kind of
request, a 300 KB deployment and a quantum-safe account's transfer among them, with codes lost and
reordered. CI runs it against the other two repositories' `main`, and theirs run it too. It needs
Node.js and checkouts of near-signer-ios (with the simulator built) and near-connect-near-signer next
to this one; the top of the script says how.

The wire format is specified in near-signer-ios, so a change to it starts there; "Changing the
format" in that README gives the order.

release-plz opens a `chore: release` pull request from the conventional commits on `main`; merging it
publishes the crate and tags the commit `near-signer-qr-v<version>`. It uses the organization secrets
`CARGO_REGISTRY_TOKEN` and `NEARPROTOCOL_CI_PR_ACCESS`.

## License

MIT, see [LICENSE](LICENSE).
