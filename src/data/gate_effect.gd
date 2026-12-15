class_name GateEffect
extends RefCounted
## What a gate does to the army (ARCHITECTURE.md 4.9). Lives in data/ because both GatesDef
## (per-effect settings, indexed by Kind) and the sim use it.

enum Kind { COUNT, MULTIPLY, ATK, SPD, RANGE }

const KIND_COUNT := 5
