# Security policy

Report vulnerabilities privately through GitHub's Security tab for `vitte-lang/apt-vitte`. If private reporting is unavailable, contact the maintainers using the Vitte organization contact listed on <https://vitte-lang.org/> and avoid posting exploit details publicly before coordination.

## APT trust model

- HTTPS protects transport; OpenPGP signatures authenticate repository metadata.
- APT sources must use a dedicated keyring through Deb822 `Signed-By`.
- `trusted=yes`, `apt-key`, unsigned repositories, and signature-check bypasses are forbidden.
- The public key and full fingerprint must be distributed separately from the repository metadata and checked before first use.
- Only a protected GitHub Actions environment may access the archive-signing secret.
- Private keys and passphrases must never enter source control, build artifacts, logs, or container layers.
- Publication stops when signing, `gpgv`, repository checksums, architecture checks, or package tests fail.

## Key lifecycle

Before enabling publication, maintainers must create the production OpenPGP key offline or in an approved HSM, configure its armored private key and passphrase as protected Actions secrets, record its full fingerprint in `config/archive-key-fingerprint.txt`, and publish the public key through the website and an independently trusted channel. The repository build must reject a secret whose fingerprint differs from the checked-in expected fingerprint. When rotating the key without a new Vitte version, increment the protected Actions variable `VITTE_APT_KEYRING_REVISION` so APT receives a newer `vitte-archive-keyring` package.

Rotation requires publishing the new public key and fingerprint first, shipping overlapping keyrings, testing dual-key verification, then switching the signer. Revocation instructions and a revocation certificate must be stored outside GitHub. Do not delete the old public key while signed repository metadata or clients may still depend on it.

## Supply chain

Vitte source is selected by immutable commit and checked against the source release tag. QBE is pinned by version, HTTPS URL, and SHA-256. Build containers use explicit distribution tags. Actions are reviewed and pinned to full commit SHAs before production signing is enabled.
