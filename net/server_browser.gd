class_name ServerBrowser
extends Node
## Finds servers for the multiplayer menu: asks the master server for its list (HTTP),
## broadcasts a LAN query, and queries every known address (list, LAN, favourites) on its
## status port for live info and ping. Emits `found` per answering server and `finished`
## when the round is over.

signal found(entry: Dictionary)    # {address, port, ping_ms, info, source}
signal finished
signal master_failed(reason: String)

const TIMEOUT := 1.5               # s to wait for status replies
var _udp := PacketPeerUDP.new()
var _sent: Dictionary = {}         # nonce -> [address, game port, sent msec, source]
var _deadline := 0
var _http: HTTPRequest
var _pending_master := false
var _seen: Dictionary = {}         # "address:port" -> true

func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 5.0
	add_child(_http)
	_http.request_completed.connect(_on_master_list)

## Starts a refresh. `master_url` may be "" (LAN and favourites only).
func refresh(master_url: String, favourites: Array, lan_status_port := ServerStatus.status_port(NetSession.DEFAULT_PORT)) -> void:
	_sent.clear()
	_seen.clear()
	_udp.close()
	_udp.bind(0)
	_udp.set_broadcast_enabled(true)
	_deadline = Time.get_ticks_msec() + int(TIMEOUT * 1000.0)
	# LAN: broadcast to the default status port.
	_send("255.255.255.255", lan_status_port - 1, "lan")
	for f: String in favourites:
		var hp := parse_address(f)
		if not hp.is_empty():
			_send(hp[0], hp[1], "favourite")
	if master_url != "":
		_pending_master = true
		var err := _http.request(master_url.trim_suffix("/") + "/servers")
		if err != OK:
			_pending_master = false
			master_failed.emit("could not reach the server list (%s)" % error_string(err))

## "host[:port]" -> [host, port], or [] if it doesn't look like an address.
static func parse_address(text: String) -> Array:
	var t := text.strip_edges()
	if t == "":
		return []
	var host := t
	var port := NetSession.DEFAULT_PORT
	if t.count(":") == 1:
		host = t.get_slice(":", 0)
		port = int(t.get_slice(":", 1))
	if port < 1 or port > 65535 or host == "":
		return []
	return [host, port]

func _send(address: String, game_port: int, source: String) -> void:
	var nonce := randi()
	_sent[nonce] = [address, game_port, Time.get_ticks_msec(), source]
	_udp.set_dest_address(address, ServerStatus.status_port(game_port))
	_udp.put_packet(ServerStatus.make_query(nonce))

func _on_master_list(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_pending_master = false
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		master_failed.emit("server list unavailable (%s)" % (("HTTP %d" % code) if result == HTTPRequest.RESULT_SUCCESS else "network error"))
		return
	var list: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not list is Array:
		master_failed.emit("server list unreadable")
		return
	_deadline = Time.get_ticks_msec() + int(TIMEOUT * 1000.0)
	for e: Variant in (list as Array).slice(0, 500):
		if e is Dictionary and e.get("address") is String and (e.get("port") is float or e.get("port") is int):
			_send(e.address, int(e.port), "internet")

func _process(_delta: float) -> void:
	if _deadline == 0:
		return
	while _udp.is_bound() and _udp.get_available_packet_count() > 0:
		var pkt := _udp.get_packet()
		var ip := _udp.get_packet_ip()
		var r := ServerStatus.parse_reply(pkt)
		if r.is_empty():
			continue
		var sent: Variant = _sent.get(r.nonce)
		var source := "lan"
		var address := ip
		var game_port: int = int(r.info.get("port", NetSession.DEFAULT_PORT))
		var ping := 0
		if sent != null:
			source = sent[3]
			ping = Time.get_ticks_msec() - int(sent[2])
			if source != "lan":
				address = sent[0]
				game_port = sent[1]
		var key := "%s:%d" % [address, game_port]
		if _seen.has(key):
			continue
		_seen[key] = true
		found.emit({"address": address, "port": game_port, "ping_ms": ping, "info": r.info, "source": source})
	if Time.get_ticks_msec() > _deadline and not _pending_master:
		_deadline = 0
		_udp.close()
		finished.emit()
