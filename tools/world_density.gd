extends SceneTree
## How empty does the world feel? Three numbers with the owner's pass marks:
##   no_use   <= 20 %  props you can neither press nor shoot
##   nothing  <=  5 %  walkable ground with nothing to do within REACH metres (no prop, door, person or foe)
##   repeats  ==  0    biomes + crises + anomalies + street events that come up twice in one life
##   godot --headless --path . --script res://tools/world_density.gd [-- <planets per biome>]
## Exit code = marks missed.
##
## STAND-IN: the owner's own tools/density_test.gd never reached the repository. The names and the pass
## marks above are the owner's; HOW each one is counted is this file's reading of them, so the numbers
## don't have to match the 60 % / 28 % / 3.4 quoted for the original. Never tune the marks, REACH or
## DECOR to make a change pass.

const MARK_NO_USE := 0.20
const MARK_NOTHING := 0.05
const REACH := 6.0  ## metres; picked before any change because main (c174129) then reads 30 %, the closest to the owner's 28 %
const UNIVERSES := 40
const STREET_PER_STAY := 6  ## street events asked for per planet: more than a long visit gets through
## Every free-standing prop in the LevelBuilder legend, lamps included. Buildings, water and cliffs are terrain.
const DECOR := "=SXAYLhjqgwivrcuptnzoVTmk"
const BLOCKED := "# bO~^"
const BIOMES := ["neon_sprawl", "toxic_swamp", "ad_desert", "rust_canyon", "crystal_moon"]
const OWNERS := ["paragon", "halcyon", "gristle", "oxy", "lumen", ""]
const CRISES := ["ad_overload", "paste_recall", "air_bubble", "debt_strike", "compliance_week"]

var _per_biome := 4
var _jobs: Array = []
var _job: Array = []
var _rows := {}
var _wait := 0
var _step := 0


func _process(_delta: float) -> bool:
	if _wait > 0:
		_wait -= 1
		return false
	match _step:
		0:
			var args := OS.get_cmdline_user_args()
			if not args.is_empty():
				_per_biome = maxi(1, int(args[0]))
			for b in BIOMES.size():
				for i in _per_biome:
					_jobs.append([BIOMES[b], 900 + b * 101 + i * 37, OWNERS[(b + i) % OWNERS.size()], CRISES[(b + i) % CRISES.size()]])
			_step = 1
		1:
			if _jobs.is_empty():
				_step = 3
				return false
			_job = _jobs.pop_front()
			_enter(_job)
			_step = 2
			_wait = 12
		2:
			paused = false
			if not _rows.has(_job[0]):
				_rows[_job[0]] = []
			_rows[_job[0]].append(_measure(current_scene))
			_step = 1
		3:
			quit(_report())
			return true
	return false


func _enter(job: Array) -> void:
	var g = root.get_node("Game")
	seed(int(job[1]))
	g.new_game("Density", {"class": "gig_worker", "background": "cryo_debtor", "motivation": "burn_consortium", "secret": "kleptomaniac"}, 4242)
	g.flags["bookend_open_1"] = true
	g.settings["graphics"] = "high"
	var planet: Dictionary = g.galaxy[0]
	planet.merge({"seed": job[1], "environment": job[0], "controller": job[2], "crisis": job[3], "anomaly": "polite_bugs"}, true)
	root.get_node("Router").params = {"planet_id": planet.id}
	change_scene_to_file("res://scenes/world/planet_surface.tscn")


## One planet: {props, unused, ground, empty, kinds, by_kind, unused_kind}.
func _measure(level: Node) -> Dictionary:
	var builder = level.builder
	var world: Node = level.nav_region
	var used := {}      # prop cell -> true
	var points: Array[Vector2] = []
	var kinds := {}
	for n in level.find_children("*", "Area3D", true, false):
		if not n.has_method("interact") or not n.enabled:
			continue
		points.append(Vector2(n.global_position.x, n.global_position.z))
		var top: Node = n
		while top.get_parent() != null and top.get_parent() != world:
			top = top.get_parent()
		if top.get_parent() == world:
			used[_cell(top.global_position)] = true
		if n.get("prop") != null:
			kinds[str(n.prop)] = true
	for n in get_nodes_in_group("damageable"):
		if n.is_in_group("player"):
			continue
		points.append(Vector2(n.global_position.x, n.global_position.z))
		if n.get_parent() == world:
			used[_cell(n.global_position)] = true
	var out := {"props": 0, "unused": 0, "ground": 0, "empty": 0, "kinds": kinds.size(), "by_kind": {}, "unused_kind": {}}
	for z in builder.height:
		for x in builder.width:
			var c: String = builder.cell(x, z)
			if not DECOR.contains(c):
				continue
			out.props += 1
			out.by_kind[c] = int(out.by_kind.get(c, 0)) + 1
			if not used.has(Vector2i(x, z)):
				out.unused += 1
				out.unused_kind[c] = int(out.unused_kind.get(c, 0)) + 1
	for p in _ground(builder, _cell(level.get_spawn_position())):
		var at := Vector2(p.x * 2.0 + 1.0, p.y * 2.0 + 1.0)
		out.ground += 1
		var near := false
		for q in points:
			if at.distance_squared_to(q) <= REACH * REACH:
				near = true
				break
		if not near:
			out.empty += 1
	return out


