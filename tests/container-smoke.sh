#!/usr/bin/env bash
set -Eeuo pipefail

script_dir=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
repo=${1:?usage: container-smoke.sh REPOSITORY CHANNEL UPSTREAM_VERSION SOURCE_TREE}
channel=${2:?usage: container-smoke.sh REPOSITORY CHANNEL UPSTREAM_VERSION}
upstream_version=${3:?usage: container-smoke.sh REPOSITORY CHANNEL UPSTREAM_VERSION}
source_tree=${4:?usage: container-smoke.sh REPOSITORY CHANNEL UPSTREAM_VERSION SOURCE_TREE}
[[ -s $repo/vitte-archive-keyring.gpg && -s $repo/dists/$channel/InRelease ]] || { echo 'signed test repository is incomplete' >&2; exit 1; }
[[ -s $source_tree/VERSION && $(cat "$source_tree/VERSION") == "$upstream_version" ]] || { echo 'selected Vitte source tree version does not match the test package' >&2; exit 1; }
[[ -s $script_dir/fixtures/snake-smoke.vit ]] || { echo 'Snake smoke fixture is missing' >&2; exit 1; }
[[ $(id -u) -eq 0 ]] || { echo 'container-smoke.sh must run as root in a disposable container' >&2; exit 2; }

apt-get update
install -d -m 0755 /usr/share/keyrings
install -m 0644 "$repo/vitte-archive-keyring.gpg" /usr/share/keyrings/vitte-archive-keyring.gpg
cat > /etc/apt/sources.list.d/vitte-test.sources <<EOF
Types: deb
URIs: file:$repo
Suites: $channel
Components: main
Architectures: amd64 arm64
Signed-By: /usr/share/keyrings/vitte-archive-keyring.gpg
EOF
apt-get update
apt-cache show vitte >/dev/null
apt-cache policy vitte
apt-cache search --names-only '^vitte$' | awk '$1 == "vitte" { found = 1 } END { exit !found }'
apt show vitte >/dev/null
apt-get install -y --no-install-recommends vitte

version_output=$(vitte --version 2>&1)
printf '%s\n' "$version_output"
grep -F "$upstream_version" <<<"$version_output" >/dev/null || { echo 'vitte reports a different upstream version' >&2; exit 1; }
[[ $(cat /usr/lib/vitte/VERSION) == "$upstream_version" ]] || { echo 'package-manager VERSION file does not match the Vitte compiler' >&2; exit 1; }
vittec -v
doctor_report=$(mktemp)
if vitte doctor --format=json > "$doctor_report"; then
	doctor_status=0
else
	doctor_status=$?
fi
python3 - "$doctor_report" "$doctor_status" <<'PY'
import json, sys

with open(sys.argv[1], encoding="utf-8") as stream:
    report = json.load(stream)
status = int(sys.argv[2])
checks = {item["name"]: item["status"] for item in report.get("checks", [])}
if checks.get("Vitte packages") != "FAIL":
    raise SystemExit("fresh minimal install must report separately distributed Vitte packages as absent")
failures = [name for name, result in checks.items() if result == "FAIL" and name != "Vitte packages"]
if failures or checks.get("native compile and run") != "PASS":
    raise SystemExit(f"vitte doctor required checks failed: {failures or 'native compile and run'}")
if status != 1:
    raise SystemExit(f"expected current doctor package-absence exit status 1, got {status}")
print("vitte doctor: compiler, backend, C compiler, runtime and compile smoke passed; optional packages are absent as expected")
PY
installed_arch=$(dpkg-query -W -f='${Architecture}' vitte)
[[ $installed_arch == "$(dpkg --print-architecture)" ]] || { echo "installed package architecture mismatch: $installed_arch" >&2; exit 1; }

work=$(mktemp -d "${TMPDIR:-/tmp}/vitte-apt-smoke.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT HUP INT TERM
cat > "$work/main.vit" <<'VITTE'
proc main()
    const answer: i32 = 42
VITTE
(cd "$work" && vitte run main.vit)

mkdir "$work/project-root"
cd "$work/project-root"
vitte new registry-smoke
cd registry-smoke
for package in core math io; do
	printf 'Installing official registry package %s\n' "$package"
	vitte install "$package"
done
vitte list
vitte update
cat > core-smoke.vit <<'VITTE'
#import <core/assert>
#import <core/array>
proc main()
    mut values: i32[4] = [4, 1, 3, 2]
    core_assert(core_array_sum_i32(values, 4) == 10)
VITTE
cat > math-smoke.vit <<'VITTE'
#import <core/assert>
#import <math/absolute>
proc main()
    core_assert(math_abs_i32(-42) == 42)
VITTE
cat > io-smoke.vit <<'VITTE'
#import <core/assert>
#import <io/buffer>
proc main()
    mut bytes: u32[4] = [0, 0, 0, 0]
    mut length: i32 = 0
    const status: i32 = buffer_append_byte(&mut bytes[0], 4, &mut length, 65)
    core_assert(status == BUFFER_OK and length == 1 and bytes[0] == 65)
VITTE
vitte run core-smoke.vit
vitte run math-smoke.vit
vitte run io-smoke.vit
cp "$script_dir/fixtures/snake-smoke.vit" snake-smoke.vit
vitte build snake-smoke.vit
vitte uninstall io
vitte uninstall math
vitte uninstall core
vitte list
vitte install core
test -d .vitte/packages/core

apt-get install -y --reinstall vitte
apt-get install -y --only-upgrade vitte
apt-get remove -y vitte
test -d .vitte/packages/core
apt-get purge -y vitte
test -f vitte.toml
test -d .vitte/packages/core
hash -r
if command -v vitte >/dev/null 2>&1; then
	echo 'vitte remained on PATH after purge' >&2
	exit 1
fi
# shellcheck disable=SC1091
printf 'APT install, smoke compile, Core/Math/IO/Snake build, registry lifecycle, reinstall/upgrade, remove and purge passed on %s/%s\n' "$(. /etc/os-release && printf '%s' "$ID${VERSION_ID:+-$VERSION_ID}")" "$(dpkg --print-architecture)"
