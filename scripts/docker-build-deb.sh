#!/usr/bin/env bash
set -Eeuo pipefail

repo_root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
source_repo=$(CDPATH='' cd -- "$repo_root/../vitte" && pwd -P)
source_ref=
output_dir=$repo_root/artifacts
architecture=
channel=testing
allow_emulation=0

usage() {
	cat <<'EOF'
Usage: docker-build-deb.sh --source-ref REF [--source-repo DIR]
                           [--arch amd64|arm64] [--output DIR]
                           [--channel stable|testing|nightly]
                           [--allow-emulation]

Build a Debian source and binary package in a clean Ubuntu 22.04 Docker image.
By default, the requested architecture must match the Docker daemon host.
Emulated builds are explicitly marked and are not release validation.
EOF
}

while (($#)); do
	case $1 in
		--source-ref) (($# >= 2)) || { usage >&2; exit 2; }; source_ref=$2; shift 2 ;;
		--source-repo) (($# >= 2)) || { usage >&2; exit 2; }; source_repo=$2; shift 2 ;;
		--arch) (($# >= 2)) || { usage >&2; exit 2; }; architecture=$2; shift 2 ;;
		--channel) (($# >= 2)) || { usage >&2; exit 2; }; channel=$2; shift 2 ;;
		--output) (($# >= 2)) || { usage >&2; exit 2; }; output_dir=$2; shift 2 ;;
		--allow-emulation) allow_emulation=1; shift ;;
		--help|-h) usage; exit 0 ;;
		*) printf 'docker-build-deb.sh: unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
	esac
done

[[ -n $source_ref ]] || { echo 'docker-build-deb.sh: --source-ref is required' >&2; exit 2; }
[[ -d $source_repo/.git || -f $source_repo/.git ]] || { echo "docker-build-deb.sh: source repository has no Git metadata: $source_repo" >&2; exit 2; }
command -v docker >/dev/null 2>&1 || { echo 'docker-build-deb.sh: Docker is required' >&2; exit 2; }
docker info >/dev/null 2>&1 || { echo 'docker-build-deb.sh: Docker daemon is unavailable' >&2; exit 2; }

daemon_arch=$(docker info --format '{{.Architecture}}')
case $daemon_arch in amd64|x86_64) daemon_deb_arch=amd64 ;; arm64|aarch64) daemon_deb_arch=arm64 ;; *) echo "docker-build-deb.sh: unsupported Docker host architecture: $daemon_arch" >&2; exit 2 ;; esac
if [[ -z $architecture ]]; then architecture=$daemon_deb_arch; fi
case $architecture in amd64) docker_platform=linux/amd64 ;; arm64) docker_platform=linux/arm64 ;; *) echo "docker-build-deb.sh: unsupported architecture: $architecture" >&2; exit 2 ;; esac
if [[ $architecture != "$daemon_deb_arch" && $allow_emulation != 1 ]]; then
	echo "docker-build-deb.sh: Docker host is $daemon_deb_arch; use --allow-emulation for a non-release $architecture smoke build" >&2
	exit 2
fi

mkdir -p "$output_dir"
source_repo=$(CDPATH='' cd -- "$source_repo" && pwd -P)
output_dir=$(CDPATH='' cd -- "$output_dir" && pwd -P)
image_tag="vitte-apt-builder:ubuntu-22.04-${architecture}"
docker pull --platform "$docker_platform" ubuntu:22.04
docker build -f "$repo_root/packaging/docker/Dockerfile" -t "$image_tag" "$repo_root"

container_id=$(docker create --platform "$docker_platform" --workdir /work "$image_tag" sleep infinity)
cleanup() {
	docker rm -f "$container_id" >/dev/null 2>&1 || true
}
trap cleanup EXIT HUP INT TERM
docker start "$container_id" >/dev/null
docker exec "$container_id" mkdir -p /source/apt-vitte /source/vitte /output
docker cp "$repo_root/." "$container_id:/source/apt-vitte/"
docker cp "$source_repo/.git" "$container_id:/source/vitte/"
docker exec "$container_id" git config --global --add safe.directory /source/vitte
docker exec \
	-e VITTE_APT_CHANNEL="$channel" \
	-e VITTE_SOURCE_REPO=/source/vitte \
	-e VITTE_DEB_OUTPUT=/output \
	-e VITTE_DOCKER_HOST_ARCH="$daemon_deb_arch" \
	-e VITTE_ALLOW_EMULATION="$allow_emulation" \
	"$container_id" \
	/source/apt-vitte/scripts/build-deb.sh \
	--source-ref "$source_ref" --source-repo /source/vitte --channel "$channel" --output /output
docker cp "$container_id:/output/." "$output_dir/"
