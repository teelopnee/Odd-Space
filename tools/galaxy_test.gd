extends SceneTree
## Universe rules: GALAXY_SIZE worlds, no biome / crisis / anomaly twice in one universe, the same seed
## gives the same universe, the saga fits, and saves from the 7-world days still load and play.
##   godot --headless --path . --script res://tools/galaxy_test.gd        (exit code = failures)

const UNIVERSES := 400
const OLD_SAVE := "res://tools/fixtures/save_7_planets.json"

var _step := 0
var _wait := 0
var _fails := 0
var _old_planet := ""


func _ok(cond: bool, what: String) -> void:
	print("  %s  %s" % ["PASS" if cond else "FAIL", what])
	if not cond:
		_fails += 1


func _process(_delta: float) -> bool:
	if _wait > 0:
		_wait -= 1
		return false
	match _step:
		0:
			_universes()
			_saga()
			_load_old_save()
			_step = 1
			_wait = 150
		1:
			var game = root.get_node("Game")
			_ok(current_scene != null and str(current_scene.get("planet").get("id", "")) == _old_planet,
				"the old save lands on its 7th world (%s)" % _old_planet)
			_ok(game.save_game(3) and game.load_game(3) and game.galaxy.size() == 7, "and saves + loads again with all 7 worlds")
			print("GALAXY TEST DONE - %d failures" % _fails)
			quit(_fails)
	return false


func _universes() -> void:
	var gen: Script = load("res://src/core/planet_generator.gd")
	var size: int = gen.get_script_constant_map()["GALAXY_SIZE"]
	var repeats := 0
	var wrong_size := 0
	var unstable := 0
	for u in UNIVERSES:
		var g: Array = gen.call("generate_galaxy", u * 7919 + 1, size)
		if g.size() != size:
			wrong_size += 1
		if str(g) != str(gen.call("generate_galaxy", u * 7919 + 1, size)):
			unstable += 1
		for key in ["environment", "crisis", "anomaly", "id", "name"]:
			var seen := {}
			for p in g:
				seen[p[key]] = true
			repeats += g.size() - seen.size()
	_ok(size == 5 and wrong_size == 0, "%d universes of %d worlds" % [UNIVERSES, size])
	_ok(repeats == 0, "no biome, crisis, anomaly, id or name twice in a universe (%d repeats)" % repeats)
	_ok(unstable == 0, "same seed, same universe")


func _saga() -> void:
	var game = root.get_node("Game")
	var saga = root.get_node("Saga")
	var bad := 0
	var fewest := 99
	for u in 60:
		game.new_game("Galaxy", {"class": "gig_worker"}, u * 31 + 5)
		var ids: Array = game.galaxy.map(func(p): return p.id)
		var used := {}
		for b in saga.beats:
			if not ids.has(b.planet):
				bad += 1
			used[b.planet] = true
		fewest = mini(fewest, used.size())
	_ok(bad == 0, "every story beat is on a world that exists")
	_ok(fewest == game.galaxy.size(), "the story tours all %d worlds" % fewest)
	for motive in ["find_sibling", "find_love"]:
		var need := int(saga.data().get("early", {}).get(motive, {}).get("when", {}).get("min_visited", 0))
		_ok(need > 0 and need < game.galaxy.size(), "early ending %s needs %d of %d worlds" % [motive, need, game.galaxy.size()])


func _load_old_save() -> void:
	var game = root.get_node("Game")
	DirAccess.make_dir_recursive_absolute(game.SAVE_DIR)
	var f := FileAccess.open(game.save_path(3), FileAccess.WRITE)
	f.store_string(FileAccess.get_file_as_string(OLD_SAVE))
	f.close()
	_ok(game.load_game(3) and game.galaxy.size() == 7, "a save from the 7-world version loads with its 7 worlds")
	_ok(not root.get_node("Saga").current().is_empty(), "its story is still running")
	_old_planet = str(game.galaxy[6].id)
	root.get_node("Router").params = {"planet_id": _old_planet}
	change_scene_to_file("res://scenes/world/planet_surface.tscn")
