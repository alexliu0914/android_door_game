#!/usr/bin/env bash
# project.godot's config/version is the only version source. The Android versionCode in
# export_presets.cfg cannot be computed by Godot at export time, so it must be kept in step.
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"

version="$(project_version)"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
	echo "check_version: config/version '$version' is not MAJOR.MINOR.PATCH" >&2
	exit 1
fi
expected="$(expected_version_code)"
presets=0
while IFS= read -r actual; do
	presets=$((presets + 1))
	if [[ "$actual" != "$expected" ]]; then
		echo "check_version: export_presets.cfg preset $presets has version/code=$actual;" \
			"config/version $version needs version/code=$expected" >&2
		exit 1
	fi
done < <(preset_version_codes)
if ((presets == 0)); then
	echo "check_version: no version/code in export_presets.cfg" >&2
	exit 1
fi
echo "check_version: ok (v$version, versionCode $expected in $presets export preset(s))"
