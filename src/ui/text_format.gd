class_name TextFormat
extends RefCounted
## Number formatting shared by the HUD and the gate labels, so a gate that says "ATK +20%" and
## the HUD that later shows "ATK +20%" can never disagree.

## U+2212, wider than a hyphen and readable at a glance on a phone.
const MINUS := "−"


## At most one decimal, never a trailing ".0": 1.5 -> "1.5", 2.0 -> "2".
static func trim(v: float) -> String:
	var snapped := snappedf(absf(v), 0.1)
	var text := String.num(snapped, 1).trim_suffix(".0")
	return (MINUS if v < 0.0 and snapped > 0.0 else "") + text


## A signed whole number: +12, −8, +0.
static func signed_count(v: float) -> String:
	var n := roundi(v)
	return "+%d" % n if n >= 0 else "%s%d" % [MINUS, -n]


## A fraction as a percentage with at most one decimal: 0.2 -> "20%", 0.125 -> "12.5%".
static func percent(v: float) -> String:
	return trim(v * 100.0) + "%"
