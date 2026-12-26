class_name Searchable
extends Interactable
## A street prop you can search: one press, a result within a second, never a dialogue window.
## What can happen is data (data/scavenge.json): loot, a clue that marks another prop, a trap, an animal,
## or somebody who saw you. Every find is used once per life; after that the prop gives plain loot.
## Searched props look used (dark, tilted, lid off...) and stay that way in the save:
##   Game.flags["searched_<planet>"] = {"x,z": true}   Game.flags["caches_<planet>"] = {"x,z": true}
## LevelBuilder puts one on every prop of a known map letter (see kinds.<id>.char).

const RESULT_DELAY := 0.3
const CLUE_COLOR := Color(0.35, 1.0, 0.85)

var prop := ""             ## key in scavenge.json "kinds"
var key := ""              ## "x,z" map tile, the prop's name in the save
var owner_faction := ""
var parts: Array[Node] = []  ## what the builder made for this tile (the first one is the prop itself)
var searched := false
var cache := false         ## a clue points here: better loot

static var _used_mat: StandardMaterial3D


static func data() -> Dictionary:
	return DataDB.scavenge


## Map letter -> kind id.
static func by_char() -> Dictionary:
	var out := {}
	var kinds: Dictionary = data().get("kinds", {})
	for id in kinds:
		out[str(kinds[id].get("char", ""))] = id
	return out


func setup(p_prop: String, p_key: String, p_parts: Array[Node], p_owner: String) -> void:
	prop = p_prop
	key = p_key
	parts = p_parts
	owner_faction = p_owner
	bias = 1.2  # people, shops and services win when both are in reach
	radius = float(_def().get("r", 1.0))
	prompt = str(_def().get("prompt", "Search"))


func _ready() -> void:
	searched = _memory("searched").has(key)
	if searched:
		enabled = false
	super._ready()
	add_to_group("searchable")
	if searched:
		_look_used(false)
	elif _memory("caches").has(key):
		mark_cache.call_deferred()


func _def() -> Dictionary:
	return data().get("kinds", {}).get(prop, {})


## This planet's list in the save ("searched" / "caches"), made on demand.
static func _memory(what: String) -> Dictionary:
	var id := "%s_%s" % [what, Game.location_id]
	if not Game.flags.has(id):
		Game.flags[id] = {}
	return Game.flags[id]


func _on_interact(player: Node) -> void:
	if searched or not player is Node3D:
		return
	searched = true
	enabled = false
	_memory("searched")[key] = true
	_memory("caches").erase(key)
	var find := _pick(player as Node3D)
	Audio.play_sfx(str(_def().get("sfx", "roll")), 0.12, -3.0)
	FX.dust(get_parent(), global_position * Vector3(1, 0, 1), 0.8)
	_shake()
	var tw := create_tween()
	tw.tween_interval(RESULT_DELAY)
	tw.tween_callback(_result.bind(find, player))


# --- What happens ---------------------------------------------------------------------------

## The next unused find of this kind that can happen here and now; plain loot when they are all used.
func _pick(player: Node3D) -> Dictionary:
	var list: Array = data().get("cache", []) if cache else _def().get("finds", [])
	if not Game.flags.has("scavenge_used"):
		Game.flags["scavenge_used"] = {}
	var used: Dictionary = Game.flags["scavenge_used"]
	var id := "cache" if cache else prop
	var mine: Array = used.get(id, [])
	used[id] = mine
	var order := range(list.size())
	order.shuffle()
	for i in order:
		if not mine.has(str(i)) and _possible(list[i], player):
			mine.append(str(i))
			return list[i]
	if cache:  # more marked spots than stories to tell about them: still worth the walk
		return {"cr": [30, 50], "item": [["medkit", "spare_battery", "data_shard"][randi() % 3], 1]}
	var roll := randf()
	var plain: Array = data().get("plain", {}).get("loot" if roll < 0.7 else ("animal" if roll < 0.88 else "trap"), [])
	return plain[randi() % plain.size()] if not plain.is_empty() else {}


func _possible(find: Dictionary, player: Node3D) -> bool:
	if find.has("clue") and _clue_target() == null:
		return false
	if find.has("who") and _onlooker(player) == null:
		return false
	if find.has("alarm") and _sleepers().is_empty():
		return false
	return not (find.has("hurt") and Game.hp <= float(find["hurt"]) + 1.0)


