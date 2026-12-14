#!/usr/bin/env bash
# Validates data/*.json headlessly with the same code the game uses (src/data/).
set -euo pipefail
source "$(dirname "$0")/lib/common.sh"
require_godot
ensure_imported

"$GODOT_BIN" --headless --path "$REPO_ROOT" --script res://src/data/validate_data_cli.gd