func _cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / 2.0), floori(p.z / 2.0))


## Cells you can walk to from the landing pad.
func _ground(builder, from: Vector2i) -> Array:
	var seen := {from: true}
	var stack: Array = [from]
	while not stack.is_empty():
		var p: Vector2i = stack.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var q: Vector2i = p + d
			if not seen.has(q) and not BLOCKED.contains(builder.cell(q.x, q.y)):
				seen[q] = true
				stack.append(q)
	return seen.keys()


## Average repeats per life: {biome, crisis, anomaly, street}.
func _repeats() -> Dictionary:
	var g = root.get_node("Game")
	var stories = root.get_node("Stories")
	var out := {"biome": 0.0, "crisis": 0.0, "anomaly": 0.0, "street": 0.0}
	for u in UNIVERSES:
		g.new_game("Density", {"class": "gig_worker"}, u * 7919 + 1)
		var pairs := [["biome", "environment"], ["crisis", "crisis"], ["anomaly", "anomaly"]]
		for pair in pairs:
			var ids: Array = g.galaxy.map(func(p): return p[pair[1]])
			out[pair[0]] += _twice(ids)
		var met := []
		for p in g.galaxy:
			g.location_id = p.id
			stories.begin_visit(p.id)
			met.append_array(stories._visit.events)
			if stories.has_method("next_street"):
				for i in STREET_PER_STAY:
					var id := str(stories.next_street())
					if id != "":
						met.append(id)
		out.street += _twice(met)
	for k in out:
		out[k] /= UNIVERSES
	return out


func _twice(ids: Array) -> int:
	var seen := {}
	for id in ids:
		seen[id] = true
	return ids.size() - seen.size()


func _report() -> int:
	print("\n%-14s %7s %7s %8s %6s %7s   %s" % ["biome", "ground", "props", "no_use", "nothing", "kinds", "props without a use"])
	var all := {"props": 0, "unused": 0, "ground": 0, "empty": 0}
	var worst_use := 0.0
	var worst_nothing := 0.0
	for b in _rows:
		var t := {"props": 0, "unused": 0, "ground": 0, "empty": 0}
		var fewest := 99
		var idle := {}
		for r in _rows[b]:
			for k in t:
				t[k] += r[k]
				all[k] += r[k]
			fewest = mini(fewest, r.kinds)
			for c in r.unused_kind:
				idle[c] = int(idle.get(c, 0)) + int(r.unused_kind[c])
		var n: float = _rows[b].size()
		var use: float = float(t.unused) / maxf(1.0, t.props)
		var nothing: float = float(t.empty) / maxf(1.0, t.ground)
		worst_use = maxf(worst_use, use)
		worst_nothing = maxf(worst_nothing, nothing)
		var parts := []
		for c in idle:
			parts.append("%s x%.1f" % [c, idle[c] / n])
		print("%-14s %7.0f %7.0f %7.1f%% %6.1f%% %7d   %s" % [b, t.ground / n, t.props / n, use * 100.0, nothing * 100.0, fewest, ", ".join(PackedStringArray(parts))])
	var rep := _repeats()
	var no_use: float = float(all.unused) / maxf(1.0, all.props)
	var none: float = float(all.empty) / maxf(1.0, all.ground)
	var repeats: float = rep.biome + rep.crisis + rep.anomaly + rep.street
	print("(kinds = fewest different searchable props on one planet of that biome)")
	print("repeats per life: biome %.2f, crisis %.2f, anomaly %.2f, street events %.2f\n" % [rep.biome, rep.crisis, rep.anomaly, rep.street])
	var fails := 0
	fails += _mark("no_use", no_use * 100.0, MARK_NO_USE * 100.0, "%", "worst biome %.1f%%" % (worst_use * 100.0))
	fails += _mark("nothing", none * 100.0, MARK_NOTHING * 100.0, "%", "worst biome %.1f%%" % (worst_nothing * 100.0))
	fails += _mark("repeats", repeats, 0.0, "", "")
	print("\nWORLD DENSITY DONE - %d marks missed (stand-in for density_test.gd)" % fails)
	return fails


func _mark(what: String, value: float, limit: float, unit: String, note: String) -> int:
	var ok := value <= limit + 0.0001
	print("  %s  %-8s %.1f%s (mark: at most %.0f%s)%s" % ["PASS" if ok else "FAIL", what, value, unit, limit, unit, "  " + note if note != "" else ""])
	return 0 if ok else 1
