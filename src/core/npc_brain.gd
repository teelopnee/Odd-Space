class_name NpcBrain
extends Node
## Where an NPC's improvised lines come from. NpcChat only knows this interface, so a new provider
## (e.g. Claude behind a small key-holding relay) = one more subclass + one line in create().
## A brain never sees or changes game state: text in, raw text out. NpcChat validates everything.
## Never put an API key in this project: the repo and every exported build are readable by anyone.

## Called back exactly once per ask(), unless cancel()led: ok = false means "use the script instead".
signal answered(ok: bool, raw: String)

var cfg: Dictionary = {}
var last_error := ""


static func create(backend: String, all_cfg: Dictionary) -> NpcBrain:
	var b: NpcBrain = null
	match backend:
		"ollama":
			b = OllamaBrain.new()
	if b:
		b.cfg = all_cfg.get(backend, {})
	return b


## system = who the NPC is + the rules, user = what the player typed, schema = JSON schema of the answer.
func ask(_system: String, _user: String, _schema: Dictionary) -> void:
	answered.emit.call_deferred(false, "")


## Forget the question in flight (the player walked away).
func cancel() -> void:
	pass


## Optional: get ready (load the model) while the player is still typing.
func warm_up() -> void:
	pass
