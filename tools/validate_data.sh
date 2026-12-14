#!/usr/bin/env bash
# Validates data/*.json headlessly with the same code the game uses at startup (DataRegistry):
# schema in data/schema/, unique ids, cross-file references and cross-field rules.
#
# Usage: tools/validate_data.sh [res://path/to/data_dir]   (default res://data)
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
require_godot
ensure_imported

args=()
[[ -n "${1:-}" ]] && args=(-- "--data-dir=$1")
"$GODOT_BIN" --headless --path "$REPO_ROOT" --script res://src/data/validate_data_cli.gd "${args[@]}"
