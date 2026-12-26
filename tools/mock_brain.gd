extends "res://src/core/npc_brain.gd"
## Fake AI for tools/npc_chat_test.gd: says exactly what the test tells it to, two frames later.

var reply := "{\"act\": \"wave\", \"say\": \"Sure, why not.\", \"trust\": 3}"
var ok := true
var asked: Array = []
var _asking := 0


func ask(system: String, user: String, schema: Dictionary) -> void:
	asked.append({"system": system, "user": user, "schema": schema})
	_asking += 1
	var id := _asking
	await get_tree().process_frame
	await get_tree().process_frame
	if id == _asking:
		answered.emit(ok, reply)


func cancel() -> void:
	_asking += 1
