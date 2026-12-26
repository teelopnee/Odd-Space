class_name StreetDirector
extends Node
## Keeps a planet from going quiet while you walk. When nothing has happened for 60-90 seconds, the next
## street event (data/stories.json "street") starts out of the camera's sight and its people run or walk up
## to you. They don't open a window: they stop next to you with a "!" and wait a while; talk to them or
## don't. Never while you're fighting or talking, never the same event twice in one life (Stories).
## The incident at the landing pad works the same way: ignore it and it comes over.

const QUIET := Vector2(60.0, 90.0)   ## seconds since the last talk or event, fights not counted
const LANDING_WAIT := 22.0           ## how long the landing incident plays before it notices you
const AFTER_FIGHT := 20.0
const PATIENCE := 24.0               ## how long they wait beside you
const TRAVEL_LIMIT := 45.0
const FROM := Vector2(11.0, 27.0)    ## how far away they start (straight line, metres)
const LONGEST_WAY := 40.0

var level: Node3D  # the Level that made us
var phase := ""    ## "" | "landing" | "coming" | "here"
var event_id := ""
var cast: Array = []
var quiet := 0.0

var _next_at := 75.0
var _calm := 0.0
var _t := 0.0
var _called := false
var _retry := 0.0
var _hud: Node = null


func _ready() -> void:
	name = "StreetDirector"
	_next_at = randf_range(QUIET.x, QUIET.y)
	EventBus.dialogue_requested.connect(func(_a, _b, _c, _d): quiet = 0.0)
	EventBus.shop_requested.connect(func(_a, _b, _c): quiet = 0.0)
	EventBus.story_event.connect(_on_story_event)
	if not level.street_cast.is_empty():
		phase = "landing"
		cast = level.street_cast
		event_id = str(cast[0].story_id).trim_prefix("street:")
		_dress(cast)


func _process(delta: float) -> void:
	var player: Node3D = level.player
	if player == null or not is_instance_valid(player) or player.input_locked or not player.is_alive():
		return
	if _hud == null or not is_instance_valid(_hud):
		_hud = get_tree().get_first_node_in_group("hud")
	var fighting := in_fight()
	var talking: bool = _hud != null and _hud._dialogue_open
	if phase == "":
		# A fight stops the clock; afterwards you get your breath back before anybody turns up.
		_calm = 0.0 if fighting else _calm + delta
		if not fighting and not talking:
			quiet += delta
		_retry -= delta
		if quiet >= _next_at and _calm >= AFTER_FIGHT and _retry <= 0.0:
			_start_next(player)
		return
	quiet = 0.0
	cast = cast.filter(func(n): return is_instance_valid(n) and n.state != "dead")
	if cast.is_empty() or cast[0].story_id == "":
		_over()
		return
	var lead: Node3D = cast[0]
	for n in cast:
		n.hold_errand(fighting or talking)
	if fighting or talking:
		return
	_t += delta
	match phase:
		"landing":
			if _t >= LANDING_WAIT or lead.global_position.distance_to(player.global_position) > 17.0:
				_come(player)
		"coming":
			if not _called and _on_screen(lead.global_position):
				_called = true
				lead.say(str(_enter().get("line", "")), 3.0)
				Audio.play_sfx("blip", 0.1, -4.0)
			if lead.state == "idle":  # there, or shaken out of it (a scare, a phone call)
				if lead.global_position.distance_to(player.global_position) < 4.5:
					_arrived()
				else:
					lead.start_errand(player, 1.9, str(_enter().get("move", "walk")))
			elif _t > TRAVEL_LIMIT:
				if not _called:
					Stories.unsee_street(event_id)  # you never saw them: it can still happen another time
				_leave()
		"here":
			if lead.state == "idle" and lead.global_position.distance_to(player.global_position) > 6.5:
				_follow(player)  # you walked on, and so do they, until they run out of patience
			if _t > PATIENCE:
				_leave()


## Somebody hostile who has noticed you. (A patrol that stands around unaware is not a fight: counting it
## kept the street silent for minutes.)
func in_fight() -> bool:
	for e in get_tree().get_nodes_in_group("enemy"):
		if e.hostile and not e.state in ["idle", "dead", "surrender"] \
				and (e as Node3D).global_position.distance_to(level.player.global_position) < 16.0:
			return true
	return false


func _enter() -> Dictionary:
	return Stories.street_event(event_id).get("enter", {})


# --- Coming -----------------------------------------------------------------------------------

func _start_next(player: Node3D) -> void:
	var spot := _hidden_start(player)
	if spot == Vector3.INF:
		_retry = 3.0  # nowhere to come from right here; try again a few steps further on
		return
	var id := Stories.next_street()
	if id == "":
		_retry = 30.0  # all used up, or being kept for the planets you haven't seen: stay quiet
		return
	event_id = id
	cast = level.spawn_street_cast(Stories.street_event(id), spot)
	_dress(cast)
	_come(player)


