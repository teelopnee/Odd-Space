extends SceneTree
## Before/after pictures: the same 5 hand-fixed planets (one per biome), the same frames after touchdown,
## the same camera. Run it on two versions of the game and compare file by file.
##   xvfb-run ... godot --path . --script res://tools/compare_shots.gd -- <out_dir> [--biome=<env id>]
## <biome>_landing.png = the first view once you have control; <biome>_later.png = the same spot 6 s on.

const PLANETS := [
	["neon_sprawl", 1101, "ad_overload", "polite_bugs", "lumen"],
	["toxic_swamp", 1202, "paste_recall", "polite_bugs", "gristle"],
	["ad_desert", 1303, "air_bubble", "gravity_hiccups", "oxy"],
	["rust_canyon", 1404, "debt_strike", "time_stutter", "halcyon"],
	["crystal_moon", 1505, "compliance_week", "gravity_hiccups", "paragon"],
]

var _out := "user://compare"
var _queue: Array = []
var _env := ""
var _step := 0
var _until := 0.0
var _clock := 0.0


func _process(delta: float) -> bool:
	_clock += delta
	# Only the last second before a picture is drawn: software rendering takes seconds per frame.
	_draw(_step >= 3 and _until - _clock < 1.0)
	if _clock < _until:
		return false
	match _step:
		0:
			var only := ""
			for a in OS.get_cmdline_user_args():
				if str(a).begins_with("--biome="):
					only = str(a).substr(8)
				elif not str(a).begins_with("--"):
					_out = str(a)
			DirAccess.make_dir_recursive_absolute(_out)
			for p in PLANETS:
				if only == "" or p[0] == only:
					_queue.append(p)
			_step = 1
		1:
			if _queue.is_empty():
				quit(0)
				return true
			_load(_queue.pop_front())
			_step = 2
		2:
			var player = get_first_node_in_group("player")
			_close()
			if player == null or not player.visible or player.input_locked:
				return false
			_step = 3
			_until = _clock + 3.0
		3:
			_close()
			_shot("landing")
			_step = 4
			_until = _clock + 6.0
		4:
			_close()
			_shot("later")
			_step = 1
	return false


func _draw(on: bool) -> void:
	RenderingServer.viewport_set_update_mode(root.get_viewport_rid(),
		RenderingServer.VIEWPORT_UPDATE_ALWAYS if on else RenderingServer.VIEWPORT_UPDATE_DISABLED)


func _load(p: Array) -> void:
	var g = root.get_node("Game")
	seed(p[1])
	g.settings["tips"] = "off"
	g.new_game("Rex Vantablack", {"class": "gig_worker", "background": "cryo_debtor", "motivation": "burn_consortium", "secret": "kleptomaniac"}, 4242)
	g.flags["bookend_open_1"] = true
	var planet: Dictionary = g.galaxy[0]
	planet.merge({"seed": p[1], "environment": p[0], "crisis": p[2], "anomaly": p[3], "controller": p[4]}, true)
	_env = p[0]
	root.get_node("Router").params = {"planet_id": planet.id}
	change_scene_to_file("res://scenes/world/planet_surface.tscn")


func _close() -> void:
	var hud = get_first_node_in_group("hud")
	for i in 6:
		if hud and hud._dialogue_open:
			hud._on_choice("")
	paused = false


func _shot(what: String) -> void:
	var img := root.get_texture().get_image()
	if img == null:
		print("(headless, no image)")
		return
	img.save_png("%s/%s_%s.png" % [_out, _env, what])
	print("saved %s_%s" % [_env, what])
