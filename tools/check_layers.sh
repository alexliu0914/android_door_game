#!/usr/bin/env bash
# Enforces the layer rules of docs/ARCHITECTURE.md section 2 by scanning src/**/*.gd.
#
# Usage: tools/check_layers.sh [project_root]
# Prints one line per violation as "<path>:<line>: [<rule>] <message>" and exits 1 if any.
# Comments are stripped before matching, so prose that mentions Input. or randf( is fine.
set -euo pipefail

ROOT="$(cd "${1:-$(dirname "$0")/..}" && pwd)"
SRC="$ROOT/src"
violations=0

report() { # file line rule message
	echo "${1#"$ROOT"/}:$2: [$3] $4"
	violations=$((violations + 1))
}

gd_files() { # layer
	[[ -d "$SRC/$1" ]] || return 0
	find "$SRC/$1" -type f -name '*.gd' | sort
}

# Prints "<line>:<text>" for lines matching an extended regex, ignoring comments.
scan() { # file regex
	sed 's/#.*//' "$1" | grep -nE "$2" || true
}

forbid() { # layer rule regex message [exempt_relative_path]
	local layer="$1" rule="$2" regex="$3" message="$4" exempt="${5:-}"
	local file hit
	while IFS= read -r file; do
		[[ -n "$exempt" && "$file" == "$ROOT/$exempt" ]] && continue
		while IFS= read -r hit; do
			[[ -z "$hit" ]] && continue
			report "$file" "${hit%%:*}" "$rule" "$message"
		done < <(scan "$file" "$regex")
	done < <(gd_files "$layer")
}

# class_name declarations of a layer, one per line.
class_names() { # layer
	local file
	while IFS= read -r file; do
		sed -nE 's/^[[:space:]]*class_name[[:space:]]+([A-Za-z_][A-Za-z0-9_]*).*/\1/p' "$file"
	done < <(gd_files "$1")
}

# A layer may not reach a higher layer by resource path or by class_name.
forbid_dependency() { # layer target
	local layer="$1" target="$2" name
	forbid "$layer" "dependency" "res://src/$target/" "$layer/ must not load from $target/"
	while IFS= read -r name; do
		[[ -z "$name" ]] && continue
		forbid "$layer" "dependency" "(^|[^A-Za-z0-9_])$name([^A-Za-z0-9_]|$)" \
			"$layer/ must not use $name from $target/"
	done < <(class_names "$target")
}

# sim/: pure, deterministic logic. See ARCHITECTURE.md 4.7 and 4.8.
SCENE_TYPES="Node|Node2D|Node3D|Control|CanvasItem|CanvasLayer|Viewport|Window|SceneTree"
forbid sim "sim-node" "(^|[[:space:]])extends[[:space:]]+($SCENE_TYPES)([^A-Za-z0-9_]|$)" \
	"sim/ must not extend a scene-tree type"
forbid sim "sim-scene-tree" '(get_tree|get_node|get_parent|add_child|queue_free)\(|\$[A-Za-z_"]' \
	"sim/ must not touch the scene tree"
forbid sim "sim-input" '(^|[^A-Za-z0-9_])Input(Event[A-Za-z]*)?([^A-Za-z0-9_]|$)' \
	"sim/ must not read input; it receives SimInput"
forbid sim "sim-global-rng" \
	'(^|[^.A-Za-z0-9_])(randf|randi|randf_range|randi_range|randfn|randomize|seed|rand_from_seed)\(' \
	"sim/ must not use the global RNG; use sim/rng.gd"
forbid sim "sim-rng-outside-wrapper" 'RandomNumberGenerator' \
	"only sim/rng.gd may create a RandomNumberGenerator" "src/sim/rng.gd"
forbid sim "sim-time" '(^|[^A-Za-z0-9_])Time\.|OS\.get_(ticks_msec|ticks_usec|unix_time|system_time)' \
	"sim/ must not read system time"
forbid sim "sim-audio" 'AudioStreamPlayer|AudioServer' "sim/ must not play audio"

# view/ and ui/ read the sim only through SimWorld's public read-only API (ARCHITECTURE.md 2):
# reaching another object's private member (obj._x) would bypass it. self._x and super._x are
# the object's own members and stay allowed.
forbid_private_access() { # layer
	local layer="$1" file hit
	while IFS= read -r file; do
		while IFS= read -r hit; do
			[[ -z "$hit" ]] && continue
			report "$file" "${hit%%:*}" "private-access" \
				"$layer/ must not use another object's private members (obj._name)"
		done < <(sed -e 's/#.*//' -e 's/\(^\|[^A-Za-z0-9_]\)\(self\|super\)\._/\1\2_own_/g' "$file" |
			grep -nE '[]A-Za-z0-9_)]\._[A-Za-z]' || true)
	done < <(gd_files "$layer")
}
for layer in view ui; do forbid_private_access "$layer"; done

for target in app ui view meta debug; do forbid_dependency sim "$target"; done
for target in app ui view sim meta debug; do forbid_dependency data "$target"; done
for target in app ui view debug; do forbid_dependency meta "$target"; done
for layer in view ui; do forbid_dependency "$layer" app; done

if ((violations > 0)); then
	echo "check_layers: $violations violation(s)" >&2
	exit 1
fi
echo "check_layers: ok"
