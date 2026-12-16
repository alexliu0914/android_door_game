class_name CrateReward
extends RefCounted
## What a barrel gives when it breaks (P3-9, P3-13, ARCHITECTURE.md 4.11): soldiers, a short
## fire-rate or damage boost, a weapon upgrade, or nothing. Lives in data/ because ObstaclesDef
## (per-kind weights) and the sim use it.

enum Kind { COUNT, SPD, ATK, WEAPON, NONE }

## Kinds drawn by weight; NONE is a barrel without a reward.
const KIND_COUNT := 4
