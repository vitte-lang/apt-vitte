#!/usr/bin/env bash
set -Eeuo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
script=$repo_root/scripts/install-apt-repository.sh

for file in \
	"$script" \
	"$repo_root/scripts/build-keyring-deb.sh" \
	"$repo_root/scripts/check-hosting.sh" \
	"$repo_root/scripts/generate-repository.sh" \
	"$repo_root/scripts/import-release-assets.sh" \
	"$repo_root/scripts/prepare-pages-site.sh"; do
	bash -n "$file"
done
bash -n "$repo_root/tests/apt-install-smoke.sh"
"$script" --help >/dev/null
"$repo_root/scripts/import-release-assets.sh" --help >/dev/null

if "$script" --fingerprint invalid >/dev/null 2>&1; then
	echo 'installer accepted an invalid archive fingerprint' >&2
	exit 1
fi

if "$script" --fingerprint AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA \
	--repository-url http://example.invalid >/dev/null 2>&1; then
	echo 'installer accepted an unsupported or insecure repository URL' >&2
	exit 1
fi

work=$(mktemp -d "${TMPDIR:-/tmp}/vitte-pages-validation.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT HUP INT TERM
repository=$work/repository
mkdir -p "$repository/dists/stable" "$repository/pool/main/v/vitte-archive-keyring"
printf 'signed metadata\n' > "$repository/dists/stable/InRelease"
printf 'public key\n' > "$repository/vitte-archive-keyring.gpg"
printf 'fingerprint\n' > "$repository/KEY_FINGERPRINT.txt"
printf 'checksum\n' > "$repository/vitte-archive-keyring_1_all.sha256"
printf 'package\n' > "$repository/pool/main/v/vitte-archive-keyring/vitte-archive-keyring_1_all.deb"

fallback_site=$work/fallback
env -u VITTE_APT_CUSTOM_DOMAIN -u VITTE_APT_REPOSITORY_URL \
	"$repo_root/scripts/prepare-pages-site.sh" "$repository" "$fallback_site"
grep -Fx 'DEFAULT_REPOSITORY_URL=https://vitte-lang.github.io/apt-vitte' \
	"$fallback_site/install-apt-repository.sh" >/dev/null
[[ ! -e $fallback_site/CNAME ]]

custom_site=$work/custom
VITTE_APT_CUSTOM_DOMAIN=apt.vitte-lang.org \
VITTE_APT_REPOSITORY_URL=https://apt.vitte-lang.org \
	"$repo_root/scripts/prepare-pages-site.sh" "$repository" "$custom_site"
grep -Fx 'DEFAULT_REPOSITORY_URL=https://apt.vitte-lang.org' \
	"$custom_site/install-apt-repository.sh" >/dev/null
grep -Fx 'apt.vitte-lang.org' "$custom_site/CNAME" >/dev/null

echo 'APT bootstrap installer argument validation passed.'
