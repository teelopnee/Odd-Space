extends Node
## "NpcChat" autoload - type your own words to a shop owner (pilot: ONE owner, the first shop you open).
## 1. Not English -> the "didn't catch that" script. 2. A script fits -> play it. 3. Otherwise ask the
## NpcBrain (local AI); slow, offline or nonsense -> the script from 1. Config + scripts: data/npc_ai.json.
## The answer is only {act, say, trust}: act = a pose from a fixed list, say = cleaned text, trust = a tiny
## mood change with a daily cap. Nothing here can reach credits, items, prices, quests or bounties.
## Memory = up to 3 short notes per owner in Game.flags["npc_chat"] (saved with the run), never a transcript.

const POSE_SECONDS := 2.6
const FAILS_BEFORE_PAUSE := 2
const RETRY_AFTER_MS := 60000

var brain: NpcBrain
var ai_calls := 0  ## questions sent to the AI since the game started (tests, debugging)
var last_source := ""  ## "script:<name>" | "ai" | "fallback"

var _keeper: Node = null
var _waiting := false
var _heard := ""
var _turn := 0  ## script lines take turns
var _pose_id := 0
var _fails := 0
var _retry_at := 0
var _words := {}
static var _word_re: RegEx


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_brain(NpcBrain.create(str(cfg("backend", "none")), DataDB.npc_ai))


func cfg(key: String, default = null) -> Variant:
	return DataDB.npc_ai.get(key, default)


func set_brain(b: NpcBrain) -> void:
	if brain:
		brain.queue_free()
	brain = b
	_fails = 0
	_retry_at = 0
	if brain:
		add_child(brain)
		brain.answered.connect(_on_answer)


# --- Who can be talked to ---------------------------------------------------------------------

func _store() -> Dictionary:
	if not Game.flags.get("npc_chat") is Dictionary:
		Game.flags["npc_chat"] = {}
	return Game.flags["npc_chat"]


func _id(keeper: Node) -> String:
	return "%s/%s" % [keeper.keeper_loc, keeper.keeper_key]


## The extra option in the owner's shop menu ({} for everyone else).
func shop_choice(keeper: Node) -> Dictionary:
	if not cfg("enabled", false) or keeper == null or str(keeper.keeper_key) == "":
		return {}
	var s := _store()
	if str(s.get("who", "")) == "":
		s["who"] = _id(keeper)
	if s["who"] != _id(keeper):
		return {}
	return {"id": "chat", "text": "(%s) Say something..." % keeper.npc_name}


# --- The conversation -------------------------------------------------------------------------

func open(keeper: Node) -> void:
	_keeper = keeper
	_waiting = false
	# Only the picture keeps moving while the dialogue pauses the game: the owner's body, timers and
	# mood logic stay frozen like everything else.
	keeper.sprite.process_mode = Node.PROCESS_MODE_ALWAYS
	var p := get_tree().get_first_node_in_group("player") as Node3D
	if p:
		keeper.sprite.set_facing(p.global_position - keeper.global_position)
	keeper.sprite.play("idle")
	if brain and Time.get_ticks_msec() >= _retry_at:
		brain.warm_up()
	var text := "%s looks up. Say what you like." % keeper.npc_name
	var notes := _notes_text("them")
	if notes != "":
		text += "\n[i](%s remembers that you %s.)[/i]" % [keeper.npc_name, notes.replace("[", "(").replace("]", ")")]
	_show(text)


func _show(text: String) -> void:
	_dialogue(text, [{"id": "say:", "input": true, "text": "Say something in English...", "max": int(cfg("max_input", 160))},
		{"id": "leave", "text": "That's all"}])


func _dialogue(text: String, choices: Array) -> void:
	EventBus.dialogue_requested.emit(str(_keeper.npc_name), text, choices, _on_choice)


func _on_choice(choice: String) -> void:
	if not _keeper_ok():
		_close()
	elif choice.begins_with("say:"):
		hear(choice.substr(4))
	else:
		_close()


func _keeper_ok() -> bool:
	return _keeper != null and is_instance_valid(_keeper) and _keeper.is_inside_tree()


func _close() -> void:
	if _waiting and brain:
		brain.cancel()
	_waiting = false
	_pose_id += 1
	if _keeper_ok():
		_keeper.sprite.process_mode = Node.PROCESS_MODE_INHERIT
	_keeper = null


## The player said something.
func hear(raw: String) -> void:
	_heard = raw.strip_edges().left(int(cfg("max_input", 160)))
	if _heard == "":
		_show("%s waits. The meter does too." % _keeper.npc_name)
		return
	if not is_english(_heard):
		_play_script("unknown")
		return
	var script_id := match_script(_heard)
	if script_id != "":
		_play_script(script_id)
		return
	if brain == null or Time.get_ticks_msec() < _retry_at:
		_play_script("unknown", "fallback")
		return
	_waiting = true
	ai_calls += 1
	_dialogue("%s\n[i](%s thinks it over...)[/i]" % [_you_said(), _keeper.npc_name], [{"id": "leave", "text": "Never mind"}])
	brain.ask(_prompt(), _heard, _schema())


