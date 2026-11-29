class_name MatchClient
extends Node
## A matchmade battle server's link to the official matchmaker (matchmaker/matchmaker.py):
## asks for the next match (long poll), confirms when the match is built, and reports the
## result. Every request is signed with HMAC-SHA256 over the exact body using the shared
## secret, and carries the time (the matchmaker refuses old signatures).

signal assigned(assignment: Dictionary)

const RETRY := 5.0                 # s after a failed request

var url := ""                      # matchmaker base URL
var secret := PackedByteArray()
var port := 0                      # this battle server's game port
var _http: HTTPRequest
var _busy := false
var _polling := false
var _queue: Array = []             # requests waiting: [path, body Dictionary, callback]
var _retry_in := 0.0

static func hmac_hex(key: PackedByteArray, body: PackedByteArray) -> String:
	var h := HMACContext.new()
	h.start(HashingContext.HASH_SHA256, key)
	h.update(body)
	return h.finish().hex_encode()

func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 40.0
	add_child(_http)
	_http.request_completed.connect(_on_done)

## Starts asking for matches (again).
func start_polling() -> void:
	_polling = true
	_poll()

func stop_polling() -> void:
	_polling = false

func _poll() -> void:
	_send("/server/poll", {"protocol": NetSession.PROTOCOL, "content_hash": Content.packs.core.hash}, _on_poll)

func ready_for(match_id: String) -> void:
	_send("/server/ready", {"match_id": match_id}, func(_c, _d): pass)

func report(result: Dictionary) -> void:
	_send("/server/result", {"result": result}, func(code, _d):
		print("matchmaker: result for %s %s" % [result.get("match_id"), "recorded" if code == 200 else "refused (%d)" % code]))

func _send(path: String, body: Dictionary, callback: Callable) -> void:
	_queue.append([path, body, callback])
	_next()

func _next() -> void:
	if _busy or _queue.is_empty():
		return
	var r: Array = _queue.pop_front()
	var body: Dictionary = r[1]
	body.port = port
	body.time = Time.get_unix_time_from_system()
	var raw := JSON.stringify(body).to_utf8_buffer()
	_busy = true
	_current = r
	var err := _http.request_raw(url.trim_suffix("/") + r[0], ["Content-Type: application/json", "X-Signature: " + hmac_hex(secret, raw)], HTTPClient.METHOD_POST, raw)
	if err != OK:
		_busy = false
		_failed(r, "request failed (%s)" % error_string(err))

var _current: Array = []

func _on_done(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_busy = false
	var r := _current
	_current = []
	if result != HTTPRequest.RESULT_SUCCESS:
		_failed(r, "network error %d" % result)
	else:
		var data: Variant = JSON.parse_string(body.get_string_from_utf8())
		(r[2] as Callable).call(code, data if data is Dictionary else {})
	_next()

func _failed(r: Array, why: String) -> void:
	push_warning("matchmaker %s: %s" % [r[0], why])
	if r[0] == "/server/poll":
		_retry_in = RETRY
	elif r[0] == "/server/result":
		# The result matters: try again later.
		get_tree().create_timer(RETRY).timeout.connect(func(): _send(r[0], r[1], r[2]))
	if r[0] == "/server/ready":
		(r[2] as Callable).call(0, {})

func _on_poll(code: int, data: Dictionary) -> void:
	if not _polling:
		return
	if code == 200 and data.get("assignment") is Dictionary:
		_polling = false
		assigned.emit(data.assignment)
	elif code == 200:
		_poll()                       # nothing yet: ask again at once
	else:
		if code != 0:
			push_warning("matchmaker poll refused (%d): %s" % [code, data.get("error", "")])
		_retry_in = RETRY

func _process(delta: float) -> void:
	if _retry_in > 0.0:
		_retry_in -= delta
		if _retry_in <= 0.0 and _polling:
			_poll()
