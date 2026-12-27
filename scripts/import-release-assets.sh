#!/usr/bin/env bash
set -Eeuo pipefail

release_repository=${VITTE_APT_RELEASE_REPOSITORY:-vitte-lang/apt-vitte}
release_tag=
output=

usage() {
	cat <<'EOF'
Usage: import-release-assets.sh --tag RELEASE_TAG --output DIR

Downloads the vitte AMD64 and ARM64 .deb files from a published APT release,
then checks release SHA-256 digests, checksum assets, and Debian metadata.
Requires gh, dpkg-deb, and Python 3.
EOF
}
while (($#)); do
	case $1 in
		--tag) (($# >= 2)) || { usage >&2; exit 2; }; release_tag=$2; shift 2 ;;
		--output) (($# >= 2)) || { usage >&2; exit 2; }; output=$2; shift 2 ;;
		--help|-h) usage; exit 0 ;;
		*) printf 'import-release-assets.sh: unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
	esac
done

[[ -n $release_tag && -n $output ]] || { usage >&2; exit 2; }
for tool in gh dpkg-deb python3; do
	command -v "$tool" >/dev/null 2>&1 || { echo "import-release-assets.sh: missing $tool" >&2; exit 2; }
done
mkdir -p "$output"
output=$(CDPATH='' cd -- "$output" && pwd -P)
release_json=$(mktemp "${TMPDIR:-/tmp}/vitte-release.XXXXXXXX.json")
trap 'rm -f -- "$release_json"' EXIT HUP INT TERM
gh api "repos/$release_repository/releases?per_page=100" --paginate --slurp > "$release_json"
gh release download "$release_tag" --repo "$release_repository" \
	--pattern 'vitte_*.deb' --pattern 'vitte_*.sha256' --dir "$output" --clobber

python3 - "$output" "$release_json" "$release_tag" "$release_repository" <<'PY'
import hashlib
import json
import pathlib
import re
import subprocess
import sys
import tempfile

root = pathlib.Path(sys.argv[1])
release_path = pathlib.Path(sys.argv[2])
requested_tag, repository = sys.argv[3:]
release_pages = json.loads(release_path.read_text(encoding="utf-8"))
releases = [release for page in release_pages for release in page] if release_pages and isinstance(release_pages[0], list) else release_pages
matches = [release for release in releases if release.get("tag_name") == requested_tag]
if len(matches) != 1:
    raise SystemExit("requested GitHub release was not found or is ambiguous")
release = matches[0]
if release.get("draft") or release.get("prerelease"):
    raise SystemExit("release must be the requested published, non-prerelease APT release")

assets = {item.get("name"): item for item in release.get("assets", [])}
records = {}
versions = set()
upstream_versions = set()
for architecture in ("amd64", "arm64"):
    packages = sorted(root.glob(f"vitte_*_{architecture}.deb"))
    if len(packages) != 1:
        raise SystemExit(f"release must contain exactly one vitte .deb for {architecture}")
    package = packages[0]
    version_match = re.fullmatch(rf"vitte_(.+)_{architecture}\.deb", package.name)
    if not version_match:
        raise SystemExit(f"invalid Debian package filename: {package.name}")
    filename_version = version_match.group(1)
    checksum_path = package.with_suffix(".sha256")
    if not checksum_path.is_file():
        raise SystemExit(f"release checksum is missing: {checksum_path.name}")
    checksum_lines = checksum_path.read_text(encoding="ascii").splitlines()
    if len(checksum_lines) != 1:
        raise SystemExit(f"checksum file must contain one entry: {checksum_path.name}")
    checksum_match = re.fullmatch(r"([0-9a-fA-F]{64})[ \t]+[* ]?(.+)", checksum_lines[0])
    if not checksum_match or checksum_match.group(2) != package.name:
        raise SystemExit(f"checksum file does not name {package.name}")
    expected_sha256 = checksum_match.group(1).lower()
    actual_sha256 = hashlib.sha256(package.read_bytes()).hexdigest()
    if actual_sha256 != expected_sha256:
        raise SystemExit(f"SHA-256 mismatch for {package.name}")

    asset = assets.get(package.name)
    if asset is None:
        raise SystemExit(f"GitHub release metadata is missing {package.name}")
    if assets.get(checksum_path.name) is None:
        raise SystemExit(f"GitHub release metadata is missing {checksum_path.name}")
    digest = asset.get("digest")
    if digest != f"sha256:{actual_sha256}":
        raise SystemExit(f"GitHub release SHA-256 digest mismatch for {package.name}")
    if asset.get("size") != package.stat().st_size:
        raise SystemExit(f"GitHub release size mismatch for {package.name}")

    def field(name):
        return subprocess.check_output(["dpkg-deb", "-f", str(package), name], text=True).strip()

    debian = {name: field(name) for name in ("Package", "Version", "Architecture", "Maintainer", "Description", "Depends")}
    if debian["Package"] != "vitte" or debian["Architecture"] != architecture:
        raise SystemExit(f"invalid package or architecture metadata in {package.name}")
    if debian["Version"] != filename_version:
        raise SystemExit(f"Debian Version does not match package filename: {package.name}")
    if not debian["Maintainer"] or not debian["Description"] or not debian["Depends"]:
        raise SystemExit(f"required Debian control metadata is missing from {package.name}")

    with tempfile.TemporaryDirectory(prefix="vitte-release-deb-") as temporary:
        subprocess.run(["dpkg-deb", "--extract", str(package), temporary], check=True)
        version_file = pathlib.Path(temporary) / "usr/lib/vitte/VERSION"
        if not version_file.is_file():
            raise SystemExit(f"embedded Vitte VERSION is missing from {package.name}")
        upstream_version = version_file.read_text(encoding="utf-8").strip()
    version_parts = re.fullmatch(r"([0-9]+\.[0-9]+)_([0-9]{1,2})\.([0-9]{4})(?:_([0-9]+))?", upstream_version)
    debian_parts = re.fullmatch(r"(.+)-([1-9][0-9]*)", debian["Version"])
    if not version_parts or not debian_parts:
        raise SystemExit(f"unsupported Vitte or Debian version in {package.name}")
    prefix, month, year, iteration = version_parts.groups()
    mapped_version = f"{prefix}+{year}{int(month):02d}" + (f".{iteration}" if iteration else "")
    if debian_parts.group(1) != mapped_version:
        raise SystemExit(f"Debian Version does not map to the embedded Vitte VERSION in {package.name}")

    versions.add(debian["Version"])
    upstream_versions.add(upstream_version)
    record = {
        "schemaVersion": 1,
        "upstreamVersion": upstream_version,
        "debianVersion": debian["Version"],
        "channel": "stable",
        "architecture": architecture,
        "releaseTag": requested_tag,
        "releaseRepository": repository,
        "packageSha256": actual_sha256,
        "packageSize": package.stat().st_size,
        "depends": debian["Depends"],
        "maintainer": debian["Maintainer"],
    }
    (root / f"vitte_{debian['Version']}_{architecture}.metadata.json").write_text(
        json.dumps(record, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )
    records[architecture] = {"file": package.name, "sha256": actual_sha256, "size": package.stat().st_size}
    print(f"Verified {package.name}: Package={debian['Package']} Version={debian['Version']} Architecture={architecture} SHA-256={actual_sha256}")

if len(versions) != 1 or len(upstream_versions) != 1:
    raise SystemExit("AMD64 and ARM64 package versions do not match")
manifest = {
    "schemaVersion": 1,
    "releaseRepository": repository,
    "releaseTag": requested_tag,
    "debianVersion": next(iter(versions)),
    "upstreamVersion": next(iter(upstream_versions)),
    "packages": records,
}
(root / "release-manifest.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
print(f"Validated {manifest['debianVersion']} ({manifest['upstreamVersion']}) for AMD64 and ARM64 from {repository}@{requested_tag}")
PY
