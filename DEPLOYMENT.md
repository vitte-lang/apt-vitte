# Deployment setup

The repository code can be published only after the signing prerequisites
below are configured. The `apt-production` environment is a release gate:
missing credentials, signatures, test results, or the Pages endpoint stop
publication.

## GitHub Pages hosting

1. In `vitte-lang/apt-vitte`, enable GitHub Pages with **GitHub Actions** as the
   deployment source.
2. With no custom domain configured, the repository uses the project Pages URL:
   `https://vitte-lang.github.io/apt-vitte`.
3. To use `https://apt.vitte-lang.org` instead, create a DNS CNAME for that
   host pointing to `vitte-lang.github.io`, configure it as the Pages custom
   domain, enable HTTPS after GitHub issues its certificate, and set the
   repository Actions variable `VITTE_APT_CUSTOM_DOMAIN` to exactly
   `apt.vitte-lang.org`.

The preflight checks DNS and HTTPS for the selected URL. The post-deployment
check requires successful HTTPS responses for the selected suite's `InRelease`,
`Release.gpg`, the keyring, and the repository landing page, including the
project path when using the default Pages URL.

## Archive signing key

Create the production OpenPGP signing key offline or in an approved HSM. Do not
generate the production key in a GitHub runner. Export the armored secret key
and configure these secrets in the protected `apt-production` environment:

- `VITTE_APT_GPG_PRIVATE_KEY`: ASCII-armored private key.
- `VITTE_APT_GPG_PASSPHRASE`: passphrase for the signing key.

Put the full primary fingerprint in `config/archive-key-fingerprint.txt` and
publish the public key and fingerprint on an independently trusted Vitte
channel before enabling publication. The workflow rejects a signing key that
does not match the pinned fingerprint. Protect the environment with required
reviewers and restrict who can update secrets and repository variables.

The production workflow can be run after the signing secrets, full fingerprint,
and GitHub Pages are ready (and DNS/HTTPS too when using the custom domain).
Its disposable validation jobs run before the protected production signing job.

To rotate a key, publish the new key and fingerprint first, then increment the
`VITTE_APT_KEYRING_REVISION` Actions variable so the keyring package version
increases even when the upstream Vitte version does not. Retain the prior
public key during the transition. Follow the key lifecycle in `SECURITY.md`.

## Stable package release automation

The stable workflow runs when a release is published in `vitte-lang/apt-vitte`
or through **Actions → Publish signed Vitte APT stable suite → Run workflow**.
The manual input defaults to `DebianDécemebre2026`. It downloads the existing
AMD64 and ARM64 `.deb` files and matching `.sha256` assets, checks the release
API digests and sizes, and verifies the Debian package name, version,
architecture, dependencies, and embedded Vitte version.

Before production signing, the workflow signs a disposable test repository and
runs `apt-get update` and `apt-get install vitte` in native AMD64 and ARM64
Debian containers. The production job uses only the `apt-production`
environment secrets and the fingerprint pinned in
`config/archive-key-fingerprint.txt`. It restores retained assets for every
existing suite, adds the validated stable release, and republishes all of the
available suites. After generation, the workflow stores a versioned
`apt-stable-*` release with the package and keyring assets so later repository
rebuilds retain this package version.

## Initial validation

The publication workflow validates the release assets and performs the native
AMD64 and ARM64 APT install checks before the `apt-production` environment is
entered. Its disposable test key is never trusted by production and must not
be copied into the production environment.

Until GitHub Pages and the production key are ready, the package and repository
must be described as unpublished. The custom domain is optional; the project
Pages URL is the supported fallback.
