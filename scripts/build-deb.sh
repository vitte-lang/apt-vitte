#!/usr/bin/env bash
set -Eeuo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
source_repo=${VITTE_SOURCE_REPO:-$(CDPATH='' cd -- "$repo_root/../vitte" && pwd -P)}
source_ref=${VITTE_SOURCE_REF:-}
output_dir=${VITTE_DEB_OUTPUT:-$repo_root/artifacts}
channel=${VITTE_APT_CHANNEL:-testing}

usage() {
	cat <<'EOF'
Usage: build-deb.sh --source-ref REF [--source-repo DIR] [--channel SUITE] [--output DIR]

Builds Vitte Debian source and binary packages from an immutable upstream
commit in an Ubuntu 22.04 Linux container. The selected source must contain
VERSION, Makefile, the compiler, CLI, runtime, and license files.
EOF
}

while (($#)); do
	case $1 in
		--source-ref) (($# >= 2)) || { usage >&2; exit 2; }; source_ref=$2; shift 2 ;;
		--source-repo) (($# >= 2)) || { usage >&2; exit 2; }; source_repo=$2; shift 2 ;;
		--channel) (($# >= 2)) || { usage >&2; exit 2; }; channel=$2; shift 2 ;;
		--output) (($# >= 2)) || { usage >&2; exit 2; }; output_dir=$2; shift 2 ;;
		--help|-h) usage; exit 0 ;;
		*) printf 'build-deb.sh: unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
	esac
done

[[ -n $source_ref ]] || { echo 'build-deb.sh: --source-ref is required' >&2; exit 2; }
case $channel in stable|testing|nightly) ;; *) echo 'build-deb.sh: channel must be stable, testing, or nightly' >&2; exit 2 ;; esac
[[ -d $source_repo/.git || -f $source_repo/.git ]] || { echo "build-deb.sh: source repository has no Git metadata: $source_repo" >&2; exit 2; }
[[ $(uname -s) == Linux ]] || { echo 'build-deb.sh: build inside the provided Linux Docker image' >&2; exit 2; }
for tool in git tar curl sha256sum dpkg-buildpackage dpkg-deb dpkg-architecture dpkg-shlibdeps lintian python3 make; do
	command -v "$tool" >/dev/null 2>&1 || { echo "build-deb.sh: missing build tool: $tool" >&2; exit 2; }
done

case $source_ref in
	''|/*|..|../*|*/..|*/../*|*[!A-Za-z0-9._/-]*) echo 'build-deb.sh: source ref contains unsupported path syntax' >&2; exit 2 ;;
esac
source_commit=$(git -C "$source_repo" rev-parse --verify "${source_ref}^{commit}")
[[ $source_commit =~ ^[0-9a-f]{40,64}$ ]] || { echo 'build-deb.sh: could not resolve an immutable source commit' >&2; exit 2; }
debian_arch=$(dpkg-architecture -qDEB_HOST_ARCH)
case $debian_arch in amd64|arm64) ;; *) echo "build-deb.sh: unsupported Debian architecture: $debian_arch" >&2; exit 2 ;; esac
host_arch=$(uname -m)
case $debian_arch:$host_arch in amd64:x86_64|arm64:aarch64|arm64:arm64) ;; *)
	echo "build-deb.sh: refusing non-native build: Debian architecture $debian_arch on host $host_arch" >&2
	exit 2
	;;
esac
native_build=true
if [[ -n ${VITTE_DOCKER_HOST_ARCH:-} ]]; then
	docker_host_arch=$VITTE_DOCKER_HOST_ARCH
	case $docker_host_arch in x86_64) docker_host_arch=amd64 ;; aarch64) docker_host_arch=arm64 ;; esac
	if [[ $docker_host_arch != "$debian_arch" ]]; then
		[[ ${VITTE_ALLOW_EMULATION:-0} == 1 ]] || { echo "build-deb.sh: refusing emulated Docker build for $debian_arch" >&2; exit 2; }
		native_build=false
	fi
fi

source_version=$(git -C "$source_repo" show "$source_commit:VERSION" | tr -d '\r\n')
python3 - "$source_version" <<'PY'
import re, sys
version = sys.argv[1]
if not re.fullmatch(r"[0-9]+\.[0-9]+_(?:0?[1-9]|1[0-2])\.[0-9]{4}(?:_[0-9]+)?", version):
    raise SystemExit(f"unsupported Vitte calendar version: {version!r}")
PY

debian_version=$(python3 - "$source_version" <<'PY'
import re, sys
match = re.fullmatch(r"([0-9]+\.[0-9]+)_([0-9]{1,2})\.([0-9]{4})(?:_([0-9]+))?", sys.argv[1])
if not match:
    raise SystemExit("invalid Vitte version")
prefix, month, year, iteration = match.groups()
month = f"{int(month):02d}"
print(f"{prefix}+{year}{month}" + (f".{iteration}" if iteration else "") + "-1")
PY
)
if [[ $channel == nightly ]]; then
	commit_epoch=$(git -C "$source_repo" show -s --format=%ct "$source_commit")
	commit_time=$(date -u -d "@$commit_epoch" +%Y%m%d%H%M%S)
	short_commit=${source_commit:0:12}
	debian_version=${debian_version%-1}+git${commit_time}.${short_commit}-1
fi

mkdir -p "$output_dir"
output_dir=$(CDPATH='' cd -- "$output_dir" && pwd -P)
build_root=$(mktemp -d "${TMPDIR:-/tmp}/vitte-deb-build.XXXXXXXX")
trap 'rm -rf -- "$build_root"' EXIT HUP INT TERM
source_tree=$build_root/vitte-source
mkdir -p "$source_tree"

git -C "$source_repo" archive --format=tar "$source_commit" | tar -xf - -C "$source_tree"
find "$source_tree" -type f \( -name '*.o' -o -name '*.pyc' \) -delete
rm -rf "$source_tree/.bin" "$source_tree/.cache"
find "$source_tree" -type d -name __pycache__ -prune -exec rm -rf {} +
cp -a "$repo_root/packaging/debian" "$source_tree/debian"

qbe_url=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["url"])' "$repo_root/config/qbe.json")
qbe_sha=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["sha256"])' "$repo_root/config/qbe.json")
qbe_version=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$repo_root/config/qbe.json")
[[ $qbe_sha =~ ^[a-f0-9]{64}$ && $qbe_version == 1.3 && $qbe_url == https://* ]] || { echo 'build-deb.sh: invalid pinned QBE metadata' >&2; exit 1; }
curl --fail --location --retry 4 --retry-delay 2 "$qbe_url" -o "$build_root/qbe.tar.xz"
printf '%s  %s\n' "$qbe_sha" "$build_root/qbe.tar.xz" | sha256sum --check --status || { echo 'build-deb.sh: QBE archive SHA-256 mismatch' >&2; exit 1; }
mkdir -p "$source_tree/vendor/qbe"
tar -xJf "$build_root/qbe.tar.xz" --strip-components=1 -C "$source_tree/vendor/qbe"
[[ -s $source_tree/vendor/qbe/LICENSE && -s $source_tree/vendor/qbe/Makefile ]] || { echo 'build-deb.sh: pinned QBE source archive has an unexpected layout' >&2; exit 1; }

commit_date=$(git -C "$source_repo" show -s --format=%cD "$source_commit")
printf '%s\n' \
	"vitte (${debian_version}) unstable; urgency=medium" \
	'' \
	"  * Build the compiler and runtime from upstream Vitte ${source_version}." \
	"  * Include the SHA-256-pinned QBE ${qbe_version} backend in a private path." \
	'' \
	" -- Vitte Language Packaging <vitte-lang@users.noreply.github.com>  ${commit_date}" \
	> "$source_tree/debian/changelog"

upstream_debian_version=${debian_version%%-*}
source_epoch=$(git -C "$source_repo" show -s --format=%ct "$source_commit")
(cd "$source_tree" && tar --sort=name --mtime="@$source_epoch" --owner=0 --group=0 --numeric-owner \
	--exclude=./debian --transform="s,^\./,vitte-${upstream_debian_version}/," \
	-cJf "$build_root/vitte_${upstream_debian_version}.orig.tar.xz" .)

(cd "$source_tree" && dpkg-buildpackage -S -sa -us -uc)
(cd "$source_tree" && dpkg-buildpackage -b -us -uc)

package_file=$build_root/vitte_${debian_version}_${debian_arch}.deb
[[ -s $package_file ]] || { echo "build-deb.sh: expected binary package missing: $package_file" >&2; exit 1; }
package_arch=$(dpkg-deb -f "$package_file" Architecture)
package_version=$(dpkg-deb -f "$package_file" Version)
package_dependencies=$(dpkg-deb -f "$package_file" Depends)
[[ $package_arch == "$debian_arch" && $package_version == "$debian_version" ]] || { echo 'build-deb.sh: generated package metadata does not match the build' >&2; exit 1; }
[[ -s $source_tree/.cache/test-reports/report.json && -s $source_tree/.cache/test-reports/report.txt ]] || {
	echo 'build-deb.sh: compiler test reports are missing' >&2
	exit 1
}

dpkg-deb --contents "$package_file" > "$build_root/package-contents.txt"
blocked_payload=$(python3 - "$build_root/package-contents.txt" <<'PY'
import re, sys
contents = open(sys.argv[1], encoding="utf-8").read().lower()
blocked = re.compile(r"/(?:package/(?:core|io|math|json)(?:/|$)|shoebill|vfd-editor|vittesh|vittelangvscode|editors?/)")
print("yes" if blocked.search(contents) else "no")
PY
)
if [[ $blocked_payload == yes ]]; then
	echo 'build-deb.sh: optional library or editor payload was found in the binary package' >&2
	cat "$build_root/package-contents.txt" >&2
	exit 1
fi
if grep -F '/usr/local/' "$build_root/package-contents.txt" >/dev/null; then
	echo 'build-deb.sh: package contains files under /usr/local, which could conflict with manual installs' >&2
	exit 1
fi
for required_path in \
	'./usr/bin/vitte' \
	'./usr/bin/vitte-driver' \
	'./usr/bin/vittec' \
	'./usr/lib/vitte/cli/vitte_cli.py' \
	'./usr/lib/vitte/cli/vitte_packages.py' \
	'./usr/lib/vitte/cli/package-keys/' \
	'./usr/lib/vitte/libexec/qbe' \
	'./usr/lib/vitte/VERSION' \
	'./usr/lib/vitte/vitte.c' \
	'./usr/lib/vitte/vitte_io.c' \
	'./usr/lib/vitte/vitte.h' \
	'./usr/share/man/man1/vitte.1' \
	'./usr/share/man/man1/vittec.1'; do
	grep -F "$required_path" "$build_root/package-contents.txt" >/dev/null || {
		echo "build-deb.sh: required package payload is missing: $required_path" >&2
		cat "$build_root/package-contents.txt" >&2
		exit 1
	}
done

shopt -s nullglob
debian_artifacts=("$build_root"/vitte_*.dsc "$build_root"/vitte_*.tar.xz "$build_root"/vitte_*.changes "$build_root"/vitte_*.buildinfo)
((${#debian_artifacts[@]} > 0)) || { echo 'build-deb.sh: dpkg-buildpackage did not produce source metadata' >&2; exit 1; }
source_descriptors=("$build_root"/vitte_*.dsc)
((${#source_descriptors[@]} == 1)) || { echo 'build-deb.sh: expected exactly one Debian source descriptor' >&2; exit 1; }
lintian --profile debian --fail-on error "$package_file" "${source_descriptors[@]}"
cp "$package_file" "$output_dir/"
cp "${debian_artifacts[@]}" "$output_dir/"
cp "$build_root/package-contents.txt" "$output_dir/vitte_${debian_version}_${debian_arch}.contents.txt"
cat > "$output_dir/vitte_${debian_version}_${debian_arch}.metadata.json" <<EOF
{
  "schemaVersion": 1,
  "upstreamVersion": "$source_version",
  "debianVersion": "$debian_version",
  "channel": "$channel",
  "architecture": "$debian_arch",
  "sourceCommit": "$source_commit",
  "sourceRepository": "https://github.com/vitte-lang/vitte",
  "qbeVersion": "$qbe_version",
  "depends": "$package_dependencies",
  "buildContainer": "ubuntu:22.04",
  "glibcBaseline": "Ubuntu 22.04 build; exact binary dependencies are generated by dpkg-shlibdeps",
  "nativeArchitectureBuild": $native_build
}
EOF
test_report_dir=$output_dir/vitte_${debian_version}_${debian_arch}.test-reports
rm -rf -- "$test_report_dir"
cp -a "$source_tree/.cache/test-reports" "$test_report_dir"
(cd "$output_dir" && sha256sum "vitte_${debian_version}_${debian_arch}.deb" > "vitte_${debian_version}_${debian_arch}.sha256")
printf 'Built %s for %s from %s\n' "$debian_version" "$debian_arch" "$source_commit"
