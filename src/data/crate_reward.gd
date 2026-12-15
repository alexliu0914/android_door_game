class_name CrateReward
extends RefCounted
## What a supply crate gives when it breaks (P3-9, ARCHITECTURE.md 4.10): soldiers, or a short
## fire-rate or damage boost. Lives in data/ because GatesDef (per-kind weights) and the sim use it.

enum Kind { COUNT, SPD, ATK }

const KIND_COUNT := 3
