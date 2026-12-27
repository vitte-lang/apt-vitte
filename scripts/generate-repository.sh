#!/usr/bin/env bash
set -Eeuo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
channel=
artifacts=
repository=$repo_root/repository
repository_url=${VITTE_APT_REPOSITORY_URL:-https://vitte-lang.github.io/apt-vitte}

usage() {
	cat <<'EOF'
Usage: generate-repository.sh --channel stable|testing|nightly
                               --artifacts DIR [--repository DIR]

Requires VITTE_APT_GPG_PRIVATE_KEY_FILE, VITTE_APT_GPG_PASSPHRASE, and
the 40-hex primary fingerprint in config/archive-key-fingerprint.txt.
VITTE_APT_REPOSITORY_URL selects the supported public hosting URL.
Builds and signs a reprepro repository, then verifies it with gpgv and APT.
EOF
}
while (($#)); do
	case $1 in
		--channel) (($# >= 2)) || { usage >&2; exit 2; }; channel=$2; shift 2 ;;
		--artifacts) (($# >= 2)) || { usage >&2; exit 2; }; artifacts=$2; shift 2 ;;
		--repository) (($# >= 2)) || { usage >&2; exit 2; }; repository=$2; shift 2 ;;
		--help|-h) usage; exit 0 ;;
		*) printf 'generate-repository.sh: unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
	esac
done

case $channel in stable|testing|nightly) ;; *) echo 'generate-repository.sh: select stable, testing, or nightly' >&2; exit 2 ;; esac
[[ -d $artifacts ]] || { echo 'generate-repository.sh: artifacts directory is missing' >&2; exit 2; }
case ${VITTE_APT_CUSTOM_DOMAIN:-}:$repository_url in
	:https://vitte-lang.github.io/apt-vitte|apt.vitte-lang.org:https://apt.vitte-lang.org) ;;
	*) echo 'generate-repository.sh: custom domain and repository URL do not match a supported hosting mode' >&2; exit 2 ;;
esac
[[ -s ${VITTE_APT_GPG_PRIVATE_KEY_FILE:-} ]] || { echo 'generate-repository.sh: signing key file is missing' >&2; exit 2; }
[[ ${VITTE_APT_GPG_PASSPHRASE+x} ]] || { echo 'generate-repository.sh: signing passphrase secret is missing' >&2; exit 2; }
if ! command -v gpg >/dev/null || ! command -v gpgv >/dev/null || ! command -v reprepro >/dev/null; then
	echo 'generate-repository.sh: install gnupg and reprepro' >&2
	exit 2
fi

fingerprint=$(awk 'NF && $1 !~ /^#/ {print toupper($1); exit}' "$repo_root/config/archive-key-fingerprint.txt")
[[ $fingerprint =~ ^[A-F0-9]{40,64}$ ]] || { echo 'generate-repository.sh: production fingerprint is not configured' >&2; exit 2; }

shopt -s nullglob
debs=("$artifacts"/vitte_*_amd64.deb "$artifacts"/vitte_*_arm64.deb)
sources=("$artifacts"/vitte_*.dsc)
old_keyrings=("$artifacts"/vitte-archive-keyring_*_all.deb)
(( ${#debs[@]} >= 2 )) || { echo 'generate-repository.sh: both architectures are required' >&2; exit 2; }
for arch in amd64 arm64; do
	found=0
	for deb in "${debs[@]}"; do [[ $(dpkg-deb -f "$deb" Architecture) == "$arch" ]] && found=1; done
	((found)) || { echo "generate-repository.sh: missing $arch package" >&2; exit 2; }
done
python3 - "$artifacts" <<'PY'
import glob, json, pathlib, sys
root = pathlib.Path(sys.argv[1])
by_arch = {}
for arch in ("amd64", "arm64"):
    records = {}
    for path in glob.glob(str(root / f"vitte_*_{arch}.metadata.json")):
        value = json.loads(pathlib.Path(path).read_text(encoding="utf-8"))
        version = value.get("debianVersion")
        if value.get("architecture") != arch or not isinstance(version, str):
            raise SystemExit(f"invalid build metadata: {path}")
        if version in records:
            raise SystemExit(f"duplicate build metadata for {arch}/{version}")
        records[version] = value
    by_arch[arch] = records
packages = {}
for arch in ("amd64", "arm64"):
    versions = set()
    for package in root.glob(f"vitte_*_{arch}.deb"):
        import subprocess
        version = subprocess.check_output(["dpkg-deb", "-f", str(package), "Version"], text=True).strip()
        architecture = subprocess.check_output(["dpkg-deb", "-f", str(package), "Architecture"], text=True).strip()
        name = subprocess.check_output(["dpkg-deb", "-f", str(package), "Package"], text=True).strip()
        if name != "vitte" or architecture != arch:
            raise SystemExit(f"invalid Debian package metadata: {package}")
        if package.name != f"vitte_{version}_{arch}.deb":
            raise SystemExit(f"package filename does not match Debian metadata: {package.name}")
        if version not in by_arch[arch]:
            raise SystemExit(f"matching AMD64/ARM64 build metadata is missing for {package.name}")
        versions.add(version)
    packages[arch] = versions
if packages["amd64"] != packages["arm64"]:
    raise SystemExit("AMD64 and ARM64 package versions do not match")
for version in packages["amd64"]:
    left, right = by_arch["amd64"][version], by_arch["arm64"][version]
    for field in ("upstreamVersion", "channel", "sourceCommit", "sourceRepository", "qbeVersion", "releaseTag", "releaseRepository"):
        if left.get(field) is not None and right.get(field) is not None and left[field] != right[field]:
            raise SystemExit(f"AMD64 and ARM64 metadata disagree for {version}: {field}")
    for arch in ("amd64", "arm64"):
        package = root / f"vitte_{version}_{arch}.deb"
        if not package.is_file():
            raise SystemExit(f"build metadata has no matching package: {package.name}")
PY

gpg_home=$(mktemp -d "${TMPDIR:-/tmp}/vitte-apt-gnupg.XXXXXXXX")
chmod 0700 "$gpg_home"
trap 'rm -rf -- "$gpg_home"' EXIT HUP INT TERM
passphrase_file=$gpg_home/passphrase
printf '%s' "$VITTE_APT_GPG_PASSPHRASE" > "$passphrase_file"
chmod 0600 "$passphrase_file"
gpg --homedir "$gpg_home" --batch --pinentry-mode loopback --passphrase-file "$passphrase_file" --import "$VITTE_APT_GPG_PRIVATE_KEY_FILE" >/dev/null 2>&1
actual_fingerprint=$(gpg --homedir "$gpg_home" --batch --with-colons --fingerprint --list-keys "$fingerprint" | awk -F: '$1 == "fpr" { print toupper($10); exit }')
[[ $actual_fingerprint == "$fingerprint" ]] || { echo 'generate-repository.sh: signing key does not match the pinned fingerprint' >&2; exit 1; }

mkdir -p "$repository/conf"
cp "$repo_root/packaging/reprepro/distributions" "$repository/conf/distributions"

export GNUPGHOME=$gpg_home
for package in "${debs[@]}"; do reprepro --basedir "$repository" includedeb "$channel" "$package"; done
for source in "${sources[@]}"; do reprepro --basedir "$repository" includedsc "$channel" "$source"; done
for package in "${old_keyrings[@]}"; do reprepro --basedir "$repository" includedeb "$channel" "$package"; done

gpg --homedir "$gpg_home" --batch --export "$fingerprint" > "$repository/vitte-archive-keyring.gpg"
[[ -s $repository/vitte-archive-keyring.gpg ]] || { echo 'generate-repository.sh: public key export failed' >&2; exit 1; }
scripts_keyring=$repo_root/scripts/build-keyring-deb.sh
metadata=$(python3 - "$artifacts" <<'PY'
import glob, json, pathlib, sys
files = sorted(glob.glob(str(pathlib.Path(sys.argv[1]) / "vitte_*_amd64.metadata.json")))
if not files:
    raise SystemExit("missing amd64 build metadata")
print(json.load(open(files[-1]))["upstreamVersion"])
PY
)
VITTE_APT_KEYRING_REVISION=${VITTE_APT_KEYRING_REVISION:-1} "$scripts_keyring" \
	--public-key "$repository/vitte-archive-keyring.gpg" --fingerprint "$fingerprint" \
	--upstream-version "$metadata" --repository-url "$repository_url" --output "$gpg_home/bootstrap"
mkdir -p "$repository/pool/main/v/vitte-archive-keyring"
keyring_deb=$(find "$gpg_home/bootstrap" -maxdepth 1 -name 'vitte-archive-keyring_*_all.deb' -type f | sort | tail -n 1)
[[ -s $keyring_deb ]] || { echo 'generate-repository.sh: keyring .deb was not produced' >&2; exit 1; }
reprepro --basedir "$repository" includedeb "$channel" "$keyring_deb"
cp "$keyring_deb" "$repository/"
cp "${keyring_deb%.deb}.sha256" "$repository/"
printf '%s\n' "$fingerprint" > "$repository/KEY_FINGERPRINT.txt"
if [[ ${VITTE_APT_CUSTOM_DOMAIN:-} == apt.vitte-lang.org ]]; then
	printf '%s\n' 'apt.vitte-lang.org' > "$repository/CNAME"
fi
reprepro --basedir "$repository" export "$channel"
release_dir=$repository/dists/$channel
[[ -s $release_dir/Release ]] || { echo "generate-repository.sh: reprepro did not write the $channel Release file" >&2; exit 1; }
gpg --homedir "$gpg_home" --batch --pinentry-mode loopback --passphrase-file "$passphrase_file" \
	--local-user "$fingerprint" --digest-algo SHA256 --clearsign --output "$release_dir/InRelease" "$release_dir/Release"
gpg --homedir "$gpg_home" --batch --pinentry-mode loopback --passphrase-file "$passphrase_file" \
	--local-user "$fingerprint" --digest-algo SHA256 --detach-sign --output "$release_dir/Release.gpg" "$release_dir/Release"
"$repo_root/scripts/verify-repository.sh" --channel "$channel" --repository "$repository" --fingerprint "$fingerprint"
printf 'Signed and verified %s repository metadata in %s\n' "$channel" "$repository"
