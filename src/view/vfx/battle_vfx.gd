class_name BattleVfx
extends Node3D
## The short effects of a battle (GAME_DESIGN.md 10): muzzle flashes, hit sparks, gate shards,
## landing pillars and rings, explosions, spike hits and the golden gate ring. Each kind is one
## PopPool, created once in _ready. A per-frame cap on muzzle flashes, sparks, blasts and spike
## hits keeps a 300-soldier volley or a chain of barrels from flooding the pools; past it the
## extra ones add nothing a player can see. Colours and sizes here are placeholders for P7.

const MUZZLE_CAPACITY := 256
const MUZZLE_PER_FRAME := 48
const MUZZLE_LIFE := 0.08
## Height of a soldier's centre (BattleView's soldier renderer), the origin of BARREL_AT.
const MUZZLE_HEIGHT := 0.45
const SPARK_CAPACITY := 384
const SPARK_HITS_PER_FRAME := 12
const SPARKS_PER_HIT := 2
const SPARK_LIFE := 0.2
const SHARD_CAPACITY := 192
const SHARD_COUNT := 16
const SHARD_LIFE := 0.7
const PILLAR_CAPACITY := 24
const PILLARS_PER_FRAME := 10
const RING_CAPACITY := 16
const FIREBALL_CAPACITY := 8
const GOLD_CAPACITY := 8
## A chain of explosive barrels can go off in one step; past this many in one frame the extra
## blasts add nothing a player can see.
const EXPLOSIONS_PER_FRAME := 3
const EXPLOSION_SHARDS := 18
const EXPLOSION_LIFE := 0.45
const SPIKE_HITS_PER_FRAME := 4
const SPIKE_SHARDS := 8
const MUZZLE_COLOR := Color(1.0, 0.88, 0.4, 1.0)
const SPARK_COLOR := Color(1.0, 0.95, 0.6, 1.0)
const GOOD_COLOR := Color(0.35, 0.65, 1.0, 0.9)
const BAD_COLOR := Color(1.0, 0.3, 0.25, 0.9)
const LAND_COLOR := Color(0.6, 0.9, 1.0, 0.55)
const STEEL_COLOR := Color(0.78, 0.8, 0.88, 0.95)
const DUD_COLOR := Color(0.45, 0.45, 0.5, 0.7)
const DUD_SHARDS := 5
const CRATE_SHARDS := 12
const BOSS_SHARDS := 48
const BOSS_COLOR := Color(1.0, 0.8, 0.3, 1.0)
const FIRE_COLOR := Color(1.0, 0.55, 0.15, 1.0)
const BLAST_COLOR := Color(1.0, 0.85, 0.5, 0.9)
const BLOOD_COLOR := Color(0.85, 0.05, 0.05, 1.0)
const GOLD_COLOR := Color(1.0, 0.82, 0.25, 1.0)
const SHOCK_COLOR := Color(1.0, 0.55, 0.3, 0.85)
const DUST_COLOR := Color(0.6, 0.5, 0.42, 0.8)
const SHOCKWAVE_LIFE := 0.45
const SHOCK_DUST := 10
## P4-A2: a knocked-out soldier's shards, a refill's streak, the smash's slam.
const KNOCK_COLOR := Color(0.25, 0.5, 0.95, 0.9)
const KNOCK_SHARDS := 2
const STREAK_COLOR := Color(0.55, 0.85, 1.0, 0.8)
const STREAK_LIFE := 0.3
const SLAM_DUST := 14

