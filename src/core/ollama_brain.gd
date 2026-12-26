class_name OllamaBrain
extends NpcBrain
## NpcBrain on a local Ollama server (POST /api/chat, thinking off, answer forced into a JSON schema).

var _http: HTTPRequest
var _warm: HTTPRequest
var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # dialogues pause the tree
	_http = HTTPRequest.new()
	_http.timeout = float(cfg.get("timeout", 8.0))
	_http.body_size_limit = 65536
	_http.request_completed.connect(_on_done)
	add_child(_http)
	_warm = HTTPRequest.new()
	_warm.timeout = 60.0
	add_child(_warm)


func ask(system: String, user: String, schema: Dictionary) -> void:
	cancel()
	_busy = true
	var err := _post(_http, {
		"messages": [{"role": "system", "content": system}, {"role": "user", "content": user}],
		"format": schema,
		"options": {"temperature": 0.8, "num_ctx": 2048, "num_predict": 100},
	})
	if err != OK:
		_finish.call_deferred(false, "", "request: " + error_string(err))


func cancel() -> void:
	_busy = false
	_http.cancel_request()


## An empty message list only loads the model into memory; nothing is generated.
func warm_up() -> void:
	if _warm.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED:
		_post(_warm, {"messages": [], "options": {"num_ctx": 2048}})


func _post(http: HTTPRequest, body: Dictionary) -> Error:
	body.merge({"model": str(cfg.get("model", "")), "stream": false, "think": false, "keep_alive": str(cfg.get("keep_alive", "10m"))})
	return http.request(str(cfg.get("url", "")) + "/api/chat", ["Content-Type: application/json"], HTTPClient.METHOD_POST, JSON.stringify(body))


func _on_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result != HTTPRequest.RESULT_SUCCESS:
		_finish(false, "", "no answer (HTTPRequest result %d)" % result)
		return
	var parsed = JSON.parse_string(body.get_string_from_utf8()) if code == 200 else null
	if not parsed is Dictionary or not parsed.get("message") is Dictionary:
		_finish(false, "", "HTTP %d" % code)
		return
	_finish(true, str(parsed["message"].get("content", "")))


func _finish(ok: bool, raw: String, why: String = "") -> void:
	if not _busy:
		return
	_busy = false
	last_error = why
	answered.emit(ok, raw)
