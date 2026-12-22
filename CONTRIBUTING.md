# Contributing

The compiler implementation and release version come from `vitte-lang/vitte`. Packaging changes belong here; do not copy source files or old compiler binaries into this repository.

## Prerequisites

- Docker Engine or Docker Desktop with multi-architecture image support.
- Git.
- For an architecture claim, a native Docker host of the target architecture. Emulation is suitable for development smoke checks only.

## Build

```sh
scripts/docker-build-deb.sh \
  --source-repo ../vitte \
  --source-ref <immutable-tag-or-commit> \
  --output ./artifacts
```

The build downloads the QBE source archive declared in `config/qbe.json`, verifies SHA-256, compiles the pinned upstream source, builds the compiler from the selected Vitte commit, generates Debian source and binary packages, and records the source commit. The builder never uses a checked-in `.bin` or `.o` file.

## Validate

The workflows run compiler tests before packaging, run `lintian` on source and binary artifacts, and install packages in clean Debian and Ubuntu containers. A release must have passing native AMD64 and ARM64 jobs. Validation for derivative operating systems must be reported separately and may not be inferred from package-manager family alone.

## Release changes

- Stable packaging requires a non-draft, non-prerelease release in `vitte-lang/vitte`.
- Testing packaging requires a published prerelease.
- Nightly packaging follows `main` and is never copied into `stable` automatically.
- Repository metadata and package files are staged together, verified, signed, and deployed as one Pages artifact.
- Never commit private keys, key passphrases, `.deb` artifacts, or generated repository state.
- Never bypass APT signature verification.

Discuss license metadata or package-scope changes before distributing artifacts. The Vitte source tree contains more than one license notice; the packaging record must continue to preserve each applicable upstream license.
