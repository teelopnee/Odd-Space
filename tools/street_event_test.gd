extends SceneTree
## Every street event, start to finish (headless): its people come to the player, the scene is told from the
## player's side, a choice closes it, and they walk out of the picture. Also: nothing moves during a fight,
## nothing is met twice in a life, saves keep the unfinished one, and an old save still works.
## Exit code = failures.
##   godot --headless --fixed-fps 60 --path . --script res://tools/street_event_test.gd

var _step := 0
var _t := 0.0
var _limit := 0.0
var _fails := 0
var _ids: Array = []
var _n := 0
var _level: Node = null
var _dir: Node = null
var _told := ""
var _old_cast: Array = []
var _slow: Array = []
var _foe: Node3D = null
var _at := Vector3.ZERO


func _process(delta: float) -> bool:
	Engine.time_scale = 1.0
	_t += delta
	var g = root.get_node("Game")
	var stories = root.get_node("Stories")
	var hud = get_first_node_in_group("hud")
	var p = get_first_node_in_group("player")
	match _step:
		0:
			root.size = Vector2i(1280, 800)  # headless opens a square 64x64 window: use the tablet's 16:10 picture
			seed(5)
			g.settings["tips"] = "off"
			g.new_game("Local", {"class": "gig_worker"}, 5)
			g.flags["bookend_open_1"] = true
			_bookkeeping(g, stories)
			g.new_game("Local", {"class": "gig_worker"}, 5)
			g.flags["bookend_open_1"] = true
			root.get_node("EventBus").dialogue_requested.connect(func(_a, text, _c, _d): _told = text)
			root.get_node("Router").params = {"planet_id": g.galaxy[0].id}
			change_scene_to_file("res://scenes/world/planet_surface.tscn")
			_step = 1
		1:
			_level = current_scene
			if p == null or p.input_locked or not p.visible or _level.get("street") == null:
				return false
			_dir = _level.street
			_check(_dir.phase == "landing" and _dir.cast.size() >= 1, "an incident is going on at the landing")
			for n in _dir.cast:
				n.queue_free()
			_dir._over()
			for e in get_nodes_in_group("enemy"):
				e.queue_free()
			p._iframes = 99999.0
			for e in root.get_node("DataDB").stories.street:
				_ids.append(str(e.id))
			_step = 2
		2:  # next event
			if _n >= _ids.size():
				_step = 6
				return false
			_dir.quiet = 0.0
			var spot: Vector3 = _dir._hidden_start(p)
			if spot == Vector3.INF:
				if _t > _limit + 10.0:
					_check(false, "%s: nowhere to come from" % _ids[_n])
					_n += 1
				return false
			_dir.event_id = _ids[_n]
			_dir.cast = _level.spawn_street_cast(stories.street_event(_ids[_n]), spot)
			_dir._dress(_dir.cast)
			_dir._come(p)
			_limit = _t + 45.0
			_at = Vector3(_t, 0, 0)
			_step = 3
		3:  # wait until they are here, then talk
			if _dir.phase == "here":
				var lead = _dir.cast[0]
				var gap: float = lead.global_position.distance_to(p.global_position)
				if gap > 4.6:
					_check(false, "%s: stopped %.1f m away" % [_ids[_n], gap])
				_slow.append(snappedf(_t - _at.x, 0.1))
				_told = ""
				lead._on_talk(p)
				var ev: Dictionary = stories.street_event(_ids[_n])
				_check(_told == str(ev.enter.get("text", ev.text)), "%s: %d people, told from your side" % [_ids[_n], _dir.cast.size()])
				_old_cast = _dir.cast.duplicate()
				_step = 4
			elif _dir.phase == "" or _t > _limit:
				_check(false, "%s: never arrived" % _ids[_n])
				if _dir.phase != "":
					_dir._leave()
				_n += 1
				_step = 2
		4:  # the last choice is always the plainest one
			var ev: Dictionary = stories.street_event(_ids[_n])
			hud._dialogue_cb = Callable()
			hud._on_choice("")
			paused = false
			stories._on_street_choice(str(ev.choices[ev.choices.size() - 1].id), _old_cast[0], _ids[_n])
			hud._on_choice("")
			paused = false
			if _dir.phase != "":
				_check(false, "%s: still going after the choice" % _ids[_n])
			_limit = _t + 40.0
			_step = 5
		5:  # they leave the picture
			for e in get_nodes_in_group("enemy"):
				e.queue_free()
			_old_cast = _old_cast.filter(func(n): return is_instance_valid(n))
			if _old_cast.is_empty() or _t > _limit:
				_check(_old_cast.is_empty(), "%s: everybody left" % _ids[_n])
				_n += 1
				_step = 2
				_limit = _t
		6:  # a fight: whoever was on the way stands still, nothing new starts
			print("  seconds to reach the player: ", _slow)
			_dir._over()
			_foe = _level.spawn_enemy("pirate", p.global_position + Vector3(9, 0, 0), {"hostile": true})
			_foe.set_physics_process(false)
			_foe.state = "chase"
			_dir.quiet = 500.0
			_limit = _t + 3.0
			_step = 7
		7:
			if _t < _limit:
				return false
			_check(_dir.phase == "", "nothing starts during a fight")
			var spot: Vector3 = _dir._hidden_start(p)
			_dir.event_id = _ids[0]
			_dir.cast = _level.spawn_street_cast(stories.street_event(_ids[0]), spot)
			_dir._come(p)
			_limit = _t + 0.2
			_step = 8
		8:
			if _t < _limit:
				return false
			_at = _dir.cast[0].global_position
			_limit = _t + 3.0
			_step = 9
		9:
			if _t < _limit:
				return false
			_check(_dir.cast[0].global_position.distance_to(_at) < 0.2, "they wait while you fight")
			_foe.queue_free()
			_limit = _t + 3.0
			_step = 10
		10:
			if _t < _limit:
				return false
			_check(_dir.phase == "here" or _dir.cast[0].global_position.distance_to(_at) > 1.0, "and come on afterwards")
			print("STREET EVENTS DONE - %d failures" % _fails)
			quit(_fails)
			return true
	return false