func _result(find: Dictionary, player: Node) -> void:
	if not is_instance_valid(player) or not player.is_inside_tree():
		return
	_look_used(true)
	var at := global_position + Vector3(0, 1.0, 0)
	var line := str(find.get("t", ""))
	var gains: Array[String] = []
	var color := Color(1.0, 0.9, 0.55)
	if find.has("cr"):
		var credits := maxi(1, roundi(randi_range(int(find["cr"][0]), int(find["cr"][1])) * Game.stat("loot_mult")))
		Game.add_credits(credits)
		gains.append("+%d cr" % credits)
	if find.has("item"):
		var n := int(find["item"][1])
		Game.add_item(str(find["item"][0]), n)
		gains.append("+%d %s" % [n, DataDB.item_name(str(find["item"][0]))])
	if not gains.is_empty():
		Audio.play_sfx("pickup")
	if find.has("clue"):
		var target := _clue_target()
		if target != null:
			color = CLUE_COLOR
			_memory("caches")[target.key] = true
			target.mark_cache()
			line = "%s  Marked: %s, %s." % [line, target._def().get("name", "a spot"), _where(target)]
			Audio.play_sfx("blip", 0.05)
			gains.append("CLUE")
	if find.has("animal"):
		Stray.run_out(get_parent(), global_position, str(find["animal"]), (player as Node3D).global_position)
	if find.has("grub"):
		get_tree().call_group("level", "spawn_enemy", "gristle_grub", _clear_side(player as Node3D), {"hostile": true})
		color = Color(1.0, 0.55, 0.4)
	if find.has("alarm"):
		color = Color(1.0, 0.55, 0.4)
		Audio.play_sfx("alert")
		FX.damage_number(get_parent(), at + Vector3(0, 1.0, 0), "ALARM!", Color(1.0, 0.3, 0.2), true)
		for e in _sleepers():
			e.provoke()
	if find.has("hurt"):
		color = Color(1.0, 0.55, 0.4)
		var push := ((player as Node3D).global_position - global_position) * Vector3(1, 0, 1)
		FX.spark(get_parent(), at, Color(1.0, 0.8, 0.3), 12)
		player._apply_damage(minf(float(find["hurt"]), Game.hp - 1.0), push.normalized() * 0.5)
	if find.has("who"):
		_seen_by(_onlooker(player as Node3D), find, player as Node3D)
	if not gains.is_empty():
		FX.damage_number(get_parent(), at + Vector3(0, 0.8, 0), "  ".join(PackedStringArray(gains)), color)
	if line != "":
		EventBus.toast.emit(line if gains.is_empty() or find.has("clue") else "%s  (%s)" % [line, ", ".join(PackedStringArray(gains))], color)


## Somebody caught you at it: they say so, think better or worse of you, and may phone it in if it's a crime.
func _seen_by(npc: Node, find: Dictionary, player: Node3D) -> void:
	if npc == null:
		return
	var law := str(_def().get("law", ""))
	if law != "" and float(find.get("mood", 0)) < 0.0:
		Causality.record(law, {"target": str(_def().get("name", "property")).capitalize(),
			"target_faction": owner_faction, "position": player.global_position})
	npc.attitude = clampi(npc.attitude + int(find.get("mood", 0)), -100, 100)
	npc.refresh_label()
	npc.sprite.set_facing(player.global_position - npc.global_position)
	npc.say(str(find["who"]), 3.2)


# --- Looking around -------------------------------------------------------------------------

func _onlooker(player: Node3D) -> Node:
	var best: Node = null
	var best_d := 11.0
	for n in get_tree().get_nodes_in_group("npc"):
		var d: float = (n as Node3D).global_position.distance_to(player.global_position)
		if d < best_d and n.state == "idle" and n.witness.can_see(player.global_position):
			best = n
			best_d = d
	return best


func _sleepers() -> Array:
	var out := []
	for e in get_tree().get_nodes_in_group("enemy"):
		if not e.hostile and e.is_alive() and (e as Node3D).global_position.distance_to(global_position) < 20.0 and out.size() < 2:
			out.append(e)
	return out


## The nearest unsearched prop of another kind a short walk away (12-34 m).
func _clue_target() -> Searchable:
	var best: Searchable = null
	var best_d := 34.0
	for s in get_tree().get_nodes_in_group("searchable"):
		if s == self or s.searched or s.cache or s.prop == prop:
			continue
		var d: float = s.global_position.distance_to(global_position)
		if d > 12.0 and d < best_d:
			best = s
			best_d = d
	return best


func _where(target: Node3D) -> String:
	var to := target.global_position - global_position
	var names := ["east", "south-east", "south", "south-west", "west", "north-west", "north", "north-east"]
	var i := posmod(roundi(atan2(to.z, to.x) / (TAU / 8.0)), 8)
	return "%d m %s" % [roundi(to.length()), names[i]]


## A free spot next to the prop on the player's side, for whatever crawls out.
func _clear_side(player: Node3D) -> Vector3:
	var side := (player.global_position - global_position) * Vector3(1, 0, 1)
	return player.global_position - side.normalized().rotated(Vector3.UP, 1.2) * 1.4