func _on_answer(ok: bool, raw: String) -> void:
	if not _waiting:
		return
	_waiting = false
	if not _keeper_ok():
		_close()
		return
	var a := parse_answer(raw) if ok else {}
	_fails = _fails + 1 if not ok else 0
	if _fails >= FAILS_BEFORE_PAUSE:
		_fails = 0
		_retry_at = Time.get_ticks_msec() + RETRY_AFTER_MS  # don't make them wait for a dead server every time
	var hud := get_tree().get_first_node_in_group("hud")
	if hud:
		hud.finish_waiting(_on_choice)  # the "thinks it over" box makes room for the answer
	if a.is_empty():
		push_warning("NpcChat: scripted line instead of AI (%s)" % (brain.last_error if not ok else "unusable answer"))
		_play_script("unknown", "fallback")
		return
	last_source = "ai"
	_reply(a, "said \"%s\"" % _heard.left(40).strip_edges())


func _play_script(id: String, source: String = "") -> void:
	var s: Dictionary = cfg("scripts", {}).get(id, {})
	var lines: Array = s.get("lines", [])
	last_source = source if source != "" else "script:" + id
	var line: Dictionary = lines[_turn % lines.size()] if not lines.is_empty() else {"say": "..."}
	_turn += 1
	_reply({"act": str(line.get("act", "")), "say": str(line.get("say", "...")), "trust": int(line.get("trust", 0))}, str(s.get("note", "")))


## Pose, line, mood: the only three things a reply can do.
func _reply(a: Dictionary, note: String) -> void:
	if OS.is_debug_build():
		print("NpcChat: answered by %s, act %s (AI asked %d times so far)" % [last_source, a.act, ai_calls])
	_pose(str(a.act))
	var moved := _add_trust(int(a.trust))
	_remember(note)
	var text := "%s\n\"%s\"" % [_you_said(), a.say]
	if moved != 0:
		text += "\n\n[color=#9adfff]> %s likes you a little %s.[/color]" % [_keeper.npc_name, "more" if moved > 0 else "less"]
	_show(text)


func _you_said() -> String:
	return "[color=#8f86a8]You: %s[/color]" % _heard.replace("[", "(").replace("]", ")")


# --- Pose (picture only) ----------------------------------------------------------------------

## act -> animation. Unknown acts, and acts this body can't do, are plain standing.
func anim_for(act: String) -> String:
	return str(cfg("acts", {}).get(act, "idle"))


## Plays on the sprite alone. It does not touch NPC.state / activity, so "surrender" here is a pose:
## no robbery, no fear, no kneeling-then-leaving, no call to Paragon.
func _pose(act: String) -> void:
	_pose_id += 1
	var id := _pose_id
	_keeper.sprite.play(anim_for(act), true)
	get_tree().create_timer(POSE_SECONDS, true).timeout.connect(func():
		if id == _pose_id and _keeper_ok():
			_keeper.sprite.play("idle"))


# --- Mood, with a daily cap -------------------------------------------------------------------

func today() -> int:
	return int(Game.play_time / maxf(1.0, float(cfg("day_seconds", 1440))))


func _ledger() -> Dictionary:
	var s := _store()
	if not s.get("mem") is Dictionary:
		s["mem"] = {}
	var id := _id(_keeper)
	if not s["mem"].has(id):
		s["mem"][id] = {"day": today(), "trust": 0, "notes": []}
	return s["mem"][id]


## Moves attitude by what is left of today's allowance. Returns the real change.
func _add_trust(want: int) -> int:
	var led := _ledger()
	if int(led.day) != today():
		led.day = today()
		led.trust = 0
	var per_reply := int(cfg("trust_per_reply", 3))
	var cap := int(cfg("trust_per_day", 5))
	var used := int(led.trust)
	var d := clampi(used + clampi(want, -per_reply, per_reply), -cap, cap) - used
	var att := int(_keeper.attitude)
	# Chat never carries them over the lines where the rest of the game changes (see _doc).
	if d > 0:
		d = clampi(int(cfg("trust_ceiling", 44)) - att, 0, d)
	elif d < 0:
		d = -clampi(att - int(cfg("trust_floor", -59)), 0, -d)
	if d == 0:
		return 0
	led.trust = used + d
	_keeper.attitude = att + d
	_keeper.refresh_label()  # also saves the owner
	return d


# --- Memory: a few short notes ----------------------------------------------------------------

func _remember(note: String) -> void:
	if note == "":
		return
	var notes: Array = _ledger().notes
	var times := 1
	for n in notes:
		if n.what == note:
			times = int(n.times) + 1
			notes.erase(n)
			break
	notes.push_front({"what": note, "times": times})
	if notes.size() > int(cfg("max_notes", 3)):
		notes.resize(int(cfg("max_notes", 3)))


