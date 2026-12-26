extends SceneTree
## The first picture after landing (headless): with the real camera, once you have control, there must be at
## least 3 people and 1 street event in it - on screen, not behind a wall or a prop, not under the status panel.
## Checks 5 biomes x a few seeds. Exit code = failures.
##   godot --headless --fixed-fps 60 --path . --resolution 1280x800 --script res://tools/landing_view_test.gd [-- <biome id|all> <seeds> --why]

const BIOMES := ["neon_sprawl", "toxic_swamp", "ad_desert", "rust_canyon", "crystal_moon"]

var _queue: Array = []
var _step := 0
var _fails := 0
var _t := 0.0
var _until := 0.0
var _now: Array = []
var _shot := 0


func _process(delta: float) -> bool:
	Engine.time_scale = 1.0
	_t += delta
	if _t < _until:
		return false
	var g = root.get_node("Game")
	match _step:
		0:
			root.size = Vector2i(1280, 800)  # headless opens a square 64x64 window: use the tablet's 16:10 picture
			var args := OS.get_cmdline_user_args()
			var seeds := int(args[1]) if args.size() > 1 else 6
			for b in BIOMES:
				if args.is_empty() or args[0] == "all" or args[0] == b:
					for s in seeds:
						_queue.append([b, 500 + s * 137])
			_step = 1
		1:
			if _queue.is_empty():
				print("LANDING VIEW DONE - %d failures" % _fails)
				quit(_fails)
				return true
			_now = _queue.pop_front()
			seed(_now[1])
			g.settings["tips"] = "off"
			g.new_game("Viewer", {"class": "gig_worker"}, _now[1])
			g.flags["bookend_open_1"] = true
			var planet: Dictionary = g.galaxy[0]
			planet.merge({"seed": _now[1], "environment": _now[0]}, true)
			root.get_node("Router").params = {"planet_id": planet.id}
			change_scene_to_file("res://scenes/world/planet_surface.tscn")
			_shot = 0
			_step = 2
		2:
			var player = get_first_node_in_group("player")
			paused = false
			if player == null or not player.visible or player.input_locked:
				return false
			_step = 3
			_until = _t + 0.5  # the last bit of the camera move
		3:
			var people := 0
			var event := false
			for n in get_nodes_in_group("npc"):
				if not _seen(n):
					continue
				if n.story_id.begins_with("street:"):
					event = event or (n.has_node("QuestMarker") and _marker_shows(n))
				else:
					people += 1
			var ok: bool = people >= 3 and event
			if not ok:
				_fails += 1
			print("  %s  %s seed %d, %s: %d people%s" % ["PASS" if ok else "FAIL", _now[0], _now[1],
				["as you get control", "3 s later"][_shot], people, ", event in view" if event else ", NO EVENT"])
			if not ok and "--why" in OS.get_cmdline_user_args():
				for n in get_nodes_in_group("npc"):
					var d: Vector3 = n.global_position - get_first_node_in_group("player").global_position
					if d.length() < 13.0 and d.z < 5.0:
						print("       ", n.role, " ", n.state, " ", n.activity, " ", d.snapped(Vector3.ONE * 0.1))
						_seen(n)
						print("         -> ", _why)
			_shot += 1
			_until = _t + 2.5
			if _shot == 2:
				_step = 1
	return false


## The "!" over the event is in the picture too, not off the top or under the status panel.
func _marker_shows(n: Node3D) -> bool:
	var s := root.get_viewport().get_camera_3d().unproject_position(n.global_position + Vector3(0, 2.9, 0))
	return s.x > 0.0 and s.y > 0.0 and s.x < root.get_visible_rect().size.x \
		and not get_first_node_in_group("hud")._status_panel.get_global_rect().has_point(s)


var _why := ""


func _seen(n: Node3D) -> bool:
	_why = "seen"
	var cam := root.get_viewport().get_camera_3d()
	var size := root.get_viewport().get_visible_rect().size
	var panel = get_first_node_in_group("hud")._status_panel
	for h in [0.5, 1.5]:
		var p := n.global_position + Vector3(0, h, 0)
		if cam.is_position_behind(p):
			_why = "behind the camera"
			return false
		var s := cam.unproject_position(p)
		if s.x < 0.0 or s.y < 0.0 or s.x > size.x or s.y > size.y or panel.get_global_rect().has_point(s):
			_why = "outside the picture or under the panel %s" % s
			return false
		var ray := PhysicsRayQueryParameters3D.create(cam.global_position, p, 1)
		var hit := cam.get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty():
			_why = "behind %s" % str(hit.collider.name)
			return false
	return true
