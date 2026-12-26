class_name ArrivalStage
extends RefCounted
## The first picture after touchdown: puts the landing incident and a few of the planet's own people where
## the camera ends up looking, clear of walls, props and the status panel. Nobody is added: people from the
## far end of the map are moved over (and live here from then on), so the crowd costs what it always did.

const PEOPLE := 4            ## moved in until this many passers-by are in the picture
const HOLD := 16.0           ## seconds they keep doing what they're doing before normal life takes over
const APART := 2.1

var level: Node3D
var _cam := Transform3D()
var _tan := 0.0
var _aspect := 1.6
var _rng := RandomNumberGenerator.new()
var _talked := false
var _ship := AABB()  # where the Odd Duck comes to rest: right now it's still up in the air


static func set_up(p_level: Node3D) -> void:
	var s := ArrivalStage.new()
	s.level = p_level
	s._run()


func _run() -> void:
	_rng.seed = int(level.level_seed) * 31 + 7
	# The play camera's final pose over the player (CameraRig._apply_pose), before the crane gets there.
	var pitch := deg_to_rad(level.camera_pitch)
	var at: Vector3 = level.player.global_position * Vector3(1, 0, 1) + Vector3(0, 0.9, 0)
	_cam = Transform3D(Basis(Vector3.RIGHT, -pitch), at + Vector3(0, sin(pitch), cos(pitch)) * float(level.camera_distance))
	_tan = tan(deg_to_rad(float(level.camera_fov) * 0.5))
	var view: Vector2 = level.get_viewport().get_visible_rect().size
	_aspect = clampf(view.x / maxf(view.y, 1.0), 1.3, 1.6)  # wider screens just see more
	var ship: Node3D = level.nav_region.find_child("OddDuck", true, false) as Node3D
	if ship:
		_ship = AABB(Vector3(ship.global_position.x - 2.7, 0.0, ship.global_position.z - 1.3), Vector3(5.8, 3.0, 2.6))
	var spots := _spots(at, 1.0)
	if spots.size() < 24:
		spots = _spots(at, 0.5)  # a narrow street: look more closely
	if spots.is_empty():
		return
	var taken: Array = [at * Vector3(1, 0, 1)]
	for n in level.get_tree().get_nodes_in_group("npc"):  # people with a part of their own keep their place and their room
		if not n in level.street_cast and (n.role != "civilian" or n.story_id != "" or n.persona_id != ""):
			taken.append(n.global_position * Vector3(1, 0, 1))
	_place_event(spots, taken, at)
	_place_people(spots, taken)


## Every open tile centre (and the points between) that the final picture shows clearly.
func _spots(at: Vector3, step: float) -> Array:
	var out := []
	for x in range(roundi(-10.0 / step), roundi(10.0 / step) + 1):
		for z in range(roundi(-16.0 / step), roundi(4.0 / step) + 1):
			var p := Vector3(snappedf(at.x, 1.0) + x * step, 0.0, snappedf(at.z, 1.0) + z * step)
			if level.builder.is_floor_at(p) and p.distance_to(at * Vector3(1, 0, 1)) > 2.4 and _room(p) and shows(p):
				out.append(p)
	return out


func _room(p: Vector3) -> bool:
	if _ship.has_volume() and _ship.grow(0.5).has_point(p + Vector3(0, 0.8, 0)):
		return false
	var q := PhysicsShapeQueryParameters3D.new()
	var s := SphereShape3D.new()
	s.radius = 0.5
	q.shape = s
	q.transform = Transform3D(Basis(), p + Vector3(0, 0.8, 0))
	q.collision_mask = 1
	return level.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


## Is somebody standing here in the picture: head and body, not behind anything, not under the status panel?
func shows(p: Vector3) -> bool:
	var space: PhysicsDirectSpaceState3D = level.get_world_3d().direct_space_state
	for h in [0.4, 1.6]:
		if not _on_picture(p + Vector3(0, h, 0)):
			return false
		if _ship.has_volume() and _ship.intersects_segment(_cam.origin, p + Vector3(0, h, 0)):
			return false
		var ray := PhysicsRayQueryParameters3D.create(_cam.origin, p + Vector3(0, h, 0), 1 | 128)
		if not space.intersect_ray(ray).is_empty():
			return false
	return true


