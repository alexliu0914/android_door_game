class_name GateEffect
extends RefCounted
## What a gate does to the army (ARCHITECTURE.md 4.9). Lives in data/ because both GatesDef
## (per-effect settings, indexed by Kind) and the sim use it.

## UNIT adds soldiers of the gate's own unit type (GateStore.unit), P3-1.
enum Kind { COUNT, MULTIPLY, ATK, SPD, RANGE, UNIT }

const KIND_COUNT := 6
