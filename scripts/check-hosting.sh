#!/usr/bin/env bash
set -Eeuo pipefail

host=${1:-apt.vitte-lang.org}
channel=${2:-stable}
mode=${3:-published}
[[ $host == apt.vitte-lang.org ]] || { echo 'check-hosting.sh: only apt.vitte-lang.org is configured' >&2; exit 2; }
case $channel in stable|testing|nightly) ;; *) echo 'check-hosting.sh: invalid suite' >&2; exit 2 ;; esac
case $mode in preflight|published) ;; *) echo 'check-hosting.sh: mode must be preflight or published' >&2; exit 2 ;; esac
command -v getent >/dev/null || { echo 'check-hosting.sh: getent is required' >&2; exit 2; }
command -v curl >/dev/null || { echo 'check-hosting.sh: curl is required' >&2; exit 2; }
addresses=$(getent ahosts "$host" | awk '{print $1}' | sort -u)
[[ -n $addresses ]] || { echo "$host has no resolvable DNS records" >&2; exit 1; }
if [[ $mode == preflight ]]; then
	curl --silent --show-error --output /dev/null --proto '=https' --tlsv1.2 --max-time 15 "https://$host/" || {
		echo "$host does not complete an HTTPS request; configure GitHub Pages and its certificate first" >&2
		exit 1
	}
	printf '%s\n' "$addresses" 'HTTPS connection established; first deployment may still return 404.'
	exit 0
fi
for path in / /dists/"$channel"/InRelease /dists/"$channel"/Release.gpg /vitte-archive-keyring.gpg; do
	status=$(curl --silent --show-error --output /dev/null --write-out '%{http_code}' --head \
		--proto '=https' --tlsv1.2 --max-time 20 "https://$host$path") || {
		echo "$host failed HTTPS retrieval for $path" >&2
		exit 1
	}
	[[ $status =~ ^2[0-9][0-9]$ ]] || { echo "$host returned HTTP $status for $path" >&2; exit 1; }
done
printf '%s\n' "$addresses" "HTTPS content available for the $channel suite and archive key."
