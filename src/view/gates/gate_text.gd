class_name GateText
extends RefCounted
## What a gate says (GAME_DESIGN.md 5.2): "+12", "−8", "×1.5", "+20%". Bonus gates add a caption
## with their name ("ATK"), growth gates one that says how to grow them. A growth gate has up to
## 100 levels (D20), so the caption does not count them: the big number is the live value and the
## gate's bar shows how full it is.

const BONUS_NAMES := {
	GateEffect.Kind.ATK: "ATK",
	GateEffect.Kind.SPD: "SPD",
	GateEffect.Kind.RANGE: "RANGE",
}

## English like the bonus names: Label3D cannot rely on a CJK system font (see the gate text test).
const GROWTH_CAPTION := "SHOOT UP"
## A sealed gate gives nothing until its seal is shot to pieces (P3-8).
const SEAL_CAPTION := "BREAK"


static func value_text(kind: int, value: float) -> String:
	match kind:
		GateEffect.Kind.COUNT, GateEffect.Kind.UNIT:
			return TextFormat.signed_count(value)
		GateEffect.Kind.DIVIDE:
			if roundi(value) <= -1:
				return "÷%d" % (1 - roundi(value))
			return TextFormat.signed_count(value)
		GateEffect.Kind.MULTIPLY:
			# multiply.round is at least 0.01 (gates.schema.json), so two decimals show any step.
			return "×" + TextFormat.trim(value, 2)
	return "+" + TextFormat.percent(value)


## unit_label names the unit a UNIT gate adds ("SHOTGUN"); other gates ignore it. max_gain, the
## soldiers a growth gate gives once full, replaces "SHOOT UP" with "MAX +80" (P4-A1.5); `extra` is
## appended as it is (a multiplier's "+12" or "×1.2").
static func caption_text(
	kind: int,
	growth: bool,
	unit_label: String = "",
	sealed: bool = false,
	max_gain: float = NAN,
	extra: String = ""
) -> String:
	var parts: PackedStringArray = []
	if sealed:
		parts.append(SEAL_CAPTION)
	if BONUS_NAMES.has(kind):
		parts.append(BONUS_NAMES[kind])
	if kind == GateEffect.Kind.UNIT:
		parts.append(unit_label)
	if growth:
		parts.append(GROWTH_CAPTION if is_nan(max_gain) else max_text(max_gain))
	if not extra.is_empty():
		parts.append(extra)
	return " ".join(parts)


## "MAX +80": what a growth gate gives once full.
static func max_text(max_gain: float) -> String:
	return "MAX " + TextFormat.signed_count(max_gain)


## A multiplier's two numbers (P4-A1.5): the factor while it multiplies the whole army, and the
## soldiers it actually adds once the army is past the field it counts; the other goes in the
## caption. Returns [value text, caption extra].
static func multiply_texts(value: float, gain: float, capped: bool) -> PackedStringArray:
	var factor := value_text(GateEffect.Kind.MULTIPLY, value)
	if is_nan(gain):
		return PackedStringArray([factor, ""])
	var soldiers := TextFormat.signed_count(gain)
	if capped:
		return PackedStringArray([soldiers, factor])
	return PackedStringArray([factor, soldiers])


## Blue gates help, red ones cost soldiers. A growth gate turns blue once its ladder crosses zero.
static func is_positive(kind: int, value: float) -> bool:
	if kind == GateEffect.Kind.MULTIPLY:
		return value >= 1.0
	return value >= 0.0
