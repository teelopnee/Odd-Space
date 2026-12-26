extends SceneTree
## Five minutes of just walking (headless): stroll around one planet, never talk to anybody, finish fights
## within a few seconds, and count the street events that come to you. Exit code = failures.
##   godot --headless --fixed-fps 60 --path . --script res://tools/street_walk_test.gd [-- <planet index 0-4> <seed>]

const MINUTES := 5.0

var _step := 0
var _clock := 0.0
var _fails := 0
var _arrivals: Array = []   # [time, event id]
var _bad: Array = []
var _fight := 0.0
var _fights := 0
var _path := PackedVector3Array()
var _i := 0
var _think := 0.0
var _last_phase := ""
var _popped := 0
var _level: Node = null


func _process(delta: float) -> bool:
	Engine.time_scale = 1.0
	var g = root.get_node("Game")
	var args := OS.get_cmdline_user_args()
	match _step:
		0:
			root.size = Vector2i(1280, 800)  # headless opens a square 64x64 window: use the tablet's 16:10 picture
			var game_seed := int(args[1]) if args.size() > 1 else 4242
			seed(game_seed)
			g.settings["tips"] = "off"
			g.new_game("Stroller", {"class": "gig_worker"}, game_seed)
			g.flags["bookend_open_1"] = true
			root.get_node("EventBus").story_event.connect(_on_story)
			root.get_node("Router").params = {"planet_id": g.galaxy[int(args[0]) if args.size() > 0 else 0].id}
			change_scene_to_file("res://scenes/world/planet_surface.tscn")
			_step = 1
		1:
			_level = current_scene
			var p = get_first_node_in_group("player")
			if p != null and p.visible and not p.input_locked and _level.get("street") != null:
				_step = 2
		2:
			_clock += delta
			_close_popups()
			var p = get_first_node_in_group("player")
			p._iframes = 9999.0
			_fights_end(delta, p)
			_walk(delta, p)
			_watch(p)
			if _clock >= MINUTES * 60.0:
				_step = 3
		3:
			for a in ["move_left", "move_right", "move_up", "move_down"]:
				Input.action_release(a)
			var ids := _arrivals.map(func(a): return a[1])
			var uniq := {}
			for id in ids:
				uniq[id] = true
			print("%s: %d fights, %d popups closed, arrivals %s" % [_level.planet.environment, _fights, _popped, str(_arrivals)])
			_check(_arrivals.size() >= 3, "%d events came over in %d minutes" % [_arrivals.size(), int(MINUTES)])
			_check(uniq.size() == ids.size(), "no event twice")
			_check(_bad.is_empty(), "none started in sight, or arrived during a fight or a talk %s" % str(_bad))
			print("STREET WALK DONE - %d failures" % _fails)
			quit(_fails)
			return true
	return false


func _on_story(kind: String, info: Dictionary) -> void:
	if kind != "street_arrived":
		return
	_arrivals.append([roundi(_clock), info.event])
	var hud = get_first_node_in_group("hud")
	if _level.street.in_fight() or hud._dialogue_open or paused:
		_bad.append("%s arrived in a fight or a talk" % info.event)


func _watch(p: Node3D) -> void:
	var d = _level.street
	if d.phase == "coming" and _last_phase == "":  # came out of nowhere: nobody may see them appear
		var cam := root.get_viewport().get_camera_3d()
		for n in d.cast:
			if cam.is_position_in_frustum(n.global_position + Vector3(0, 1, 0)):
				_bad.append("%s appeared on screen" % d.event_id)
		var hud = get_first_node_in_group("hud")
		if _level.street.in_fight() or hud._dialogue_open:
			_bad.append("%s started in a fight or a talk" % d.event_id)
	_last_phase = d.phase


## A player who wins: whoever attacks is down after three seconds.
func _fights_end(delta: float, p: Node3D) -> void:
	var near: Array = get_nodes_in_group("enemy").filter(func(e): return e.hostile and not e.state in ["idle", "dead", "surrender"] and e.global_position.distance_to(p.global_position) < 16.0)
	if near.is_empty():
		_fight = 0.0
		return
	if _fight == 0.0:
		_fights += 1
	_fight += delta
	if _fight > 3.0:
		for e in near:
			e.queue_free()
		_fight = 0.0


func _walk(delta: float, p: Node3D) -> void:
	_think -= delta
	if _i >= _path.size() or _think <= 0.0:
		_think = 25.0
		var map: RID = p.get_world_3d().navigation_map
		_path = NavigationServer3D.map_get_path(map, p.global_position, _level.random_floor_position(0.0), true)
		_i = 1
	var dir := Vector3.ZERO
	while _i < _path.size():
		dir = (_path[_i] - p.global_position) * Vector3(1, 0, 1)
		if dir.length() > 0.5:
			break
		_i += 1
	dir = dir.normalized() * 0.6  # a stroll, not a sprint
	for a in [["move_left", -dir.x], ["move_right", dir.x], ["move_up", -dir.z], ["move_down", dir.z]]:
		if a[1] > 0.05:
			Input.action_press(a[0], a[1])
		else:
			Input.action_release(a[0])


func _close_popups() -> void:
	var hud = get_first_node_in_group("hud")
	if hud and hud._dialogue_open:
		_popped += 1
		hud._dialogue_cb = Callable()  # close it without choosing: this player talks to nobody
		hud._on_choice("")
	paused = false


func _check(cond: bool, what: String) -> void:
	print(("  PASS  " if cond else "  FAIL  ") + what)
	if not cond:
		_fails += 1
