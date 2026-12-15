class_name TextFormat
extends RefCounted
## Number formatting shared by the HUD and the gate labels, so a gate that says "ATK +20%" and
## the HUD that later shows "ATK +20%" can never disagree.

## U+2212, wider than a hyphen and readable at a glance on a phone.
const MINUS := "−"


## At most `decimals` decimals, never trailing zeros: 1.5 -> "1.5", 2.0 -> "2", and with two
## decimals 1.25 -> "1.25".
static func trim(v: float, decimals: int = 1) -> String:
	var snapped := snappedf(absf(v), pow(10.0, -decimals))
	var text := String.num(snapped, decimals)
	if text.contains("."):
		text = text.rstrip("0").trim_suffix(".")
	return (MINUS if v < 0.0 and snapped > 0.0 else "") + text


## A signed whole number: +12, −8, +0.
static func signed_count(v: float) -> String:
	var n := roundi(v)
	return "+%d" % n if n >= 0 else "%s%d" % [MINUS, -n]


## A fraction as a percentage with at most one decimal: 0.2 -> "20%", 0.125 -> "12.5%".
static func percent(v: float) -> String:
	return trim(v * 100.0) + "%"
