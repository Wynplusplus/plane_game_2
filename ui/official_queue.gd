class_name OfficialQueue
extends Node
## Client side of the official matchmaking (matchmaker/matchmaker.py): fetches the
## plane elos, queues with one aircraft, polls the ticket every 2 s and reports when a battle
## server is ready for us.

signal elo_table(table: Dictionary)
signal waiting(status: Dictionary)
signal matched(info: Dictionary)
signal failed(reason: String)

const POLL_EVERY := 2.0

var url := ""
var ticket := ""
var _http: HTTPRequest
var _br_http: HTTPRequest
var _poll_in := -1.0
var _busy := false

func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 10.0
	add_child(_http)
	_br_http = HTTPRequest.new()
	_br_http.timeout = 10.0
	add_child(_br_http)
	_br_http.request_completed.connect(func(result, code, _h, body):
		var d: Variant = _parse(result, code, body)
		if d is Dictionary and d.get("aircraft") is Dictionary:
			elo_table.emit(d.aircraft))

func _base() -> String:
	return url.strip_edges().trim_suffix("/")

func fetch_elo() -> void:
	if url.strip_edges() != "":
		_br_http.cancel_request()
		_br_http.request(_base() + "/elo")

func join(aircraft: String, pilot_name: String) -> void:
	if _busy or ticket != "":
		return
	var body := JSON.stringify({"aircraft": aircraft, "name": pilot_name, "protocol": NetSession.PROTOCOL,
		"content_hash": Content.packs.core.hash})
	_request(HTTPClient.METHOD_POST, "/queue", body, func(code, d):
		if code == 200 and d.get("ticket") is String:
			ticket = d.ticket
			_poll_in = 0.1
		else:
			failed.emit(str(d.get("error", "the matchmaker is not reachable"))))

func cancel() -> void:
	if ticket == "":
		return
	var t := ticket
	ticket = ""
	_poll_in = -1.0
	_http.cancel_request()
	_busy = false
	_request(HTTPClient.METHOD_DELETE, "/queue/" + t, "", func(_c, _d): pass)

func _poll() -> void:
	_request(HTTPClient.METHOD_GET, "/queue/" + ticket, "", func(code, d):
		if ticket == "":
			return
		if code == 200 and d.get("state") == "matched":
			ticket = ""
			matched.emit(d)
		elif code == 200:
			waiting.emit(d)
			_poll_in = POLL_EVERY
		elif code == 404:
			ticket = ""
			failed.emit("the queue ticket expired; please join again")
		else:
			_poll_in = POLL_EVERY * 2.0)

func _request(method: int, path: String, body: String, cb: Callable) -> void:
	_busy = true
	var conn := func(result, code, _h, raw):
		_busy = false
		var d: Variant = _parse(result, code, raw)
		cb.call(code if result == HTTPRequest.RESULT_SUCCESS else 0, d if d is Dictionary else {})
	_http.request_completed.connect(conn, CONNECT_ONE_SHOT)
	var err := _http.request(_base() + path, ["Content-Type: application/json"], method, body)
	if err != OK:
		_http.request_completed.disconnect(conn)
		_busy = false
		cb.call(0, {"error": "cannot reach %s (%s)" % [url, error_string(err)]})

static func _parse(result: int, _code: int, body: PackedByteArray) -> Variant:
	if result != HTTPRequest.RESULT_SUCCESS:
		return null
	return JSON.parse_string(body.get_string_from_utf8())

func _process(delta: float) -> void:
	if _poll_in > 0.0 and not _busy:
		_poll_in -= delta
		if _poll_in <= 0.0 and ticket != "":
			_poll()
