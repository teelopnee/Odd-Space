extends SceneTree
## Searchable props (headless): every biome has at least 6 kinds, every prop answers within a second without
## a dialogue window, all five sorts of result turn up, nothing kills you, no text repeats in one life, and
## searched props look used and stay used after leaving and coming back. Exit code = failures.
##   godot --headless --fixed-fps 60 --path . --script res://tools/scavenge_test.gd

var _step := 0
var _wait := 0
var _fails := 0
var _planet := 0
var _todo: Array = []
var _now: Node = null
var _waited := 0
var _text := ""
var _dialogues := 0
var _texts := {}
var _repeats: Array = []
var _slowest := 0
var _sorts := {}
var _low_hp := 9999.0
var _before := {}
var _unreachable := 0
var _presses := 0


func _process(_d: float) -> bool:
	Engine.time_scale = 1.0  # hit-pauses last real time, which --fixed-fps turns into hundreds of frames
	if _wait > 0:
		_wait -= 1
		return false
	var g = root.get_node("Game")
	match _step:
		0:
			g.new_game("Scavenger", {"class": "gig_worker"}, 4242)
			g.flags["bookend_open_1"] = true
			g.settings["tips"] = "off"
			var bus = root.get_node("EventBus")
			bus.toast.connect(func(t, _c): _text = str(t) if _text == "" else _text)
			bus.dialogue_requested.connect(func(_a, _b, _c, _d2): _dialogues += 1 if _now != null else 0)
			_go(g.galaxy[0].id)
			_step = 1
		1:
			if not _nav_ready():
				_wait = 5
				return false
			_begin_planet()
			_step = 2
		2:
			_search_next()
		3:
			_planet += 1
			if _planet < g.galaxy.size():
				_go(g.galaxy[_planet].id)
				_step = 1
			else:
				_check(_sorts.size() == 5, "all five sorts of result turned up: %s" % str(_sorts))
				_check(_repeats.is_empty(), "no result text came twice in one life %s" % str(_repeats.slice(0, 3)))
				_check(_slowest <= 60, "every prop answered within a second (slowest %d frames)" % _slowest)
				_check(_dialogues == 0, "searching opened no dialogue window (%d)" % _dialogues)
				_check(_low_hp > 0.0, "traps never kill (lowest %.0f HP)" % _low_hp)
				_check(_unreachable == 0, "every prop can be reached on foot (%d can't)" % _unreachable)
				# Through a real save file and back.
				_check(g.save_game(3) and g.load_game(3), "saved and loaded")
				_go(g.galaxy[0].id)
				_step = 4
		4:
			var again := get_nodes_in_group("searchable")
			var dark := again.filter(func(s): return s.searched and not s.enabled)
			_check(dark.size() == again.size() and again.size() == _before[g.galaxy[0].id],
				"after save, load and return all %d searched props are still used" % again.size())
			var looks := 0
			for s in again:
				if s.prop == "hologram" or s.prop == "ad" or _has_overlay(s):
					looks += 1
			_check(looks == again.size(), "and they look it (%d of %d)" % [looks, again.size()])
			print("SCAVENGE TEST DONE - %d failures" % _fails)
			quit(_fails)
	return false


func _go(id: String) -> void:
	root.get_node("Router").params = {"planet_id": id}
	change_scene_to_file("res://scenes/world/planet_surface.tscn")
	_wait = 30


## The navmesh bakes on a thread: ready when the spawn point is on it.
func _nav_ready() -> bool:
	paused = false  # a story popup pauses the tree, and the finished bake is only picked up while it runs
	var start: Vector3 = current_scene.get_spawn_position()
	var on := NavigationServer3D.map_get_closest_point(current_scene.get_world_3d().navigation_map, start)
	return Vector2(on.x - start.x, on.z - start.z).length() < 1.0


