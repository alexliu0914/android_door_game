#!/usr/bin/env bash
# Checks that the art prototype stays out of the game's APK (P4-A6.0).
#
# Usage: tools/art/check_apk_isolation.sh <game.apk> [more game APKs ...] [--prototype <proto.apk>]
#
# A game APK must hold no file of prototypes/, tools/art or their imported copies. With
# --prototype the same pattern must match in the prototype's APK, which proves the pattern can
# see such files at all.
set -euo pipefail

PATTERN='prototypes/|infantry_|contact_shadow|art_preview|art_r3|r3_face|tools/art|capture_cli|perf_cli'
games=()
prototype=""
while (($#)); do
	if [[ "$1" == "--prototype" ]]; then
		prototype="$2"
		shift 2
	else
		games+=("$1")
		shift
	fi
done
if ((${#games[@]} == 0)); then
	echo "usage: tools/art/check_apk_isolation.sh <game.apk> [...] [--prototype <proto.apk>]" >&2
	exit 2
fi

status=0
for apk in "${games[@]}"; do
	found="$(unzip -Z1 "$apk" | grep -E "$PATTERN" || true)"
	if [[ -n "$found" ]]; then
		echo "error: $apk contains prototype files:" >&2
		echo "$found" | head -20 >&2
		status=1
	else
		echo "ok: $(basename "$apk") holds no prototype file ($(unzip -Z1 "$apk" | wc -l) entries)"
	fi
done
if [[ -n "$prototype" ]]; then
	count="$(unzip -Z1 "$prototype" | grep -cE "$PATTERN" || true)"
	if ((count == 0)); then
		echo "error: the pattern finds nothing in $prototype, so the check proves nothing" >&2
		status=1
	else
		echo "ok: $(basename "$prototype") holds $count prototype files, as it should"
	fi
fi
exit $status
