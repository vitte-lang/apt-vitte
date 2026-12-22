# Deployment setup

The repository code can be published only after the external DNS and signing
prerequisites below are configured. The `apt-production` environment is a
release gate: missing credentials, DNS, signatures, test results, or the Pages
endpoint stop publication.

## GitHub Pages and DNS

1. In `vitte-lang/apt-vitte`, enable GitHub Pages with **GitHub Actions** as the
   deployment source.
2. At the DNS provider for `vitte-lang.org`, create a CNAME record for
   `apt.vitte-lang.org` pointing to `vitte-lang.github.io`.
3. Configure `apt.vitte-lang.org` as the Pages custom domain and enable HTTPS
   after GitHub has issued its certificate.
4. Add the repository Actions variable `VITTE_APT_CUSTOM_DOMAIN` with the exact
   value `apt.vitte-lang.org`.

The first publication checks that DNS resolves and HTTPS completes. The
post-deployment check requires successful HTTPS responses for the selected
suite's `InRelease`, `Release.gpg`, the keyring, and the repository landing
page.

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

Keep the repository variable `VITTE_APT_PUBLICATION_ENABLED` unset or set to
`false` during setup. Set it to `true` only after the signing secrets, full
fingerprint, Pages custom domain, DNS, and HTTPS certificate are ready. CI
build and integration jobs continue to run while the production deploy job is
gated off.

To rotate a key, publish the new key and fingerprint first, then increment the
`VITTE_APT_KEYRING_REVISION` Actions variable so the keyring package version
increases even when the upstream Vitte version does not. Retain the prior
public key during the transition. Follow the key lifecycle in `SECURITY.md`.

## Source release automation

The APT workflow supports `repository_dispatch` events with type
`vitte-release-published` and payload fields `source_ref` and `channel`. A
workflow in `vitte-lang/vitte` can send that event after publishing a release.
The source repository needs a narrowly scoped token with `contents: write` on
`vitte-lang/apt-vitte`, stored as `APT_VITTE_DISPATCH_TOKEN`. That event is
optional: the APT repository also polls the newest published Vitte release
daily and selects `testing` for a prerelease or `stable` for a full release.
Nightly runs are scheduled separately from the upstream `main` branch. A
maintainer can use workflow dispatch to retry a validated upstream release.

The APT workflow rejects stable builds from prereleases and testing builds
from stable releases. Both package architectures must build natively and pass
the full compiler tests and clean-container lifecycle matrix before the
protected signing job starts.

## Initial validation

Before enabling production signing, run the normal `APT packaging and
integration` workflow and inspect both architecture artifacts. The CI job
creates an ephemeral key solely for disposable signed-repository tests; that
key is not trusted by production and must never be copied into the production
environment.

The publication workflow also requires working, resolvable
`apt.vitte-lang.org` DNS and an HTTPS endpoint. Until those external settings
and the production key are ready, the package and repository must be described
as unpublished.
