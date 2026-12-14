class_name GateText
extends RefCounted
## What a gate says (GAME_DESIGN.md 5.2): "+12", "−8", "×1.5", "+20%". Bonus gates add a caption
## with their name ("ATK"), growth gates one with their level ("Lv 2/5").

const BONUS_NAMES := {
	GateEffect.Kind.ATK: "ATK",
	GateEffect.Kind.SPD: "SPD",
	GateEffect.Kind.RANGE: "RANGE",
}


static func value_text(kind: int, value: float) -> String:
	match kind:
		GateEffect.Kind.COUNT:
			return TextFormat.signed_count(value)
		GateEffect.Kind.MULTIPLY:
			return "×" + TextFormat.trim(value)
	return "+" + TextFormat.percent(value)


## level is the zero-based ladder position; players see it counted from 1.
static func caption_text(kind: int, growth: bool, level: int, levels: int) -> String:
	var parts: PackedStringArray = []
	if BONUS_NAMES.has(kind):
		parts.append(BONUS_NAMES[kind])
	if growth:
		parts.append("Lv %d/%d" % [level + 1, levels])
	return " ".join(parts)


## Blue gates help, red ones cost soldiers. A growth gate turns blue once its ladder crosses zero.
static func is_positive(kind: int, value: float) -> bool:
	if kind == GateEffect.Kind.MULTIPLY:
		return value >= 1.0
	return value >= 0.0
