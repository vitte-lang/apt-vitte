# Vitte APT Repository

This repository contains Debian packaging and publication automation for Vitte Language. The compiler source of truth remains [`vitte-lang/vitte`](https://github.com/vitte-lang/vitte). Binary packages are built from an immutable source commit or release tag; this repository does not carry compiler binaries.

## Current status

The stable APT suite is not yet published on GitHub Pages. The `vitte-lang/apt-vitte` release `DebianDécemebre2026` contains the existing Vitte `1.0+202612.3-1` AMD64 and ARM64 packages. The publication workflow verifies those release assets and their Debian metadata, tests APT installation on both architectures, then signs and deploys the `stable` suite. The default host is `https://vitte-lang.github.io/apt-vitte`; `https://apt.vitte-lang.org` is an optional custom domain. Do not configure this repository in APT until the signed suite is live and its fingerprint is published through an independently trusted Vitte channel.

The target package version is `1.0+202612.3-1`, built from the published Vitte version `1.0_12.2026_3`. The stable workflow uses the package files attached to the `DebianDécemebre2026` release instead of rebuilding them.

## Build and test with Docker

The builder uses a clean Ubuntu 22.04 container as the ABI baseline. The image is multi-architecture; use a native ARM64 Docker host for ARM64 builds and an AMD64 host for AMD64 builds. QBE 1.3 is downloaded from its pinned upstream URL and SHA-256 checked before it is built into the private Vitte path `/usr/lib/vitte/libexec/qbe`; the system QBE package is never replaced.

```sh
scripts/docker-build-deb.sh \
  --source-repo ../vitte \
  --source-ref <published-vitte-tag> \
  --output ./artifacts
```

The script refuses a Docker platform that does not match the container's native Debian architecture. It writes the binary `.deb`, Debian source package, build metadata, and checksums to the selected output directory. Running an AMD64 container through emulation on an ARM64 Mac is useful for smoke checks but does not count as native AMD64 validation; the release workflow uses native GitHub-hosted architecture runners.

## Install after publication

The stable setup becomes usable only after GitHub Pages, the signed keyring package, the `stable` suite, and an independently published key fingerprint have all been verified. The published `install-apt-repository.sh` checks the key against that fingerprint, configures a Deb822 source with `Signed-By`, detects `amd64` or `arm64`, installs the keyring package, and verifies that APT has a candidate for `vitte`. It never uses `apt-key`, `trusted=yes`, or disabled signature checks.

Do not run `sudo apt install vitte` until the repository is live and the setup
script has confirmed a candidate. The exact bootstrap command and verified
fingerprint will be published after the first signed stable deployment.

## Package scope

The binary package is limited to `vittec`, the `vitte` command and package manager, the hosted runtime, QBE 1.3 under `/usr/lib/vitte`, shell completions, manuals, and license notices. Core, IO, Math, JSON, editor programs, and editor extensions are not packaged. Vitte packages remain project-local and are fetched from the official Vitte package registry.

The Debian version maps the Vitte calendar identifier to an order-preserving form. For example, `1.0_12.2026_3` becomes Debian version `1.0+202612.3-1`; the original Vitte version is retained in package metadata and `vitte --version`.

## Channels and release safety

`stable`, `testing`, and `nightly` are separate signed suites. The stable workflow runs for a published APT release or by manual dispatch, validates release SHA-256 values and Debian metadata, then runs `apt-get update` and `apt-get install vitte` in native AMD64 and ARM64 Debian containers before requesting production signing. It restores saved release assets for existing suites before regenerating repository metadata. A missing signing secret or failed signature check stops publication.

GitHub Pages is the planned static host. The default endpoint is
`https://vitte-lang.github.io/apt-vitte`; `apt.vitte-lang.org` is optional and
requires DNS, HTTPS, and the matching Actions variable. The endpoint and
signing-key fingerprint must be validated before users are given install
commands. Previous package versions are retained in the pool and package
removal is not used as rollback; a prior version can be selected explicitly
while it remains in the suite.

## Supported validation scope

The automated matrix builds AMD64 and ARM64 packages and tests installation, the required compiler/backend/runtime checks from `vitte doctor`, Hello World compilation, registry access, Core/Math/IO compilation, a Snake-style fixture build, upgrade, reinstall, remove, and purge in clean Debian and Ubuntu images. The current CLI marks the absence of installed Vitte source packages as a `doctor` failure on a fresh minimal install; Core, IO, and Math are intentionally distributed separately and are installed and exercised by the package-manager smoke test. Linux Mint 22.1 is tested on AMD64. Zorin OS is not tested yet; its Ubuntu base is not a substitute for an OS-level test. Raspberry Pi OS and DietPi require native 64-bit ARM integration evidence before they are listed as individually validated. Kali rolling is tracked separately from stable Debian/Ubuntu compatibility.

The CI smoke test uses a small Snake-style fixture rather than `game/snake.vit`: the currently published Vitte source branch calls `read_line()`, which is not exported by the current IO registry package. The fixture tests the package imports and compiler pipeline without rewriting that upstream example during packaging validation.

No package is claimed compatible with i386 or ARM32. The official Debian archive is a separate destination and is not implied by this third-party APT repository.

## Repository layout

```text
config/                 Repository suites and release policy
packaging/debian/       debhelper rules, metadata, man pages and autopkgtest
packaging/docker/       Pinned Debian/Ubuntu build container definitions
scripts/                Build, test, repository generation and verification
tests/                  Static and repository integrity tests
.github/workflows/      Native architecture CI and guarded publication
```

See [SECURITY.md](SECURITY.md) for signing-key handling and [CONTRIBUTING.md](CONTRIBUTING.md) for build instructions.
See [DEPLOYMENT.md](DEPLOYMENT.md) for the DNS, Pages, secret, and release-dispatch setup required to activate publication.