var _muzzle: PopPool
var _sparks: PopPool
var _shards: PopPool
var _pillars: PopPool
var _rings: PopPool
var _fireballs: PopPool
var _gold: PopPool
var _muzzles_this_frame: int = 0
var _hits_this_frame: int = 0
var _pillars_this_frame: int = 0
var _explosions_this_frame: int = 0
var _spikes_this_frame: int = 0
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.seed = 5
	var add := _material(true)
	var mix := _material(false)
	_muzzle = _pool(_box(Vector3(1.0, 1.0, 1.8)), add, MUZZLE_CAPACITY, 0.0)
	_sparks = _pool(_box(Vector3.ONE), add, SPARK_CAPACITY, 16.0)
	_shards = _pool(_box(Vector3(1.0, 1.0, 0.25)), mix, SHARD_CAPACITY, 16.0)
	_pillars = _pool(_cylinder(1.0), add, PILLAR_CAPACITY, 0.0)
	var torus := TorusMesh.new()
	torus.inner_radius = 0.43
	torus.outer_radius = 0.5
	torus.rings = 20
	torus.ring_segments = 6
	_rings = _pool(torus, add, RING_CAPACITY, 0.0)
	_gold = _pool(torus, add, GOLD_CAPACITY, 0.0)
	var sphere := SphereMesh.new()
	sphere.radial_segments = 12
	sphere.rings = 6
	_fireballs = _pool(sphere, add, FIREBALL_CAPACITY, 0.0)


## Pass the soldier's position; the flash sits at the muzzle, in front of the body.
## A flash at the barrel tip of a soldier at (x, z) whose shot leaves along (drift, -1) (P4-A3:
## turned like the soldier's body, see SoldierMesh and SquadAim).
func muzzle(x: float, z: float, drift: float = 0.0) -> void:
	if _muzzles_this_frame >= MUZZLE_PER_FRAME:
		return
	_muzzles_this_frame += 1
	var c := 1.0 / sqrt(1.0 + drift * drift)
	var sn := -drift * c
	var tip := SoldierMesh.BARREL_AT + Vector3(0.0, 0.0, -SoldierMesh.BARREL.z * 0.5 - 0.1)
	var pos := Vector3(
		x + tip.x * c + tip.z * sn, MUZZLE_HEIGHT + tip.y, z - tip.x * sn + tip.z * c
	)
	_muzzle.spawn(pos, Vector3.ZERO, MUZZLE_LIFE, Vector2(0.42, 0.42), 0.25, MUZZLE_COLOR, drift)


func hit(x: float, z: float) -> void:
	if _hits_this_frame >= SPARK_HITS_PER_FRAME:
		return
	_hits_this_frame += 1
	for k in SPARKS_PER_HIT:
		var v := Vector3(
			_rng.randf_range(-2.5, 2.5), _rng.randf_range(2.0, 4.5), _rng.randf_range(0.5, 3.0)
		)
		_sparks.spawn(Vector3(x, 0.8, z), v, SPARK_LIFE, Vector2(0.13, 0.13), 0.2, SPARK_COLOR)


## The gate between span.x and span.y at z breaks into falling shards.
func gate_shatter(span: Vector2, z: float, positive: bool) -> void:
	_shatter(span, z, GOOD_COLOR if positive else BAD_COLOR, SHARD_COUNT, 0.3)


## A seal breaks off its gate in steel-grey shards; the gate itself stays.
func seal_shatter(span: Vector2, z: float) -> void:
	_shatter(span, z, STEEL_COLOR, SHARD_COUNT, 0.26)
	var centre := (span.x + span.y) * 0.5
	_rings.spawn(Vector3(centre, 1.5, z), Vector3.ZERO, 0.3, Vector2(2.0, 1.0), 2.0, STEEL_COLOR)


## A sealed gate passed unbroken: a few dull grey flakes, nothing like a reward.
func dud(span: Vector2, z: float) -> void:
	_shatter(span, z, DUD_COLOR, DUD_SHARDS, 0.2)


## A supply crate bursts open in the colour of its reward.
func crate_burst(x: float, z: float, color: Color) -> void:
	_shatter(Vector2(x - 0.6, x + 0.6), z, color, CRATE_SHARDS, 0.22)
	_rings.spawn(Vector3(x, 0.4, z), Vector3.ZERO, 0.35, Vector2(1.5, 1.0), 2.5, color)


