#!/usr/bin/env bash
set -Eeuo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
repository=${1:?usage: prepare-pages-site.sh REPREPRO_ROOT OUTPUT_DIR}
output=${2:?usage: prepare-pages-site.sh REPREPRO_ROOT OUTPUT_DIR}
channel=${VITTE_APT_PRIMARY_CHANNEL:-stable}
case $channel in stable|testing|nightly) ;; *) echo 'prepare-pages-site.sh: invalid primary channel' >&2; exit 2 ;; esac
custom_domain=${VITTE_APT_CUSTOM_DOMAIN:-}
repository_url=${VITTE_APT_REPOSITORY_URL:-https://vitte-lang.github.io/apt-vitte}
case $custom_domain:$repository_url in
	:https://vitte-lang.github.io/apt-vitte|apt.vitte-lang.org:https://apt.vitte-lang.org) ;;
	*) echo 'prepare-pages-site.sh: custom domain and repository URL do not match a supported hosting mode' >&2; exit 2 ;;
esac
[[ -s $repository/dists/$channel/InRelease && -s $repository/vitte-archive-keyring.gpg ]] || { echo 'prepare-pages-site.sh: signed repository output is incomplete' >&2; exit 1; }
mkdir -p "$output"
for path in dists pool vitte-archive-keyring.gpg KEY_FINGERPRINT.txt; do
	[[ -e $repository/$path ]] && cp -a "$repository/$path" "$output/"
done
cp "$repository"/vitte-archive-keyring_*.sha256 "$output/"
keyring_deb=$(find "$repository/pool/main/v/vitte-archive-keyring" -maxdepth 1 -name 'vitte-archive-keyring_*_all.deb' -type f | sort | tail -n 1)
[[ -s $keyring_deb ]] || { echo 'prepare-pages-site.sh: bootstrap keyring .deb is missing' >&2; exit 1; }
cp "$keyring_deb" "$output/"
sed "s|^DEFAULT_REPOSITORY_URL=.*$|DEFAULT_REPOSITORY_URL=$repository_url|" \
	"$repo_root/scripts/install-apt-repository.sh" > "$output/install-apt-repository.sh"
chmod 0755 "$output/install-apt-repository.sh"
if [[ ${VITTE_APT_CUSTOM_DOMAIN:-} == apt.vitte-lang.org ]]; then
	printf '%s\n' apt.vitte-lang.org > "$output/CNAME"
fi
cat > "$output/index.html" <<'HTML'
<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Vitte APT Repository</title>
<main>
  <h1>Vitte APT Repository</h1>
  <p>This HTTPS endpoint serves the signed Debian package repository for Vitte Language.</p>
  <p>Verify <a href="KEY_FINGERPRINT.txt">the archive signing key fingerprint</a> through the official Vitte website before installing the bootstrap keyring package.</p>
  <p>Published suites provide AMD64 and ARM64 packages. Repository metadata is OpenPGP signed and package files are indexed with SHA-256 digests.</p>
</main>
</html>
HTML
