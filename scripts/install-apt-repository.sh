#!/usr/bin/env bash
set -Eeuo pipefail

DEFAULT_REPOSITORY_URL=https://vitte-lang.github.io/apt-vitte
repository_url=${VITTE_APT_REPOSITORY_URL:-$DEFAULT_REPOSITORY_URL}
fingerprint=
install_vitte=0

usage() {
	cat <<'EOF'
Usage: install-apt-repository.sh --fingerprint FPR [--repository-url URL] [--install]

Configure the signed Vitte APT stable suite. Obtain the full archive-key
fingerprint from an independently trusted Vitte channel before running.
Supported URLs:
  https://vitte-lang.github.io/apt-vitte
  https://apt.vitte-lang.org
EOF
}

while (($#)); do
	case $1 in
		--fingerprint) (($# >= 2)) || { usage >&2; exit 2; }; fingerprint=${2^^}; shift 2 ;;
		--repository-url) (($# >= 2)) || { usage >&2; exit 2; }; repository_url=$2; shift 2 ;;
		--install) install_vitte=1; shift ;;
		--help|-h) usage; exit 0 ;;
		*) printf 'install-apt-repository.sh: unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
	esac
done

[[ $fingerprint =~ ^[A-F0-9]{40,64}$ ]] || {
	echo 'install-apt-repository.sh: provide the independently verified full archive-key fingerprint' >&2
	exit 2
}
case $repository_url in
	https://apt.vitte-lang.org|https://vitte-lang.github.io/apt-vitte) ;;
	*) echo 'install-apt-repository.sh: unsupported repository URL' >&2; exit 2 ;;
esac
[[ $(id -u) -eq 0 ]] || { echo 'install-apt-repository.sh must run as root (for example via sudo)' >&2; exit 2; }

architecture=$(dpkg --print-architecture)
case $architecture in
	amd64|arm64) ;;
	*) echo "install-apt-repository.sh: unsupported architecture: $architecture (supported: amd64, arm64)" >&2; exit 2 ;;
esac
for tool in apt-get apt-cache awk dpkg id install mktemp; do
	command -v "$tool" >/dev/null 2>&1 || { echo "install-apt-repository.sh: missing required tool: $tool" >&2; exit 2; }
done

sources_file=/etc/apt/sources.list.d/vitte.sources
key_file=/usr/share/keyrings/vitte-archive-keyring.gpg
[[ ! -e $sources_file ]] || {
	echo "$sources_file already exists; inspect or remove the existing Vitte source before retrying" >&2
	exit 1
}

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends ca-certificates curl gnupg
for tool in curl gpg; do
	command -v "$tool" >/dev/null 2>&1 || { echo "install-apt-repository.sh: missing required tool after installation: $tool" >&2; exit 2; }
done

work=$(mktemp -d "${TMPDIR:-/tmp}/vitte-apt-bootstrap.XXXXXXXX")
created_key=0
created_sources=0
setup_completed=0
cleanup() {
	status=$?
	rm -rf -- "$work"
	if ((status != 0 && setup_completed == 0)); then
		if ((created_sources)); then rm -f -- "$sources_file"; fi
		if ((created_key)); then rm -f -- "$key_file"; fi
	fi
}
trap cleanup EXIT
curl --fail --show-error --location --retry 3 --proto '=https' --tlsv1.2 \
	"$repository_url/vitte-archive-keyring.gpg" -o "$work/archive-keyring.gpg"
actual_fingerprint=$(gpg --batch --show-keys --with-colons "$work/archive-keyring.gpg" |
	awk -F: '$1 == "fpr" { print toupper($10); exit }')
[[ $actual_fingerprint == "$fingerprint" ]] || {
	echo 'install-apt-repository.sh: downloaded archive key does not match the independently verified fingerprint' >&2
	exit 1
}

install -d -m 0755 /usr/share/keyrings /etc/apt/sources.list.d
if [[ -e $key_file ]]; then
	existing_fingerprint=$(gpg --batch --show-keys --with-colons "$key_file" |
		awk -F: '$1 == "fpr" { print toupper($10); exit }')
	[[ $existing_fingerprint == "$fingerprint" ]] || {
		echo "$key_file exists with a different key; refusing to replace it" >&2
		exit 1
	}
else
	install -m 0644 "$work/archive-keyring.gpg" "$key_file"
	created_key=1
fi
cat > "$work/vitte.sources" <<EOF
Types: deb
URIs: $repository_url
Suites: stable
Components: main
Architectures: $architecture
Signed-By: $key_file
EOF
install -m 0644 "$work/vitte.sources" "$sources_file"
created_sources=1

apt-get update
apt-get install -y vitte-archive-keyring
setup_completed=1
apt-get update
candidate=$(apt-cache policy vitte | awk '/^[[:space:]]*Candidate:/ { print $2; exit }')
[[ -n $candidate && $candidate != '(none)' ]] || {
	echo 'install-apt-repository.sh: the signed stable suite has no installable vitte candidate' >&2
	exit 1
}
printf 'Vitte APT repository configured; vitte candidate: %s (%s)\n' "$candidate" "$architecture"
if ((install_vitte)); then
	apt-get install -y vitte
fi
