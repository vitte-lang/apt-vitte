#!/usr/bin/env bash
set -Eeuo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
public_key=
expected_fingerprint=
upstream_version=
output_dir=$repo_root/artifacts
repository_url=${VITTE_APT_REPOSITORY_URL:-https://vitte-lang.github.io/apt-vitte}
debian_revision=${VITTE_APT_KEYRING_REVISION:-1}

usage() {
	cat <<'EOF'
Usage: build-keyring-deb.sh --public-key FILE --fingerprint FPR
                            --upstream-version VERSION [--repository-url URL]
                            [--output DIR]
Build the architecture-independent bootstrap keyring package.
EOF
}
while (($#)); do
	case $1 in
		--public-key) (($# >= 2)) || { usage >&2; exit 2; }; public_key=$2; shift 2 ;;
		--fingerprint) (($# >= 2)) || { usage >&2; exit 2; }; expected_fingerprint=$2; shift 2 ;;
		--upstream-version) (($# >= 2)) || { usage >&2; exit 2; }; upstream_version=$2; shift 2 ;;
		--repository-url) (($# >= 2)) || { usage >&2; exit 2; }; repository_url=$2; shift 2 ;;
		--output) (($# >= 2)) || { usage >&2; exit 2; }; output_dir=$2; shift 2 ;;
		--help|-h) usage; exit 0 ;;
		*) printf 'build-keyring-deb.sh: unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
	esac
done

[[ -s $public_key && $expected_fingerprint =~ ^[A-Fa-f0-9]{40,64}$ && -n $upstream_version && $debian_revision =~ ^[1-9][0-9]*$ ]] || { usage >&2; exit 2; }
case $repository_url in
	https://apt.vitte-lang.org|https://vitte-lang.github.io/apt-vitte) ;;
	*) echo 'build-keyring-deb.sh: unsupported APT repository URL' >&2; exit 2 ;;
esac
for tool in gpg dpkg-deb sha256sum python3; do command -v "$tool" >/dev/null 2>&1 || { echo "build-keyring-deb.sh: missing $tool" >&2; exit 2; }; done

expected_fingerprint=${expected_fingerprint^^}
actual_fingerprint=$(gpg --batch --show-keys --with-colons "$public_key" | awk -F: '$1 == "fpr" { print toupper($10); exit }')
[[ $actual_fingerprint == "$expected_fingerprint" ]] || { echo 'build-keyring-deb.sh: public key fingerprint mismatch' >&2; exit 1; }
debian_version=$(python3 - "$upstream_version" "$debian_revision" <<'PY'
import re, sys
match = re.fullmatch(r"([0-9]+\.[0-9]+)_([0-9]{1,2})\.([0-9]{4})(?:_([0-9]+))?", sys.argv[1])
if not match:
    raise SystemExit("invalid Vitte calendar version")
prefix, month, year, iteration = match.groups()
revision = sys.argv[2]
if not re.fullmatch(r"[1-9][0-9]*", revision):
    raise SystemExit("invalid keyring Debian revision")
print(f"{prefix}+{year}{int(month):02d}" + (f".{iteration}" if iteration else "") + f"-{revision}")
PY
)
SOURCE_DATE_EPOCH=$(python3 - "$upstream_version" <<'PY'
import datetime, re, sys
parts = re.fullmatch(r"[0-9]+\.[0-9]+_([0-9]{1,2})\.([0-9]{4})(?:_[0-9]+)?", sys.argv[1])
if not parts:
    raise SystemExit("invalid Vitte calendar version")
month = int(parts.group(1))
year = int(parts.group(2))
print(int(datetime.datetime(year, month, 1, tzinfo=datetime.timezone.utc).timestamp()))
PY
)
export SOURCE_DATE_EPOCH

mkdir -p "$output_dir"
output_dir=$(CDPATH='' cd -- "$output_dir" && pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/vitte-keyring.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT HUP INT TERM
package_root=$work/package
install -d -m 0755 "$package_root/DEBIAN" "$package_root/usr/share/keyrings" "$package_root/usr/share/doc/vitte-archive-keyring" "$package_root/etc/apt/sources.list.d"
install -m 0644 "$public_key" "$package_root/usr/share/keyrings/vitte-archive-keyring.gpg"
sed "s|@VITTE_APT_REPOSITORY_URL@|$repository_url|g" \
	"$repo_root/packaging/keyring/vitte.sources" \
	> "$package_root/etc/apt/sources.list.d/vitte.sources"
chmod 0644 "$package_root/etc/apt/sources.list.d/vitte.sources"
install -m 0644 "$repo_root/packaging/keyring/README.txt" "$package_root/usr/share/doc/vitte-archive-keyring/README"
cat > "$package_root/DEBIAN/control" <<EOF
Package: vitte-archive-keyring
Version: ${debian_version}
Section: misc
Priority: optional
Architecture: all
Maintainer: Vitte Language Packaging <vitte-lang@users.noreply.github.com>
Description: trusted public key for the Vitte APT repository
 Installs the Vitte archive public key and enables the signed stable Deb822
 APT source. Verify the independently published key fingerprint before
 bootstrapping this package.
EOF
printf '%s\n' '/etc/apt/sources.list.d/vitte.sources' > "$package_root/DEBIAN/conffiles"
printf 'Package: vitte-archive-keyring\nVersion: %s\nFingerprint: %s\n' "$debian_version" "$expected_fingerprint" > "$package_root/usr/share/doc/vitte-archive-keyring/metadata.txt"

package_file=$output_dir/vitte-archive-keyring_${debian_version}_all.deb
dpkg-deb --build --root-owner-group "$package_root" "$package_file" >/dev/null
dpkg-deb --contents "$package_file" | tee "$output_dir/vitte-archive-keyring_${debian_version}_all.contents.txt"
(cd "$output_dir" && sha256sum "$(basename "$package_file")" > "$(basename "${package_file%.deb}").sha256")
printf 'Built %s (key fingerprint %s)\n' "$(basename "$package_file")" "$expected_fingerprint"