func _come(player: Node3D) -> void:
	phase = "coming"
	_t = 0.0
	_called = false
	for n in cast:
		n.set_meta("came_to_you", true)
	_follow(player)


## The lead heads for the player; the others for the lead's back, a step later.
func _follow(player: Node3D) -> void:
	var how := str(_enter().get("move", "walk"))
	for i in cast.size():
		if i == 0:
			cast[i].start_errand(player, 1.9, how)
		else:
			cast[i].start_errand(cast[0], 1.3 + 0.5 * i, "run" if how == "run" else "walk")


func _arrived() -> void:
	phase = "here"
	_t = 0.0
	var lead: Node = cast[0]
	lead.stand_by(str(_enter().get("pose", "plead")), PATIENCE + 6.0)
	if not _called:
		lead.say(str(_enter().get("line", "")), 3.0)
	Audio.play_sfx("blip", 0.1, -2.0)
	EventBus.story_event.emit("street_arrived", {"event": event_id})


## A walkable place the camera can't see, with a real way to the player, not too close and not too far.
func _hidden_start(player: Node3D) -> Vector3:
	var map: RID = level.get_world_3d().navigation_map
	var tries := 0
	for attempt in 60:
		var a := randf() * TAU
		var at := player.global_position * Vector3(1, 0, 1) + Vector3(cos(a), 0, sin(a)) * randf_range(FROM.x, FROM.y)
		if not level.builder.is_floor_at(at) or _on_screen(at) or not ViewLod.off_screen(at) and _near_edge(at):
			continue
		tries += 1
		if tries > 12:
			break
		var on := NavigationServer3D.map_get_closest_point(map, at)
		if ((on - at) * Vector3(1, 0, 1)).length() > 0.7:
			continue
		var path := NavigationServer3D.map_get_path(map, on, player.global_position, true)
		if path.size() < 2 or ((path[path.size() - 1] - player.global_position) * Vector3(1, 0, 1)).length() > 1.5:
			continue
		var way := 0.0
		for i in range(1, path.size()):
			way += path[i].distance_to(path[i - 1])
		if way <= LONGEST_WAY:
			return on * Vector3(1, 0, 1)
	return Vector3.INF


## The whole group must be out of the picture, not just the one in front.
func _near_edge(at: Vector3) -> bool:
	for off in [Vector3(1.6, 0, 0), Vector3(-1.6, 0, 0), Vector3(0, 0, 1.6), Vector3(0, 0, -1.6)]:
		if _on_screen(at + off):
			return true
	return false


func _on_screen(at: Vector3) -> bool:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	return cam.is_position_in_frustum(at + Vector3(0, 0.2, 0)) or cam.is_position_in_frustum(at + Vector3(0, 1.8, 0))


# --- Going -------------------------------------------------------------------------------------

func _on_story_event(kind: String, info: Dictionary) -> void:
	if kind == "street_done" and phase != "" and str(info.get("event", "")) == event_id:
		_leave()


func _leave() -> void:
	Stories.close_street(event_id)
	for n in cast:
		if is_instance_valid(n) and n.state != "dead":
			n.hold_errand(false)
			n.story_left("street:" + event_id)
			n.leave_stage(_way_out(n), "walk")
	_over()


func _over() -> void:
	phase = ""
	event_id = ""
	cast = []
	quiet = 0.0
	_next_at = randf_range(QUIET.x, QUIET.y)


## Somewhere far enough that they are out of the picture before they get there.
func _way_out(n: Node3D) -> Vector3:
	var best := n.global_position
	var best_d := 0.0
	for i in 10:
		var p: Vector3 = level.random_floor_position(0.0)
		var d := p.distance_to(level.player.global_position)
		if d > best_d:
			best_d = d
			best = p
		if d > 24.0:
			break
	return best


## Things they bring along.
func _dress(people: Array) -> void:
	if str(_enter().get("carry", "")) != "pod" or people.is_empty():
		return
	var b: LevelBuilder = level.builder
	var pod := Node3D.new()
	pod.name = "Pod"
	pod.position = Vector3(0.95, 0, 0.1)
	people[0].add_child(pod)
	b.add_mesh(pod, b.box(Vector3(0.9, 0.14, 0.7)), b.emissive(Color(0.3, 0.35, 0.4), 0.2), Vector3(0, 0.16, 0))
	b.add_mesh(pod, b.cylinder(0.34, 1.5, 10), b.emissive(Color(0.3, 0.9, 1.0), 0.9), Vector3(0, 0.98, 0), 0.0, false)
	b.add_mesh(pod, b.cylinder(0.4, 0.16, 10), b.emissive(Color(0.3, 0.35, 0.4), 0.2), Vector3(0, 1.78, 0))
