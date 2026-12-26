class_name Stray
extends Node3D
## A small animal that bolts out of something you disturbed, runs for the clearest gap and is gone.
## Built from a few low-poly shapes; no collisions, no thinking, frees itself after two seconds.

const KINDS := {
	"rat": {"color": Color(0.42, 0.36, 0.34), "size": Vector3(0.16, 0.15, 0.36), "count": 1, "speed": 6.5, "tail": true},
	"roach": {"color": Color(0.3, 0.16, 0.08), "size": Vector3(0.12, 0.05, 0.2), "count": 6, "speed": 5.0},
	"lizard": {"color": Color(0.35, 0.75, 0.4), "size": Vector3(0.15, 0.1, 0.42), "count": 1, "speed": 7.5, "tail": true},
	"crab": {"color": Color(0.9, 0.4, 0.3), "size": Vector3(0.42, 0.18, 0.28), "count": 1, "speed": 4.5, "sideways": true},
	"moth": {"color": Color(0.95, 0.9, 0.7), "size": Vector3(0.24, 0.02, 0.14), "count": 8, "speed": 2.6, "flies": true},
}
const LIFE := 2.2

var _dir := Vector3.FORWARD
var _speed := 6.0
var _t := 0.0
var _flies := false
var _phase := 0.0


static func run_out(parent: Node, from: Vector3, kind: String, away_from: Vector3) -> void:
	var def: Dictionary = KINDS.get(kind, KINDS["rat"])
	var n := int(def["count"])
	var gap := _clearest(parent as Node3D, from, away_from)
	for i in n:
		var s := Stray.new()
		s._dir = gap.rotated(Vector3.UP, randf_range(-0.25, 0.25) if n == 1 else randf_range(-2.6, 2.6))
		s._speed = float(def["speed"]) * randf_range(0.85, 1.2)
		s._flies = bool(def.get("flies", false))
		s._phase = randf() * TAU
		s._build(def)
		parent.add_child(s)
		s.global_position = from * Vector3(1, 0, 1) + s._dir * 0.7 + Vector3(0, randf_range(0.6, 1.6) if s._flies else 0.1, 0)
		s.rotation.y = atan2(s._dir.x, s._dir.z) + (PI * 0.5 if def.get("sideways", false) else 0.0)


## The direction with the longest free run, leaning away from the player.
static func _clearest(world: Node3D, from: Vector3, away_from: Vector3) -> Vector3:
	var away := ((from - away_from) * Vector3(1, 0, 1)).normalized()
	var best := away if away != Vector3.ZERO else Vector3.FORWARD
	var best_score := -INF
	var space := world.get_world_3d().direct_space_state
	for i in 8:
		var d := Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 8.0)
		var a := from * Vector3(1, 0, 1) + Vector3(0, 0.3, 0) + d * 1.3
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(a, a + d * 9.0, 1))
		var free: float = 9.0 if hit.is_empty() else a.distance_to(hit["position"])
		var score := free + 3.0 * d.dot(away)
		if score > best_score:
			best_score = score
			best = d
	return best


func _build(def: Dictionary) -> void:
	var size: Vector3 = def["size"]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = def["color"]
	mat.roughness = 0.9
	if _flies:
		mat.emission_enabled = true
		mat.emission = def["color"]
		mat.emission_energy_multiplier = 0.6
	_box(size, Vector3(0, size.y * 0.5, 0), mat)
	if not _flies and int(def["count"]) == 1:
		_box(Vector3(size.x * 0.7, size.y * 0.8, size.x * 0.8), Vector3(0, size.y * 0.75, size.z * 0.55), mat)
	if def.get("tail", false):
		_box(Vector3(0.04, 0.04, size.z * 0.9), Vector3(0, size.y * 0.4, -size.z * 0.9), mat)
	if def.get("sideways", false):
		for side in [-1.0, 1.0]:
			_box(Vector3(0.12, 0.12, 0.12), Vector3(side * 0.24, 0.2, 0.24), mat)


func _box(size: Vector3, pos: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var b := BoxMesh.new()
	b.size = size
	b.material = mat
	mi.mesh = b
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _process(delta: float) -> void:
	_t += delta
	if _t >= LIFE:
		queue_free()
		return
	position += _dir * _speed * delta
	if _flies:
		position.y += (0.9 + sin(_t * 9.0 + _phase)) * delta
		rotation.z = sin(_t * 26.0 + _phase) * 0.7
	else:
		position.y = 0.02 + absf(sin(_t * 16.0 + _phase)) * 0.07
	if _t > LIFE - 0.4:
		scale = Vector3.ONE * maxf(0.05, (LIFE - _t) / 0.4)
