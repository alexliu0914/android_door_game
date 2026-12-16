class_name GateEffect
extends RefCounted
## What a gate does to the army (ARCHITECTURE.md 4.9). Lives in data/ because both GatesDef
## (per-effect settings, indexed by Kind) and the sim use it.

## UNIT adds soldiers of the gate's own unit type (GateStore.unit), P3-1. DIVIDE shares the COUNT
## ladder: a value v <= -1 divides the head count by 1 - v, v >= 0 adds v soldiers (P3-10).
enum Kind { COUNT, MULTIPLY, ATK, SPD, RANGE, UNIT, DIVIDE }

const KIND_COUNT := 7
## Effect names in gates.json, in Kind order.
const KEYS: PackedStringArray = ["count", "multiply", "atk", "spd", "range", "unit", "divide"]
