#!/usr/bin/env bash
set -Eeuo pipefail

owner_repo=${VITTE_APT_REPOSITORY:-vitte-lang/apt-vitte}
output=${1:?usage: restore-release-assets.sh OUTPUT_DIRECTORY}
command -v gh >/dev/null 2>&1 || { echo 'restore-release-assets.sh: GitHub CLI is required' >&2; exit 2; }
mkdir -p "$output/stable" "$output/testing" "$output/nightly"
mapfile -t releases < <(gh release list --repo "$owner_repo" --limit 1000 --json tagName --jq '.[].tagName')
for tag in "${releases[@]}"; do
	case $tag in
		apt-stable-*) channel=stable ;;
		apt-testing-*) channel=testing ;;
		apt-nightly-*) channel=nightly ;;
		*) continue ;;
	esac
	gh release download "$tag" --repo "$owner_repo" --dir "$output/$channel/$tag" --clobber
done

for channel in stable testing nightly; do
	shopt -s nullglob
	for metadata in "$output/$channel"/*/apt-release-metadata.json; do
		python3 - "$metadata" "$channel" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as stream:
    value = json.load(stream)
if value.get("channel") != sys.argv[2]:
    raise SystemExit("release asset channel does not match release tag")
PY
	done
	combined=$output/$channel/combined
	mkdir -p "$combined"
	for release_dir in "$output/$channel"/*/; do
		[[ -d $release_dir && $release_dir != "$combined/" ]] || continue
		for file in "$release_dir"/vitte_* "$release_dir"/vitte-archive-keyring_*_all.deb "$release_dir"/vitte-archive-keyring_*_all.sha256; do
			[[ -f $file ]] || continue
			cp -n "$file" "$combined/" 2>/dev/null || true
		done
	done
done
printf 'Restored prior APT package assets by channel under %s\n' "$output"