func _bookkeeping(g, stories) -> void:
	# A whole life: land everywhere, meet everything there is to meet, come back.
	var met: Array = []
	var per_planet: Array = []
	for round_no in 2:
		for pl in g.galaxy:
			g.location_id = pl.id
			pl["visited"] = true
			stories.begin_visit(pl.id)
			var here: Array = [] if round_no == 1 else stories._visit.events.duplicate()
			for i in 10:
				var id: String = stories.next_street()
				if id != "":
					here.append(id)
			met.append_array(here)
			if round_no == 0:
				per_planet.append(here.size())
	var uniq := {}
	for id in met:
		uniq[id] = true
	_check(uniq.size() == met.size() and met.size() == stories.unused_street().size() + 16, "one life meets all 16 events once %s" % str(per_planet))
	_check(per_planet.min() >= 3, "every planet gets at least 3, the last one too")
	_check(stories.next_street() == "", "then the street stays quiet")
	# Save and load: the unfinished incident is still the same one.
	g.new_game("Local", {"class": "gig_worker"}, 6)
	var pid: String = g.galaxy[0].id
	g.location_id = pid
	stories.begin_visit(pid)
	var first: Array = stories._visit.events.duplicate()
	var left: int = stories.unused_street().size()
	var save: Dictionary = JSON.parse_string(JSON.stringify(stories.to_save()))
	stories.reset()
	stories.from_save(save)
	stories.begin_visit(pid)
	_check(stories._visit.events == first and stories.unused_street().size() == left, "loading a save doesn't use up another event")
	# A save from before this version knows only street_done.
	stories.reset()
	stories.from_save({"local": {}, "street_done": {pid: ["mugging", "race"]}})
	_check(stories.unused_street().size() == 14 and not stories.unused_street().has("race"), "an old save keeps what it had done")


func _check(cond: bool, what: String) -> void:
	print(("  PASS  " if cond else "  FAIL  ") + what)
	if not cond:
		_fails += 1
