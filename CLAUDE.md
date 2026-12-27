# near-signer-connector-rs

The Rust side of NEAR Signer's camera transfer (QR codes): the `near-signer-qr` crate, for
command-line tools such as near-cli-rs, and a binary of the same name. The repository and the crate have different names; the
crate keeps the one it is published under. README.md describes both.

## Commands

- `cargo fmt --check`, `cargo clippy --all-targets -- -D warnings`, `cargo test`.
- `scripts/test-interop.sh` checks the crate against near-connect-near-signer (JavaScript) and
  `near-signer-sim` from near-signer-ios (Swift); it needs both checkouts next to this one.

## Rules

- The wire format is specified in near-signer-ios's README ("Camera transfer"). The three
  implementations must stay byte for byte compatible; `cargo test` holds shared vectors. That README's
  "Changing the format" gives the order of a change.
- The CI of near-signer-ios and near-connect-near-signer runs `scripts/test-interop.sh`: keep its name
  and its environment variables, or change them there too.
- The binary keeps the commands and options of near-connect-near-signer's `near-signer-qr.mjs`.
- The crate is published for other tools to build on: a breaking change needs a version that says so.
- `rust-version` in Cargo.toml is checked by CI.
- Commits follow Conventional Commits: release-plz writes CHANGELOG.md and picks the version from
  them. Don't edit either by hand.
