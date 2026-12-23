# Changelog

## Unreleased

- Added a secure bootstrap script that verifies the archive-key fingerprint,
  detects supported architectures, and checks for an APT candidate.
- Added GitHub Pages project-URL hosting as the default when the custom
  `apt.vitte-lang.org` domain is unavailable.
- Added Debian source and binary packaging for native AMD64 and ARM64 builds.
- Added pinned QBE 1.3, full compiler test execution, Lintian checks, and package
  payload exclusions for optional libraries and editors.
- Installed the compiler VERSION at the runtime root used by the package
  manager, enabling registry compatibility checks on system installations.
- Prevented Python bytecode from polluting package-owned runtime directories so
  package removal and purge can cleanly remove the system installation.
- Added signed `stable`, `testing`, and `nightly` repository generation,
  fingerprint checks, package-index hash verification, and APT candidate/download
  verification without requiring the CI runner to own the `_apt` account.
- Added Docker CI for clean Debian, Ubuntu, Kali, and Linux Mint package lifecycle
  tests, plus protected GitHub Pages publication automation.
- The production signing key, DNS, Pages settings, and independent fingerprint
  publication are external prerequisites. No official APT package is published
  until those gates and the full CI matrix pass.