## whom = how the owner is called in the sentence ("insulted them" on screen, "insulted you" in the prompt).
func _notes_text(whom: String) -> String:
	var out: Array[String] = []
	for n in _ledger().notes:
		out.append(str(n.what).replace("{npc}", whom) + (" (%d times)" % int(n.times) if int(n.times) > 1 else ""))
	return ", ".join(out)


# --- Understanding the player -----------------------------------------------------------------

## Lower-case words without apostrophes ("You're" -> "youre").
static func words_of(text: String) -> PackedStringArray:
	if _word_re == null:
		_word_re = RegEx.new()
		_word_re.compile("[a-z]+")
	var out := PackedStringArray()
	for m in _word_re.search_all(text.to_lower().replace("'", "").replace("\u2019", "")):
		out.append(m.get_string())
	return out


## English = no letters outside a-z, and at least half the words are ones this game knows.
func is_english(text: String) -> bool:
	for i in text.length():
		var c := text.unicode_at(i)
		# Allowed above ASCII: punctuation, symbols, emoji. Everything else is another alphabet or an accent.
		if c > 0xBF and not (c >= 0x2000 and c <= 0x2BFF) and not (c >= 0xFE00 and c <= 0xFE0F) and c < 0x1F000:
			return false
	var words := words_of(text)
	if words.is_empty():
		return false
	var known := 0
	var vocab := _vocabulary()
	for w in words:
		if vocab.has(w):
			known += 1
	return known * 2 >= words.size()


func _vocabulary() -> Dictionary:
	if _words.is_empty():
		for w in words_of(str(cfg("english", ""))):
			_words[w] = true
		for id in cfg("scripts", {}):
			for phrase in cfg("scripts")[id].get("match", []):
				for w in words_of(phrase):
					_words[w] = true
		# Every word already written for the game's people.
		for alts in Copy.rules().values():
			for line in alts:
				for w in words_of(str(line)):
					_words[w] = true
	return _words


## Which script answers this ("" = none). Short, plain phrases only: long or negated lines need thought.
func match_script(text: String) -> String:
	var words := words_of(text)
	if words.size() > int(cfg("script_max_words", 8)):
		return ""
	for w in words:
		if w in ["not", "never", "dont", "isnt", "arent", "wont", "no"]:
			return ""
	var flat := " " + " ".join(words) + " "
	for id in cfg("order", []):
		for phrase in cfg("scripts", {}).get(id, {}).get("match", []):
			if flat.contains(" " + str(phrase) + " "):
				return id
	return ""


# --- Talking to the AI ------------------------------------------------------------------------

func _prompt() -> String:
	var traits: Array[String] = []
	for t in _keeper.traits:
		var d := str(cfg("traits", {}).get(t, ""))
		if d != "" and not traits.has(d):
			traits.append(d)
	var notes := _notes_text("you")
	return str(cfg("prompt", "")) \
		.replace("{npc}", str(_keeper.npc_name)).replace("{job}", str(_keeper.job)) \
		.replace("{planet}", Game.location_name) \
		.replace("{traits}", " and ".join(traits) if not traits.is_empty() else "tired") \
		.replace("{mood}", NPCVoice.mood(_keeper)) \
		.replace("{memory}", " Earlier they %s." % notes if notes != "" else "")


func _schema() -> Dictionary:
	var acts: Array = (cfg("acts", {}) as Dictionary).keys()
	acts.append("idle")
	return {"type": "object", "properties": {"act": {"type": "string", "enum": acts}, "say": {"type": "string"},
		"trust": {"type": "integer"}}, "required": ["act", "say", "trust"]}


## Trust nothing: {} unless there is a usable English line. Extra keys are ignored.
func parse_answer(raw: String) -> Dictionary:
	var from := raw.find("{")
	var to := raw.rfind("}")
	if from < 0 or to < from:
		return {}
	var json := JSON.new()
	if json.parse(raw.substr(from, to - from + 1)) != OK or not json.data is Dictionary:
		return {}
	var d: Dictionary = json.data
	if not d.get("say") is String:
		return {}
	var say := clean_line(d["say"])
	if say == "" or not is_english(say):
		return {}
	var per_reply := int(cfg("trust_per_reply", 3))
	var t = d.get("trust", 0)
	return {"act": str(d.get("act", "")), "say": say,
		"trust": int(clampf(float(t), -per_reply, per_reply)) if (t is float or t is int) else 0}


## Plain text for the dialogue box: no markup the game would act on ([bbcode], #grammar#, {vars}), max 120 chars.
func clean_line(text: String) -> String:
	var out := ""
	for i in text.length():
		var c := text.unicode_at(i)
		if c < 32 or c == 127:
			out += " "
		elif not (text[i] in ["[", "]", "{", "}", "#", "\"", "*", "\u201c", "\u201d"]) and c < 0x1F000:
			out += text[i]
	while out.contains("  "):
		out = out.replace("  ", " ")
	out = out.strip_edges()
	var limit := int(cfg("max_say", 120))
	if out.length() > limit:
		out = out.left(limit - 3)
		var cut := out.rfind(" ")
		out = (out.left(cut) if cut > limit / 2 else out).rstrip(" ,;:-.") + "..."
	return out