## Inside the frame, and not under the status panel in the top left corner.
func _on_picture(p: Vector3) -> bool:
	var v := _cam.affine_inverse() * p
	if v.z > -1.0:
		return false
	var x := v.x / (-v.z * _tan * _aspect)
	var y := v.y / (-v.z * _tan)
	return absf(x) < 0.9 and y < 0.9 and y > -0.72 and not (x < -0.3 and y > 0.36)


## The incident: ahead of the player and near the middle, with room for everybody in it.
func _place_event(spots: Array, taken: Array, at: Vector3) -> void:
	var cast: Array = level.street_cast
	if cast.is_empty():
		return
	var best := Vector3.INF
	var best_score := -INF
	var offs := [Vector3(1.4, 0, 0.2), Vector3(-1.3, 0, -0.3), Vector3(0.4, 0, -1.3)]
	for p in spots:
		var rel: Vector3 = p - at
		var score := -absf(-rel.z - 5.5) - absf(absf(rel.x) - 2.5) * 0.6
		for i in cast.size() - 1:
			if not shows(p + offs[i]) or not _room(p + offs[i]):
				score -= 4.0
		if not _on_picture(p + Vector3(0, 3.1, 0)):
			score -= 8.0  # the "!" over their head has to show as well
		for t in taken:
			score -= maxf(0.0, 3.4 - p.distance_to(t)) * 1.5  # two markers on one spot can't be read
		if score > best_score:
			best_score = score
			best = p
	for i in cast.size():
		var spot: Vector3 = best if i == 0 else best + offs[i - 1]
		if i > 0 and not _room(spot):
			spot = best + Vector3(0.7 * i, 0, 0.5)
		cast[i].settle(spot)
		taken.append(spot)
	# They face each other; somebody on their own plays to the street.
	for i in cast.size():
		var face: Vector3 = Vector3(0.4, 0, 1) if cast.size() == 1 else (cast[1] if i == 0 else cast[0]).position - cast[i].position
		cast[i].stand_by("plead" if i == 0 else "queue", StreetDirector.LANDING_WAIT + 8.0, face)


## Passers-by: two who are talking to each other, the others busy with their own day.
func _place_people(spots: Array, taken: Array) -> void:
	var here := 0
	var far := []
	for n in level.get_tree().get_nodes_in_group("npc"):
		if n.story_id != "" or n.persona_id != "" or n.state != "idle":
			continue
		if shows(n.global_position * Vector3(1, 0, 1)):
			here += 1
			taken.append(n.global_position * Vector3(1, 0, 1))
			if n.role == "civilian":  # whoever is here stays for the picture instead of strolling out of it
				n.linger(HOLD, Vector3(_rng.randf_range(-1, 1), 0, 1))
		elif n.role == "civilian":
			far.append(n)
	far.sort_custom(func(a, b): return a.global_position.distance_squared_to(_cam.origin) > b.global_position.distance_squared_to(_cam.origin))
	_shuffle(spots)
	var pair: Node = null
	while here < PEOPLE and not far.is_empty():
		var spot := Vector3.INF
		if pair != null:  # the second half of a conversation stands next to the first
			for off in [Vector3(1.3, 0, 0.1), Vector3(-1.3, 0, 0.1), Vector3(1.0, 0, -0.9), Vector3(-1.0, 0, -0.9)]:
				var p: Vector3 = pair.position * Vector3(1, 0, 1) + off
				if shows(p) and _room(p) and level.builder.is_floor_at(p) and _free(p, taken, 1.1):
					spot = p
					break
		if spot == Vector3.INF:
			for gap in [APART, 1.0]:  # closer together where there's little room
				for p in spots:
					if _free(p, taken, gap):
						spot = p
						break
				if spot != Vector3.INF:
					break
		if spot == Vector3.INF:
			return
		var n: Node = far.pop_front()
		n.settle(spot)
		taken.append(spot)
		here += 1
		if pair != null and n.position.distance_to(pair.position) < 1.8:
			n.stand_by("queue", HOLD, pair.position - n.position)
			pair.stand_by("queue", HOLD, n.position - pair.position)
			pair = null
		else:
			n.stand_by("phone", HOLD, Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(0.3, 1.0)))
			pair = n if pair == null and not _talked else null
			_talked = _talked or pair != null


func _free(p: Vector3, taken: Array, gap: float) -> bool:
	for t in taken:
		if p.distance_to(t) < gap:
			return false
	return true


func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t
