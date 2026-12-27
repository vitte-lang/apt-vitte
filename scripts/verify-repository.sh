#!/usr/bin/env bash
set -Eeuo pipefail

channel='' repository='' fingerprint=''
while (($#)); do
	case $1 in
		--channel) (($# >= 2)) || exit 2; channel=$2; shift 2 ;;
		--repository) (($# >= 2)) || exit 2; repository=$2; shift 2 ;;
		--fingerprint) (($# >= 2)) || exit 2; fingerprint=${2^^}; shift 2 ;;
		--help|-h) echo 'Usage: verify-repository.sh --channel stable|testing|nightly --repository DIR --fingerprint FPR'; exit 0 ;;
		*) echo "verify-repository.sh: unknown argument: $1" >&2; exit 2 ;;
	esac
done

case $channel in stable|testing|nightly) ;; *) echo 'verify-repository.sh: invalid channel' >&2; exit 2 ;; esac
[[ -d $repository && -s $repository/vitte-archive-keyring.gpg && $fingerprint =~ ^[A-F0-9]{40,64}$ ]] || { echo 'verify-repository.sh: repository/keyring/fingerprint input is incomplete' >&2; exit 2; }
for tool in gpgv apt-get apt-cache dpkg-deb; do command -v "$tool" >/dev/null 2>&1 || { echo "verify-repository.sh: missing $tool" >&2; exit 2; }; done

release=$repository/dists/$channel/InRelease
[[ -s $release && -s $repository/dists/$channel/Release && -s $repository/dists/$channel/Release.gpg ]] || { echo "verify-repository.sh: signed $channel Release files are missing" >&2; exit 1; }
status=$(gpgv --status-fd 1 --keyring "$repository/vitte-archive-keyring.gpg" "$release" 2>/dev/null)
printf '%s\n' "$status" | awk -v expected="$fingerprint" '$2 == "VALIDSIG" && (toupper($3) == expected || toupper($NF) == expected) { valid=1 } END { exit !valid }' || { echo 'verify-repository.sh: InRelease signature fingerprint is invalid' >&2; exit 1; }
gpgv --keyring "$repository/vitte-archive-keyring.gpg" "$repository/dists/$channel/Release.gpg" "$repository/dists/$channel/Release" >/dev/null

for arch in amd64 arm64; do
	index=$repository/dists/$channel/main/binary-$arch/Packages.gz
	[[ -s $index ]] || { echo "verify-repository.sh: missing compressed Packages index for $arch" >&2; exit 1; }
done
if [[ -e $repository/dists/$channel/main/source/Sources.gz && ! -s $repository/dists/$channel/main/source/Sources.gz ]]; then
	echo 'verify-repository.sh: source index is empty or unreadable' >&2
	exit 1
fi
python3 - "$repository" "$channel" <<'PY'
import gzip, hashlib, pathlib, sys
root = pathlib.Path(sys.argv[1]).resolve()
suite = sys.argv[2]
for arch in ("amd64", "arm64"):
    index = root / "dists" / suite / "main" / f"binary-{arch}" / "Packages.gz"
    entries = gzip.decompress(index.read_bytes()).decode("utf-8").strip().split("\n\n")
    packages = [dict(line.split(": ", 1) for line in block.splitlines() if ": " in line) for block in entries]
    matches = [item for item in packages if item.get("Package") == "vitte" and item.get("Architecture") == arch]
    if not matches:
        raise SystemExit(f"missing vitte package entry for {arch}")
    for item in matches:
        path = (root / item["Filename"]).resolve()
        if root not in path.parents or not path.is_file():
            raise SystemExit(f"package path escapes or is missing: {item['Filename']}")
        data = path.read_bytes()
        if len(data) != int(item["Size"]) or hashlib.sha256(data).hexdigest() != item["SHA256"]:
            raise SystemExit(f"package size or SHA-256 mismatch: {item['Filename']}")
PY

temp=$(mktemp -d "${TMPDIR:-/tmp}/vitte-apt-verify.XXXXXXXX")
trap 'rm -rf -- "$temp"' EXIT HUP INT TERM
mkdir -p "$temp/lists/partial" "$temp/cache/archives/partial" "$temp/etc/apt/sources.list.d"
chmod 0755 "$temp" "$temp/lists" "$temp/cache" "$temp/cache/archives" "$temp/etc" "$temp/etc/apt" "$temp/etc/apt/sources.list.d"
repository_uri=$(python3 - "$repository" <<'PY'
from pathlib import Path
import sys
print(Path(sys.argv[1]).resolve().as_uri())
PY
)
printf 'deb [arch=amd64,arm64 signed-by=%s/vitte-archive-keyring.gpg] %s %s main\n' "$(cd "$repository" && pwd -P)" "$repository_uri" "$channel" > "$temp/sources.list"
apt-get \
	-o "APT::Sandbox::User=$(id -un)" \
	-o "Dir::Etc::sourcelist=$temp/sources.list" \
	-o Dir::Etc::sourceparts=- \
	-o "Dir::State::lists=$temp/lists" \
	-o "Dir::Cache=$temp/cache" \
	-o "Dir::Cache::archives=$temp/cache/archives" \
	-o APT::Get::List-Cleanup=0 update

cache=$(apt-cache \
	-o "Dir::Etc::sourcelist=$temp/sources.list" \
	-o Dir::Etc::sourceparts=- \
	-o "Dir::State::lists=$temp/lists" \
	policy vitte)
printf '%s\n' "$cache" | grep -F 'Candidate:' | grep -Fv '(none)' >/dev/null || { echo 'verify-repository.sh: APT did not see a package candidate' >&2; exit 1; }
candidate=$(printf '%s\n' "$cache" | awk '/Candidate:/ {print $2; exit}')
mkdir -p "$temp/download"
(cd "$temp/download" && apt-get \
	-o "APT::Sandbox::User=$(id -un)" \
	-o "Dir::Etc::sourcelist=$temp/sources.list" \
	-o Dir::Etc::sourceparts=- \
	-o "Dir::State::lists=$temp/lists" \
	-o "Dir::Cache=$temp/cache" \
	-o "Dir::Cache::archives=$temp/cache/archives" \
	-o APT::Get::List-Cleanup=0 \
	download "vitte=$candidate")
downloaded=$(find "$temp/download" -maxdepth 1 -name 'vitte_*.deb' -type f -print -quit)
[[ -s $downloaded ]] || { echo 'verify-repository.sh: APT did not download the indexed package' >&2; exit 1; }
printf 'Verified %s: signatures, AMD64/ARM64 package hashes, APT candidate discovery and package download\n' "$channel"