## A clue leads here.
func mark_cache() -> void:
	if searched or cache or not is_inside_tree():
		return
	cache = true
	prompt = "Search the marked %s" % _def().get("name", "spot")
	bias = 0.0
	get_tree().call_group("level", "attach_marker", self, "?", CLUE_COLOR)


# --- How it looks ---------------------------------------------------------------------------

func _shake() -> void:
	var body := parts[0] as Node3D if not parts.is_empty() and is_instance_valid(parts[0]) else null
	if body == null:
		return
	var home := body.position
	var tw := body.create_tween()
	for i in 4:
		tw.tween_property(body, "position", home + Vector3(0.09 if i % 2 == 0 else -0.09, 0, 0), 0.06)
	tw.tween_property(body, "position", home, 0.06)


## Used props go dark and change shape, so you can tell from across the street.
func _look_used(animated: bool) -> void:
	for c in get_children():  # a clue's marker and its light beam
		if c.name == "QuestMarker" or c is MeshInstance3D:
			c.queue_free()
	var meshes: Array[MeshInstance3D] = []
	var lights: Array[Light3D] = []
	for p in parts:
		if not is_instance_valid(p):
			continue
		_collect(p, meshes, lights)
	if _used_mat == null:
		_used_mat = StandardMaterial3D.new()
		_used_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_used_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_used_mat.albedo_color = Color(0.02, 0.02, 0.05, 0.58)
	for mi in meshes:
		mi.material_overlay = _used_mat
	for l in lights:
		l.visible = false
	var body := parts[0] as Node3D if not parts.is_empty() and is_instance_valid(parts[0]) else null
	if body == null:
		return
	var t := 0.25 if animated else 0.0
	match prop:
		"trash", "ruin":
			_pose(body, "scale", Vector3(1.12, 0.55, 1.12), t)
		"rock":
			for mi in meshes:
				_pose(mi, "position", mi.position + Vector3(0.55, -0.1, -0.25), t)
				_pose(mi, "rotation", mi.rotation + Vector3(0.5, 0.4, -0.9), t)
		"crystal":
			for i in meshes.size():
				_pose(meshes[i], "scale", Vector3(1.0, 0.3 if i > 0 else 0.5, 1.0), t)
				_pose(meshes[i], "position", meshes[i].position * Vector3(1, 0.35, 1), t)
		"mushroom":
			if meshes.size() > 1:  # the cap lies next to the stalk
				_pose(meshes[1], "position", Vector3(0.7, 0.12, 0.35), t)
				_pose(meshes[1], "rotation", Vector3(0.35, 0, -0.5), t)
				_pose(meshes[1], "scale", Vector3.ONE * 0.75, t)
		"crate":
			var lid := MeshInstance3D.new()
			var plank := BoxMesh.new()
			plank.size = Vector3(1.05, 0.07, 1.05)
			lid.mesh = plank
			lid.material_override = meshes[0].material_override if not meshes.is_empty() else null
			body.add_child(lid)
			lid.position = Vector3(0.62, 0.5, 0.45)
			lid.rotation = Vector3(0.15, 0.3, -1.1)
		"car":
			_pose(body, "rotation", body.rotation + Vector3(0, 0, 0.09), t)  # one hover pad is off
			if meshes.size() > 2:
				_pose(meshes[2], "rotation", Vector3(0, 0, 0.55), t)  # canopy up
				_pose(meshes[2], "position", meshes[2].position + Vector3(-0.2, 0.32, 0), t)
		"sign", "antenna", "tower":
			_pose(body, "rotation", body.rotation + Vector3(0, 0, -0.13 if prop != "tower" else -0.05), t)
		"bench":
			_pose(body, "rotation", body.rotation + Vector3(0.12, 0.18, 0), t)
		"tree":
			for i in range(1, meshes.size()):
				_pose(meshes[i], "scale", Vector3.ONE * 0.72, t)
		"hologram":
			body.visible = false
			body.process_mode = Node.PROCESS_MODE_DISABLED
		"ad":
			if animated and body.has_method("take_hit"):  # same rules as shooting it: vandalism, if seen
				body.take_hit({"damage": 999.0, "attacker": get_tree().get_first_node_in_group("player"), "position": body.global_position + Vector3(0, 2.4, 0)})
			elif body.has_method("go_dark"):
				body.go_dark()


func _pose(node: Node3D, property: String, value: Variant, time: float) -> void:
	if time <= 0.0:
		node.set(property, value)
	else:
		node.create_tween().tween_property(node, property, value, time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _collect(node: Node, meshes: Array[MeshInstance3D], lights: Array[Light3D]) -> void:
	if node == self or node.name == "QuestMarker":
		return
	if node is MeshInstance3D:
		meshes.append(node)
	elif node is Light3D:
		lights.append(node)
	for c in node.get_children():
		_collect(c, meshes, lights)