## The boss goes down in a big golden burst.
func boss_burst(x: float, z: float, width: float) -> void:
	_shatter(Vector2(x - width, x + width), z, BOSS_COLOR, BOSS_SHARDS, 0.45)
	for k in 3:
		var size := Vector2(3.0 + 2.5 * k, 1.0)
		_rings.spawn(Vector3(x, 0.5 + k, z), Vector3.ZERO, 0.7 + 0.15 * k, size, 3.5, BOSS_COLOR)


## An explosive barrel went off: a fireball, a shockwave ring that ends at the blast radius, and
## burning debris.
func explosion(x: float, z: float, radius: float) -> void:
	if _explosions_this_frame >= EXPLOSIONS_PER_FRAME:
		return
	_explosions_this_frame += 1
	var r := maxf(radius, 0.5)
	var pos := Vector3(x, 0.4, z)
	_fireballs.spawn(pos, Vector3.ZERO, 0.3, Vector2(r * 0.8, r * 0.8), 1.6, FIRE_COLOR)
	# The torus is 1 m across at scale 1: start at a quarter of the blast, end at its edge.
	var ring := Vector2(r * 0.5, 2.0)
	_rings.spawn(Vector3(x, 0.15, z), Vector3.ZERO, EXPLOSION_LIFE, ring, 4.0, BLAST_COLOR)
	_radial(pos, EXPLOSION_SHARDS, r * 2.5, FIRE_COLOR, 0.28)


## The boss landed a jump: a ground ring that spreads from the body to past the warned circle,
## and a little dust; no flash (P4-A).
func shockwave(x: float, z: float, radius: float) -> void:
	var r := maxf(radius, 0.5)
	var pos := Vector3(x, 0.12, z)
	# The torus is 1 m across at scale 1: start at the radius, end at twice it.
	_rings.spawn(pos, Vector3.ZERO, SHOCKWAVE_LIFE, Vector2(r * 2.0, 1.2), 2.0, SHOCK_COLOR)
	_rings.spawn(pos, Vector3.ZERO, SHOCKWAVE_LIFE * 0.6, Vector2(r, 2.0), 2.4, BLAST_COLOR)
	_radial(pos, SHOCK_DUST, r * 2.0, DUST_COLOR, 0.3)


## The boss smashed the warned rectangle: a ring at its near edge and dust and a band of light
## along its length, so the slam reads as short and local (P4-A2).
func slam(cx: float, near_z: float, width: float, depth: float) -> void:
	var pos := Vector3(cx, 0.12, near_z)
	_rings.spawn(pos, Vector3.ZERO, SHOCKWAVE_LIFE, Vector2(width, 1.2), 2.0, SHOCK_COLOR)
	var band := Vector3(cx, 0.3, near_z + depth * 0.5)
	_pillars.spawn(band, Vector3.ZERO, 0.25, Vector2(width, 0.6), 1.3, BLAST_COLOR)
	for k in SLAM_DUST:
		var p := Vector3(
			cx + _rng.randf_range(-0.5, 0.5) * width,
			0.2,
			near_z + _rng.randf_range(0.0, 1.0) * depth
		)
		var v := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(2.0, 5.0), 2.0)
		_shards.spawn(p, v, SHARD_LIFE, Vector2(0.3, 0.3), 0.3, DUST_COLOR)


## A soldier knocked out by the boss: two blue shards thrown back (+z) and up, fading.
func knocked(x: float, z: float) -> void:
	var pos := Vector3(x, 0.5, z)
	for k in KNOCK_SHARDS:
		var v := Vector3(_rng.randf_range(-1.0, 1.0), _rng.randf_range(2.0, 4.0), 4.0)
		_shards.spawn(pos, v, 0.45, Vector2(0.18, 0.18), 0.2, KNOCK_COLOR)


## A refill moving up from the back of the army to its place: a short streak.
func refill_streak(from: Vector3, to: Vector3) -> void:
	var v := (to - from) / STREAK_LIFE
	_sparks.spawn(from, v, STREAK_LIFE, Vector2(0.12, 0.12), 0.6, STREAK_COLOR)


