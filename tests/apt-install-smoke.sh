#!/usr/bin/env bash
set -Eeuo pipefail

repository=${1:?usage: apt-install-smoke.sh REPOSITORY SUITE EXPECTED_VERSION EXPECTED_ARCH}
suite=${2:?usage: apt-install-smoke.sh REPOSITORY SUITE EXPECTED_VERSION EXPECTED_ARCH}
expected_version=${3:?usage: apt-install-smoke.sh REPOSITORY SUITE EXPECTED_VERSION EXPECTED_ARCH}
expected_arch=${4:?usage: apt-install-smoke.sh REPOSITORY SUITE EXPECTED_VERSION EXPECTED_ARCH}
[[ $(id -u) -eq 0 ]] || { echo 'apt-install-smoke.sh must run as root in a disposable Debian container' >&2; exit 2; }
[[ $(dpkg --print-architecture) == "$expected_arch" ]] || {
	echo "runner architecture does not match expected package: $expected_arch" >&2
	exit 1
}
[[ -s $repository/vitte-archive-keyring.gpg && -s $repository/dists/$suite/InRelease ]] || {
	echo 'signed test repository is incomplete' >&2
	exit 1
}

install -d -m 0755 /usr/share/keyrings /etc/apt/sources.list.d
install -m 0644 "$repository/vitte-archive-keyring.gpg" /usr/share/keyrings/vitte-archive-keyring.gpg
cat > /etc/apt/sources.list.d/vitte-test.sources <<EOF
Types: deb
URIs: file:$repository
Suites: $suite
Components: main
Architectures: $expected_arch
Signed-By: /usr/share/keyrings/vitte-archive-keyring.gpg
EOF

apt-get update
candidate=$(apt-cache policy vitte | awk '/^[[:space:]]*Candidate:/ { print $2; exit }')
[[ $candidate == "$expected_version" ]] || {
	echo "APT candidate mismatch: expected $expected_version, got ${candidate:-none}" >&2
	exit 1
}
apt-get install -y --no-install-recommends vitte
installed=$(dpkg-query -W -f='${Package} ${Version} ${Architecture}' vitte)
[[ $installed == "vitte $expected_version $expected_arch" ]] || {
	echo "installed package metadata mismatch: $installed" >&2
	exit 1
}
printf 'apt-get update and apt-get install vitte passed for %s (%s)\n' "$expected_arch" "$expected_version"