func _begin_planet() -> void:
	paused = false
	for e in get_nodes_in_group("enemy"):
		e.set_physics_process(false)
	var p = get_first_node_in_group("player")
	p.set_physics_process(false)
	_todo = get_nodes_in_group("searchable")
	_before[current_scene.planet.id] = _todo.size()
	var kinds := {}
	for s in _todo:
		kinds[s.prop] = int(kinds.get(s.prop, 0)) + 1
	_check(kinds.size() >= 6, "%s: %d kinds on %d props %s" % [current_scene.planet.environment, kinds.size(), _todo.size(), str(kinds)])
	_todo.shuffle()
	_now = null


func _search_next() -> void:
	var g = root.get_node("Game")
	if paused:  # the air bill's own popup, on its own timer: close it, it isn't part of searching
		var hud = get_first_node_in_group("hud")
		hud._on_choice("")
		paused = false
	if _now != null:
		_waited += 1
		_low_hp = minf(_low_hp, g.hp)
		if _text == "" and _waited < 61:
			return
		if _waited > 40:
			print("    slow: %s at %s" % [_now.prop, _now.key])
		_slowest = maxi(_slowest, _waited)
		for e in get_nodes_in_group("enemy"):
			e.set_physics_process(false)  # what crawls out is a fair fight, not a trap: keep it out of the HP check
		_now = null
	while not _todo.is_empty() and (not is_instance_valid(_todo[0]) or _todo[0].searched):
		_todo.pop_front()
	if _todo.is_empty():
		_step = 3
		return
	_now = _todo.pop_front()
	var p = get_first_node_in_group("player")
	var spot := _stand_next_to(_now)
	if spot == Vector3.INF:
		_unreachable += 1
		print("    unreachable: %s at %s" % [_now.prop, _now.key])
	else:
		p.global_position = spot
	g.hp = [100.0, 12.0, 5.0][_presses % 3]
	_presses += 1
	_text = ""
	_waited = 0
	var kind: Dictionary = root.get_node("DataDB").scavenge.kinds[_now.prop]
	var bag: Array = g.flags.get("scavenge_used", {}).get("cache" if _now.cache else _now.prop, []).duplicate()
	var list: Array = root.get_node("DataDB").scavenge.cache if _now.cache else kind.finds
	var key: String = "cache" if _now.cache else _now.prop
	_now.interact(p)
	var after: Array = g.flags["scavenge_used"][key]
	if after.size() > bag.size():
		var find: Dictionary = list[int(after.back())]
		var id: String = key + str(after.back())
		if _texts.has(id):
			_repeats.append(find.t)
		_texts[id] = true
		for s in [["loot", ["item", "cr"]], ["clue", ["clue"]], ["trap", ["hurt", "alarm"]], ["animal", ["animal", "grub"]], ["person", ["who"]]]:
			for e in s[1]:
				if find.has(e):
					_sorts[s[0]] = int(_sorts.get(s[0], 0)) + 1
	else:
		_text = "plain"  # used-up kinds give loot without a line


## A walkable place within the player's reach of the prop (their reach is 1 m plus the prop's own radius).
func _stand_next_to(s: Node3D) -> Vector3:
	var map: RID = s.get_world_3d().navigation_map
	var start: Vector3 = current_scene.get_spawn_position()
	for ring in [0.8, 1.0]:
		for i in 12:
			var at: Vector3 = s.global_position * Vector3(1, 0, 1) + Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 12.0) * ring * (1.0 + s.radius)
			var on := NavigationServer3D.map_get_closest_point(map, at)
			if Vector2(on.x - s.global_position.x, on.z - s.global_position.z).length() > 0.98 * (1.0 + s.radius):
				continue
			var path := NavigationServer3D.map_get_path(map, start, on, true)
			if not path.is_empty() and path[path.size() - 1].distance_to(on) < 0.6:
				return on * Vector3(1, 0, 1)
	return Vector3.INF


func _has_overlay(s: Node) -> bool:
	for p in s.parts:
		if p is MeshInstance3D and p.material_overlay != null:
			return true
		for c in p.get_children():
			if c is MeshInstance3D and c.material_overlay != null:
				return true
	return false


func _check(cond: bool, what: String) -> void:
	print(("  PASS  " if cond else "  FAIL  ") + what)
	if not cond:
		_fails += 1