## Spikes caught soldiers: a red spray and a quick red flash on the trap.
func spike_hit(x: float, z: float) -> void:
	if _spikes_this_frame >= SPIKE_HITS_PER_FRAME:
		return
	_spikes_this_frame += 1
	var pos := Vector3(x, 0.3, z)
	_radial(pos, SPIKE_SHARDS, 2.0, BLOOD_COLOR, 0.16)
	_rings.spawn(pos, Vector3.ZERO, 0.25, Vector2(1.0, 1.0), 2.0, BLOOD_COLOR)


## A gate that helped: a golden ring spreads out around the squad; a big gain (a multiplier, a
## batch that at least doubles the army) gets a second, wider ring and a golden column.
func gold_ring(x: float, z: float, big: bool) -> void:
	var pos := Vector3(x, 0.12, z)
	_gold.spawn(pos, Vector3.ZERO, 0.5, Vector2(2.0, 1.5), 3.0, GOLD_COLOR)
	if big:
		_gold.spawn(pos, Vector3.ZERO, 0.8, Vector2(3.0, 2.5), 4.0, GOLD_COLOR)
		var column := pos + Vector3(0.0, 3.0, 0.0)
		_pillars.spawn(column, Vector3.ZERO, 0.6, Vector2(2.5, 6.0), 0.2, GOLD_COLOR)


## Golden rings alive right now.
func gold_live_count() -> int:
	return _gold.live_count()


func _radial(pos: Vector3, count: int, speed: float, color: Color, size: float) -> void:
	for k in count:
		var a := _rng.randf() * TAU
		var sp := _rng.randf_range(0.4, 1.0) * speed
		var v := Vector3(cos(a) * sp, _rng.randf_range(3.0, 7.0), sin(a) * sp)
		_shards.spawn(pos, v, SHARD_LIFE, Vector2(size, size), 0.3, color)


func _shatter(span: Vector2, z: float, color: Color, count: int, size: float) -> void:
	var centre := (span.x + span.y) * 0.5
	for k in count:
		var x := _rng.randf_range(span.x, span.y)
		var pos := Vector3(x, _rng.randf_range(0.3, 2.0), z)
		var v := Vector3((x - centre) * 1.2, _rng.randf_range(2.0, 6.0), _rng.randf_range(1.0, 4.0))
		_shards.spawn(pos, v, SHARD_LIFE, Vector2(size, size), 0.3, color)


## New soldiers drop in: a ring on the squad for the batch...
func soldiers_added(squad_x: float) -> void:
	_rings.spawn(Vector3(squad_x, 0.08, 0.0), Vector3.ZERO, 0.5, Vector2(2.5, 1.0), 3.0, LAND_COLOR)


## ...and a pillar of light where each newcomer landed, a few per frame.
func soldier_landed(x: float, z: float) -> void:
	if _pillars_this_frame >= PILLARS_PER_FRAME:
		return
	_pillars_this_frame += 1
	_pillars.spawn(Vector3(x, 3.0, z), Vector3.ZERO, 0.5, Vector2(0.7, 6.0), 0.0, LAND_COLOR)


## Effects alive right now, all kinds together.
func live_count() -> int:
	var n := 0
	for pool: PopPool in _all_pools():
		n += pool.live_count()
	return n


## Moves every effect on and re-arms the per-frame caps. Call once per frame, after the events.
func update(delta: float) -> void:
	_muzzles_this_frame = 0
	_hits_this_frame = 0
	_pillars_this_frame = 0
	_explosions_this_frame = 0
	_spikes_this_frame = 0
	for pool: PopPool in _all_pools():
		pool.update(delta)


func _all_pools() -> Array[PopPool]:
	return [_muzzle, _sparks, _shards, _pillars, _rings, _fireballs, _gold]


func _pool(mesh: Mesh, material: Material, capacity: int, gravity: float) -> PopPool:
	var pool := PopPool.new()
	pool.setup(mesh, material, capacity, gravity)
	add_child(pool)
	return pool


func _material(additive: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if additive:
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	return m


static func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


static func _cylinder(height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.5
	mesh.bottom_radius = 0.5
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 1
	return mesh
