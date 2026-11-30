class_name NetSession
extends Node
## Multiplayer over ENet with a server-authoritative simulation.
##
## Server (host or dedicated): runs the whole battle (flight models, bots, rules, damage).
## Each connected player gets an aircraft driven by the PilotInput the client sends every
## physics tick. 30 times a second the server broadcasts a snapshot: every aircraft's
## transform, velocities, throttle and flags, plus the match clock and tickets; damage
## state goes out 10 times a second. Events (kill feed, ground kills, results, hit
## confirmations) are reliable RPCs.
##
## Client: renders the server's world. Other aircraft are kinematic replicas placed by
## interpolating the snapshots ~100 ms in the past. The own aircraft is simulated locally
## from the local input (no input lag) and pulled toward the server's state, extrapolated
## by the measured round trip; large errors snap. Damage, crashes and kills only ever come from
## the server (the client's rounds are cosmetic).
##
## The node must sit at the same path below the multiplayer root on both sides (the battle
## scene's "Net" child).

signal connected
signal connection_failed
signal disconnected
signal refused(reason: String)

const PROTOCOL := 4              # bump when the messages change; clients must match
const DEFAULT_PORT := 24680
const SNAPSHOT_EVERY := 4        # physics ticks (120 Hz) -> 30 Hz
const DAMAGE_EVERY := 12         # ticks -> 10 Hz
const INTERP_DELAY := 0.1        # s behind the newest snapshot for remote aircraft
const SNAP_DISTANCE := 60.0      # m: own-aircraft error beyond which the client snaps
const CORRECTION := 0.12         # share of the own-aircraft error removed per snapshot
const CHUNKS_PER_TICK := 1       # content download: 16 KB per tick per peer (~1.9 MB/s)
const TRANSFER_CHANNEL := 2

var battle: Node                 # scenes/battle.gd
var is_server: bool = false
var peer_aircraft: Dictionary = {}    # server: peer id -> Aircraft (current match)
## Server: peer id -> {name, team, ready: match index the peer has loaded, flown: match
## index it has spawned in, queue: content chunks still to send}
var peers: Dictionary = {}
var player_name: String = "Pilot"
## Identifies this game instance to a server, so a dropped connection can resume (the
## aircraft is returned within RECONNECT_GRACE). Random per run, never shown.
static var session_token: String = ""
const RECONNECT_GRACE := 120.0
var _left: Dictionary = {}            # server: token -> {aircraft, team, match, time}
var password: String = ""             # client: sent with the hello
var join_token: String = ""           # client: invitation from the official matchmaker
## Official battle server: only invited players (join token -> {team, aircraft, name, used_by}).
var matchmade := false
var match_tokens: Dictionary = {}
var allow_downloads: bool = true      # client: may fetch the server's packs
var server_info: Dictionary = {}      # client: the latest info from the server
var _tick: int = 0
# Client state.
var _own_name: String = ""
var _match_index: int = -1
var _buffers: Dictionary = {}         # aircraft name -> Array of [time, state]
var _server_time: float = 0.0
var _clock_offset: float = 0.0        # server time - local time, smoothed
var _has_clock := false
var _names_by_id: Dictionary = {}    # wire id -> aircraft node name
var _input_seq := 0
var _sent_at: Dictionary = {}         # seq % 256 -> [seq, local time]
## Client: measured round trip (s) from input acknowledgements in the snapshots.
var rtt := 0.0
# Server.
var _next_net_id := 0
var _last_damage: Dictionary = {}     # wire id -> last damage state sent
# Test aid: simulated network conditions for received unreliable messages.
var sim_delay := 0.0
var sim_jitter := 0.0
var sim_loss := 0.0
var _sim_queue: Array = []
var _transfer := ContentTransfer.new()
var _pending_packs: Array = []
var _active_manifest: Array = []
# Replays: the authoritative side records the snapshots it sends anyway (10 Hz, with
# damage) plus joins, events and ground kills; playback feeds them through the client path.
const REPLAY_EVERY := 12
const REPLAY_VERSION := 3
var recording: bool = false
var _rec_header: Array = []
var _rec_frames: Array[PackedByteArray] = []
var _rec_events: Array = []           # [time, kind, payload]
var playback: Dictionary = {}         # loaded replay while playing
var playback_time: float = 0.0
var playback_speed: float = 1.0
var playback_paused: bool = false
var _pb_frame := 0
var _pb_event := 0

func _ready() -> void:
	if session_token == "":
		var c := Crypto.new()
		session_token = c.generate_random_bytes(16).hex_encode()
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func(): connection_failed.emit())
	multiplayer.server_disconnected.connect(func(): disconnected.emit())

func host(port := DEFAULT_PORT, max_clients := 15) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, max_clients)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_server = true
	_wire_match()
	return OK

func join(address: String, port := DEFAULT_PORT) -> Error:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address, port)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	is_server = false
	return OK

func _exit_tree() -> void:
	close()

func close() -> void:
	if multiplayer.multiplayer_peer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = null

## Local clock in simulation time (physics ticks), the same base as the server's stamps;
## in a running game it advances in real time, under test it follows the fast-forward.
func _now() -> float:
	return Engine.get_physics_frames() / 120.0

func _connected() -> bool:
	return multiplayer.multiplayer_peer != null and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED

## Server: peers that have loaded the current match (they get snapshots and events).
func _ready_peers() -> Array:
	return peers.keys().filter(func(id): return peers[id].ready == battle.match_index)

# ---- server: connection and matches --------------------------------------------------

func _on_peer_connected(_id: int) -> void:
	pass  # wait for its hello

func _on_peer_disconnected(id: int) -> void:
	if not is_server:
		return
	var info: Dictionary = peers.get(id, {})
	peers.erase(id)
	if not peer_aircraft.has(id):
		return
	# A bot takes over the aircraft (the pilot keeps their place in the results); the
	# player gets it back if they reconnect within RECONNECT_GRACE.
	var ac: Aircraft = peer_aircraft[id]
	peer_aircraft.erase(id)
	if is_instance_valid(ac) and ac.can_fight():
		battle.add_bot(ac)
		if info.get("token", "") != "":
			_left[info.token] = {"aircraft": ac, "team": ac.team, "match": battle.match_index, "time": _now()}
	_broadcast_event("%s left the battle" % info.get("name", "A player"))
	print("net: peer %d left; a bot flies %s" % [id, ac.name])

## Client -> server: join with a name, the protocol version, the password and a token
## that identifies the player if they reconnect.
@rpc("any_peer", "reliable")
func _hello(pname: String, protocol: int, pw: String, token: String, invite: String) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if peers.has(id):
		return
	var address := peer_address(id)
	if address in battle.server_cfg.load_bans():
		_refuse(id, "You are banned from this server.")
		return
	if protocol != PROTOCOL:
		_refuse(id, "The server runs a different game version (protocol %d, yours %d)." % [PROTOCOL, protocol])
		return
	if battle.server_cfg.password != "" and pw != battle.server_cfg.password:
		_refuse(id, "Wrong password.")
		return
	var clean := clean_text(pname, 24)
	if clean == "":
		clean = "Pilot %d" % (peers.size() + 1)
	var invited: Dictionary = {}
	if matchmade:
		invited = match_tokens.get(invite, {})
		if battle.world == null or invited.is_empty() or (invited.used_by != "" and invited.used_by != token):
			_refuse(id, "This battle is for players sent by the official matchmaking.")
			return
		invited.used_by = token
		clean = invited.name
	peers[id] = {"name": clean, "team": _team_for_new_peer(), "ready": -1, "flown": -1, "queue": [],
		"token": token.left(64), "address": address, "buckets": {}}
	if not invited.is_empty():
		peers[id].team = invited.team
		peers[id].fixed = invited.aircraft
	# Back within the grace period: the same team, and the aircraft back from the bot.
	var back: Dictionary = _left.get(peers[id].token, {})
	if not back.is_empty() and back.match == battle.match_index and is_instance_valid(back.aircraft) and back.aircraft.can_fight():
		peers[id].team = back.team
		peers[id].flown = back.match
		peers[id].rejoin = back.aircraft
	_left.erase(peers[id].token)
	_server_info.rpc_id(id, _info_for(id))
	print("net: %s (peer %d, %s) connected, team %d" % [clean, id, address, peers[id].team])

func peer_address(id: int) -> String:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet and enet.get_peer(id):
		return enet.get_peer(id).get_remote_address()
	return ""

## Token buckets per peer and kind of message. Returns false if the peer sends too fast.
const RATES := {"req": [20.0, 40.0], "chat": [0.6, 4.0], "input": [240.0, 480.0]}   # per s, burst
func _allow(id: int, kind: String) -> bool:
	if not peers.has(id):
		return kind == "req"
	var b: Dictionary = peers[id].buckets
	var rate: Array = RATES[kind]
	var now := _now()   # simulation time (real time on a running server)
	var bucket: Array = b.get(kind, [rate[1], now])
	bucket[0] = minf(rate[1], bucket[0] + (now - bucket[1]) * rate[0])
	bucket[1] = now
	b[kind] = bucket
	if bucket[0] < 1.0:
		return false
	bucket[0] -= 1.0
	return true

## Too many messages: drop the peer.
func _flood(id: int) -> void:
	if peers.has(id) and not peers[id].get("kicked", false):
		peers[id].kicked = true
		_refuse(id, "Disconnected: too many messages.")

## Between matches: move players so the teams differ by at most one human.
func _balance_teams() -> void:
	var n := [0, 0]
	if not battle._opts.spectate:
		n[0] += 1
	for p: Dictionary in peers.values():
		n[p.team] += 1
	var ids := peers.keys()
	ids.reverse()   # move the most recent joiners
	for id: int in ids:
		if absi(n[0] - n[1]) <= 1:
			break
		var big := 0 if n[0] > n[1] else 1
		if peers[id].team == big:
			peers[id].team = 1 - big
			n[big] -= 1
			n[1 - big] += 1

func _team_for_new_peer() -> int:
	var n := [0, 0]
	if not battle._opts.spectate:
		n[0] += 1   # the host's own player flies on team 0
	for p: Dictionary in peers.values():
		n[p.team] += 1
	return 0 if n[0] <= n[1] else 1

func _refuse(id: int, reason: String) -> void:
	_refused.rpc_id(id, reason)
	print("net: refused peer %d: %s" % [id, reason])
	get_tree().create_timer(0.5).timeout.connect(func():
		if multiplayer.multiplayer_peer and is_server and id in multiplayer.get_peers():
			multiplayer.multiplayer_peer.disconnect_peer(id))

func _info_for(id: int) -> Dictionary:
	var cfg: ServerConfig = battle.server_cfg
	var team: int = peers[id].team
	var fixed: Variant = peers[id].get("fixed")
	return {"name": cfg.name, "motd": cfg.motd, "manifest": Content.manifest(),
		"map": battle.world.spec.id, "rules": battle.rules.to_config(), "match": battle.match_index,
		"over": battle.rules.over, "team": team, "aircraft": [fixed] if fixed else cfg.allowed_aircraft(team),
		"spawn_delay": 0.0 if fixed else cfg.spawn_delay}

## Called by the battle when a new match has been built: connect to its signals and send
## every player the new map.
## Official battle server: the match is over; everyone goes back to the menu.
func close_match(reason: String) -> void:
	for id: int in peers.keys():
		_refuse(id, reason)
	peers.clear()
	peer_aircraft.clear()
	_left.clear()

func server_match_started() -> void:
	peer_aircraft.clear()
	_last_damage.clear()
	_left.clear()
	_balance_teams()
	_wire_match()
	for id: int in peers:
		peers[id].ready = -1
		_server_info.rpc_id(id, _info_for(id))

func _wire_match() -> void:
	var rules: MatchRules = battle.rules
	if rules == null:
		return
	rules.event.connect(_broadcast_event)
	rules.match_over.connect(_send_match_over)
	for u: GroundUnit in rules.ground_units:
		var index := rules.ground_units.find(u)
		u.destroyed.connect(func(_u, _a): _send_ground_destroyed(index))
	battle.world.get_node("Projectiles").hit.connect(_on_server_hit)

func _send_match_over(result: Dictionary) -> void:
	for id in _ready_peers():
		_match_over.rpc_id(id, result, _pilot_rows())

func _send_ground_destroyed(index: int) -> void:
	for id in _ready_peers():
		_ground_destroyed.rpc_id(id, index)

func _broadcast_event(text: String) -> void:
	for id in _ready_peers():
		_event.rpc_id(id, text)

## Client -> server: the current match's map is loaded.
@rpc("any_peer", "reliable")
func _match_ready(index: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not is_server or not peers.has(id):
		return
	if not _allow(id, "req"):
		_flood(id)
		return
	if index != battle.match_index or battle.rules == null:
		return
	peers[id].ready = index
	var rejoin: Variant = peers[id].get("rejoin")
	peers[id].erase("rejoin")
	var all := []
	for a: Aircraft in battle.rules.pilots:
		if is_instance_valid(a) and a != rejoin:
			all.append(_describe(a))
	var can_spawn: bool = not battle.rules.over and peers[id].flown != index
	_welcome.rpc_id(id, all, battle.rules.ground_units.map(func(u): return u.is_destroyed), can_spawn)
	if rejoin is Aircraft and is_instance_valid(rejoin) and rejoin.can_fight():
		var ac: Aircraft = rejoin
		for c in ac.get_children():
			if c is BotController:
				battle.bots.erase(c)
				c.queue_free()
		peer_aircraft[id] = ac
		_add_aircraft.rpc_id(id, _describe(ac), true)
		_broadcast_event("%s is back" % peers[id].name)
		print("net: %s rejoined and flies %s again" % [peers[id].name, ac.name])

## Client -> server: fly this aircraft in the current match (once per match).
@rpc("any_peer", "reliable")
func _request_spawn(spec_id: String, index: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not is_server or not peers.has(id):
		return
	if not _allow(id, "req"):
		_flood(id)
		return
	var p: Dictionary = peers[id]
	if battle.rules == null or index != battle.match_index or p.ready != index or p.flown == index or battle.rules.over:
		return
	var allowed: Array = [p.fixed] if p.has("fixed") else battle.server_cfg.allowed_aircraft(p.team)
	if not spec_id in allowed:
		spec_id = allowed[0]
	p.flown = index
	var ac: Aircraft = battle.spawn_network_player(id, p.name, spec_id, p.team)
	peer_aircraft[id] = ac
	var d := _describe(ac)
	for other in _ready_peers():
		_add_aircraft.rpc_id(other, d, other == id)
	_broadcast_event("%s joined the battle" % p.name)
	print("net: %s (peer %d) flies a %s on team %d" % [p.name, id, spec_id, p.team])

## Server: an aircraft left the match without being lost (a bot made room).
func aircraft_removed(ac: Aircraft) -> void:
	if not is_server:
		return
	for id in _ready_peers():
		_remove_aircraft.rpc_id(id, String(ac.name))

## Client -> server: send this content pack.
@rpc("any_peer", "reliable")
func _request_pack(pack_id: String) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not is_server or not peers.has(id):
		return
	if not _allow(id, "req"):
		_flood(id)
		return
	if not Content.packs.has(pack_id):
		return
	var queue: Array = peers[id].queue
	if not queue.is_empty():
		return   # one pack at a time
	for f: Array in ContentTransfer.read_pack(Content.packs[pack_id].dir):
		var bytes: PackedByteArray = f[1]
		var offset := 0
		while true:
			queue.append([pack_id, f[0], offset, bytes.slice(offset, offset + ContentTransfer.CHUNK)])
			offset += ContentTransfer.CHUNK
			if offset >= bytes.size():
				break
	queue.append([pack_id])   # end marker
	print("net: sending pack %s to peer %d (%d chunks)" % [pack_id, id, queue.size() - 1])

func _send_chunks() -> void:
	for id: int in peers:
		var queue: Array = peers[id].queue
		for k in CHUNKS_PER_TICK:
			if queue.is_empty():
				break
			var c: Array = queue.pop_front()
			if c.size() == 1:
				_pack_end.rpc_id(id, c[0])
			else:
				_pack_chunk.rpc_id(id, c[0], c[1], c[2], c[3])

func _describe(a: Aircraft) -> Dictionary:
	var info: Dictionary = battle.rules.pilots[a]
	return {"name": String(a.name), "id": _id_of(a), "spec": a.spec.id, "team": a.team, "pilot": info.name,
		"state": _state(a), "destroyed": a.destroyed, "crashed": a.crashed}

# ---- chat, scores, administration ----------------------------------------------------

const CHAT_MAX := 120

## Sends a chat line (client: to the server; host: handled here; "/command" from the host
## runs a console command).
func send_chat(text: String, team_only: bool) -> void:
	if is_server:
		_chat_from(1, text, team_only)
	elif _connected():
		_chat_request.rpc_id(1, text.left(CHAT_MAX), team_only)

@rpc("any_peer", "reliable")
func _chat_request(text: String, team_only: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not is_server or not peers.has(id):
		return
	if not _allow(id, "chat"):
		_chat.rpc_id(id, "Server", false, "Slow down - chat is limited to a few lines at a time.")
		return
	_chat_from(id, text, team_only)

static func clean_text(text: String, max_len := CHAT_MAX) -> String:
	var out := ""
	for ch in text.left(max_len):
		if ch.unicode_at(0) >= 32 and ch.unicode_at(0) != 127:
			out += ch
	return out.strip_edges()

func _chat_from(id: int, text: String, team_only: bool) -> void:
	var clean := clean_text(text)
	if clean == "":
		return
	if id == 1:
		if clean.begins_with("/"):
			battle.hud.chat_line("Server", false, console_command(clean.substr(1)))
			return
	var from: String = player_name if id == 1 else peers[id].name
	var team: int = 0 if id == 1 else peers[id].team
	for p in _ready_peers():
		if not team_only or peers[p].team == team:
			_chat.rpc_id(p, from, team_only, clean)
	if not battle._opts.spectate and (not team_only or team == 0):
		battle.hud.chat_line(from, team_only, clean)
	print("chat: %s%s: %s" % ["[team %d] " % team if team_only else "", from, clean])

@rpc("authority", "reliable")
func _chat(from: String, team_only: bool, text: String) -> void:
	battle.hud.chat_line(from, team_only, clean_text(text, 200))

func _send_scores() -> void:
	var rows := _pilot_rows()
	for id in _ready_peers():
		_scores.rpc_id(id, rows)

@rpc("authority", "reliable")
func _scores(rows: Array) -> void:
	if battle.rules == null:
		return
	_apply_rows(rows)

func _apply_rows(rows: Array) -> void:
	var rules: MatchRules = battle.rules
	for r: Array in rows:
		var ac := battle.world.get_node_or_null(NodePath(r[0])) as Aircraft
		if ac and rules.pilots.has(ac):
			rules.pilots[ac].kills = r[1]
			rules.pilots[ac].ground_kills = r[2]
			rules.pilots[ac].score = r[3]
			rules.pilots[ac].alive = r[4]

func _find_peer(who: String) -> int:
	for id: int in peers:
		if str(id) == who or String(peers[id].name).to_lower() == who.to_lower():
			return id
	return 0

## Server administration (the dedicated server's console, or "/..." in the host's chat).
## Returns the reply text.
func console_command(line: String) -> String:
	var parts := line.strip_edges().split(" ", false, 1)
	if parts.is_empty():
		return ""
	var cmd := parts[0].to_lower()
	var arg := parts[1].strip_edges() if parts.size() > 1 else ""
	if battle.world == null and cmd in ["status", "players", "next", "map"]:
		return "idle: waiting for a match from the matchmaker"
	match cmd:
		"status", "players":
			var out := PackedStringArray(["map %s, match %d, %d players, %s left" % [battle.world.spec.id, battle.match_index, peers.size(), _clock(battle.rules.time_left)]])
			for id: int in peers:
				var p: Dictionary = peers[id]
				out.append("  %d  %-20s team %d  %s  %s" % [id, p.name, p.team, p.address, "flying" if peer_aircraft.has(id) else "-"])
			return "\n".join(out)
		"kick", "ban":
			var id := _find_peer(arg)
			if id == 0:
				return "no player \"%s\"" % arg
			if cmd == "ban":
				battle.server_cfg.add_ban(peers[id].address)
			var who: String = peers[id].name
			_refuse(id, "You were %s by the server." % ("banned" if cmd == "ban" else "kicked"))
			_broadcast_event("%s was %s" % [who, "banned" if cmd == "ban" else "kicked"])
			return "%s %s" % [who, "banned" if cmd == "ban" else "kicked"]
		"unban":
			return "unbanned %s" % arg if battle.server_cfg.remove_ban(arg) else "%s is not banned" % arg
		"say":
			for id in _ready_peers():
				_chat.rpc_id(id, "Server", false, clean_text(arg))
			battle.hud.chat_line("Server", false, clean_text(arg))
			return "said: " + arg
		"next", "map":
			if cmd == "map":
				if not Content.has_map(arg):
					return "unknown map \"%s\" (%s)" % [arg, ", ".join(Content.map_ids())]
				battle.next_map_override = arg
			battle.rules.time_left = 0.0
			return "ending the match; next map %s" % (arg if cmd == "map" else battle.server_cfg.map_after(battle.world.spec.id))
		"help":
			return "commands: status, kick <name|id>, ban <name|id>, unban <address>, say <text>, next, map <id>, quit"
		"quit":
			get_tree().quit()
			return "bye"
	return "unknown command \"%s\" (try help)" % cmd

static func _clock(t: float) -> String:
	return "%d:%02d" % [int(maxf(t, 0.0)) / 60, int(maxf(t, 0.0)) % 60]

# ---- client: connection, content, matches --------------------------------------------

func _on_connected() -> void:
	connected.emit()
	battle.hud.message = "Connected, waiting for the server ..."
	_hello.rpc_id(1, player_name, PROTOCOL, password, session_token, join_token)

@rpc("authority", "reliable")
func _refused(reason: String) -> void:
	battle.hud.message = reason
	close()
	refused.emit(reason)

## Server -> client: who the server is, its packs, the current map and our team.
@rpc("authority", "reliable")
func _server_info(info: Dictionary) -> void:
	server_info = info
	_sync_content()

func _sync_content() -> void:
	var manifest: Array = server_info.get("manifest", [])
	if not (Content.server_session and manifest == _active_manifest):
		var res := Content.activate_manifest(manifest)
		if res.error != "":
			_fail(res.error)
			return
		if not res.missing.is_empty():
			if not allow_downloads:
				_fail("The server uses content you don't have (%s), and downloads are off." % ", ".join(res.missing.map(func(e): return e.id)))
				return
			_pending_packs = res.missing
			_request_next_pack()
			return
		_active_manifest = manifest
	_enter_match()

func _request_next_pack() -> void:
	var entry: Dictionary = _pending_packs.pop_front()
	var err := _transfer.begin(entry)
	if err != "":
		_fail(err)
		return
	battle.hud.message = "Downloading %s (%d KB) ..." % [entry.id, int(entry.bytes) / 1024]
	_request_pack.rpc_id(1, entry.id)

@rpc("authority", "reliable", "call_remote", TRANSFER_CHANNEL)
func _pack_chunk(pack_id: String, rel: String, offset: int, data: PackedByteArray) -> void:
	if _transfer.entry.get("id") != pack_id:
		return
	var err := _transfer.add_chunk(rel, offset, data)
	if err != "":
		_fail(err)
		return
	battle.hud.message = "Downloading %s ... %d %%" % [pack_id, roundi(_transfer.progress() * 100.0)]

@rpc("authority", "reliable", "call_remote", TRANSFER_CHANNEL)
func _pack_end(pack_id: String) -> void:
	if _transfer.entry.get("id") != pack_id:
		return
	var err := _transfer.finish()
	if err != "":
		_fail(err)
		return
	print("net: downloaded pack %s" % pack_id)
	if not _pending_packs.is_empty():
		_request_next_pack()
	else:
		_sync_content()

func _fail(reason: String) -> void:
	battle.hud.message = reason
	push_warning("net: " + reason)
	close()

## Build the server's current map and tell the server we're ready for it.
func _enter_match() -> void:
	_match_index = server_info.match
	_own_name = ""
	_buffers.clear()
	_names_by_id.clear()
	_has_clock = false
	battle.match_index = _match_index
	battle.start_match(server_info.map, server_info.rules, true)
	if server_info.over:
		battle.hud.message = "Results are up; the next battle starts soon"
	_match_ready.rpc_id(1, _match_index)

@rpc("authority", "reliable")
func _welcome(all: Array, ground_destroyed: Array, can_spawn: bool) -> void:
	for d: Dictionary in all:
		_spawn_replica(d)
	for i in mini(ground_destroyed.size(), battle.rules.ground_units.size()):
		if ground_destroyed[i]:
			_mark_ground_destroyed(i)
	print("net: in the battle on %s; %d aircraft" % [server_info.map, all.size()])
	if can_spawn:
		battle.choose_aircraft(server_info.team, server_info.aircraft, server_info.spawn_delay, server_info.motd)
	else:
		battle.player_team = server_info.get("team", 0)
		battle.spectate_next()
		battle.hud.message = "You have flown in this battle; the next one starts after the results"

## Client -> server via the spawn screen.
func request_spawn(spec_id: String) -> void:
	if _connected() and not is_server:
		_request_spawn.rpc_id(1, spec_id, _match_index)

@rpc("authority", "reliable")
func _add_aircraft(d: Dictionary, own: bool) -> void:
	if own:
		_own_name = d.name
	_spawn_replica(d)

@rpc("authority", "reliable")
func _remove_aircraft(aircraft_name: String) -> void:
	var ac := battle.world.get_node_or_null(NodePath(aircraft_name)) as Aircraft
	if ac == null:
		return
	battle.rules.unregister_aircraft(ac)
	_buffers.erase(StringName(aircraft_name))
	ac.queue_free()

func _spawn_replica(d: Dictionary) -> void:
	var world: Node = battle.world
	_names_by_id[int(d.get("id", 0))] = d.name
	if world.has_node(NodePath(d.name)):
		return
	var own: bool = d.name == _own_name
	var ac := Aircraft.create(battle.load_spec(d.spec), "chase")
	ac.name = d.name
	ac.team = d.team
	ac.replica = true
	ac.ground_height_func = battle.world.ground_height
	world.add_child(ac)
	var s: Array = d.state
	ac.start_in_air(s[0], Vector3.FORWARD, 100.0)
	_apply_state(ac, s, true)
	if not own:
		ac.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		ac.freeze = true
	battle.rules.register_aircraft(ac, d.pilot, own)
	if d.destroyed:
		ac.damage.mark_destroyed("")
	if d.crashed:
		ac.apply_crash(0.0)
	if own:
		battle.attach_player(ac)

# ---- per tick ------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not playback.is_empty():
		_playback_step(delta)
		return
	if recording:
		_record_tick()
	if not _connected():
		return
	# Clients poll every physics tick, not only once per rendered frame: when a slow machine
	# runs several physics steps per frame, snapshots would otherwise arrive in clumps. (The
	# server keeps the engine's per-frame poll: polling inside its physics step broke the
	# damage-change bookkeeping.)
	if not is_server:
		multiplayer.poll()
	_release_simulated()
	_tick += 1
	if is_server:
		_send_chunks()
		if _tick % 240 == 0 and battle.rules != null:
			_send_scores()
			for token: String in _left.keys():
				if _now() - float(_left[token].time) > RECONNECT_GRACE:
					_left.erase(token)
		if _tick % SNAPSHOT_EVERY == 0 and battle.rules != null:
			var targets := _ready_peers()
			if not targets.is_empty():
				var snap := _build_snapshot(_tick / 120.0, 1 if _tick % DAMAGE_EVERY == 0 else 0)
				for id in targets:
					_snapshot.rpc_id(id, snap, peers[id].get("seq", 0))
	elif battle.rules != null:
		_send_input()
		_update_replicas()

## Position, rotation, velocity, angular velocity, throttle, flags.
## Flags: 1 destroyed, 2 crashed, 4 firing, 8 gear down.
func _state(a: Aircraft) -> Array:
	var flags := (1 if a.destroyed else 0) | (2 if a.crashed else 0) | (4 if a.pilot.fire_primary else 0) | (8 if a.gear.down else 0)
	return [a.global_position, a.global_basis.get_rotation_quaternion(), a.linear_velocity, a.angular_velocity, a.pilot.throttle, flags]

## Short numeric id of an aircraft on the wire (also in replays).
func _id_of(a: Aircraft) -> int:
	if not a.has_meta("net_id"):
		_next_net_id = (_next_net_id % 65000) + 1
		a.set_meta("net_id", _next_net_id)
	return a.get_meta("net_id")

## damage_mode: 0 none, 1 aircraft whose damage changed (and all every 2 s), 2 all.
func _build_snapshot(time: float, damage_mode: int) -> PackedByteArray:
	var rules: MatchRules = battle.rules
	var planes := []
	var refresh := damage_mode == 2 or (damage_mode == 1 and _tick % 240 < SNAPSHOT_EVERY * 3)
	for a: Aircraft in rules.pilots:
		if not is_instance_valid(a):
			continue
		var id := _id_of(a)
		var entry := [id, _state(a)]
		if damage_mode > 0:
			var d := a.damage.export_state()
			if refresh or _last_damage.get(id) != d:
				entry.append(d)
				if damage_mode == 1:
					_last_damage[id] = d
		planes.append(entry)
	return Wire.encode_snapshot(time, rules.time_left, rules.tickets[0], rules.tickets[1], battle.match_index, planes)

func _send_input() -> void:
	var own := _own_aircraft()
	if own == null:
		return
	_input_seq += 1
	_sent_at[_input_seq % 256] = [_input_seq, _now()]
	_pilot_input.rpc_id(1, Wire.encode_input(_input_seq, own.pilot))

## Client -> server, every tick, unreliable: the newest input wins.
@rpc("any_peer", "unreliable_ordered")
func _pilot_input(b: PackedByteArray) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if not _allow(id, "input"):
		_flood(id)
		return
	if _simulate(_pilot_input_from.bind(id, b)):
		return
	_pilot_input_from(id, b)

func _pilot_input_from(id: int, b: PackedByteArray) -> void:
	var ac: Aircraft = peer_aircraft.get(id)
	if ac == null or not is_instance_valid(ac) or b.size() != Wire.INPUT_SIZE or not peers.has(id):
		return
	var seq := b.decode_u32(0)
	if seq <= int(peers[id].get("seq", 0)):
		return   # older than one already applied
	peers[id].seq = seq
	Wire.decode_input(b, ac.pilot)

@rpc("authority", "unreliable_ordered")
func _snapshot(b: PackedByteArray, ack: int) -> void:
	if _simulate(_snapshot_received.bind(b, ack)):
		return
	_snapshot_received(b, ack)

func _snapshot_received(b: PackedByteArray, ack: int) -> void:
	var s := Wire.decode_snapshot(b)
	if s.is_empty():
		return
	var sent: Variant = _sent_at.get(ack % 256)
	if sent != null and sent[0] == ack:
		var sample: float = _now() - float(sent[1])
		rtt = sample if rtt <= 0.0 else lerpf(rtt, sample, 0.1)
	_apply_snapshot(s)

func _apply_snapshot(s: Array) -> void:
	if battle.rules == null or s[5] != _match_index:
		return   # not in a match yet, or a late snapshot of the previous one
	var server_time: float = s[0]
	if _has_clock and server_time <= _server_time and playback.is_empty():
		return   # arrived out of order
	var now := _now()
	var offset := server_time - now
	_clock_offset = offset if not _has_clock else lerpf(_clock_offset, offset, 0.05)
	_has_clock = true
	_server_time = server_time
	var rules: MatchRules = battle.rules
	rules.time_left = s[1]
	rules.tickets[0] = s[2]
	rules.tickets[1] = s[3]
	var world: Node = battle.world
	for entry: Array in s[4]:
		var aname: Variant = _names_by_id.get(entry[0])
		if aname == null:
			continue
		var ac := world.get_node_or_null(NodePath(aname)) as Aircraft
		if ac == null:
			continue
		var state: Array = entry[1]
		if entry.size() > 2:
			ac.damage.import_state(entry[2])
		var flags: int = state[5]
		if flags & 1 and not ac.destroyed:
			ac.damage.mark_destroyed("")
		if flags & 2 and not ac.crashed:
			ac.apply_crash(0.0)
		if String(ac.name) == _own_name:
			_reconcile(ac, state)
		else:
			var buf: Array = _buffers.get(ac.name, [])
			buf.append([server_time, state])
			while buf.size() > 16:
				buf.pop_front()
			_buffers[ac.name] = buf

## Test aid: delay, jitter and drop received unreliable messages (inputs on the server,
## snapshots on the client) as a real network would. Returns true if the message was
## queued or dropped instead of handled now.
func _simulate(handler: Callable) -> bool:
	if sim_delay <= 0.0 and sim_loss <= 0.0:
		return false
	if randf() < sim_loss:
		return true
	_sim_queue.append([_now() + sim_delay + randf() * sim_jitter, handler])
	return true

func _release_simulated() -> void:
	if _sim_queue.is_empty():
		return
	var now := _now()
	var keep := []
	var due := []
	for q: Array in _sim_queue:
		(due if q[0] <= now else keep).append(q)
	_sim_queue = keep
	due.sort_custom(func(x, y): return x[0] < y[0])
	for q: Array in due:
		(q[1] as Callable).call()

func _own_aircraft() -> Aircraft:
	if _own_name == "":
		return null
	return battle.world.get_node_or_null(NodePath(_own_name)) as Aircraft

## Pull the locally simulated own aircraft toward the server's (older) state.
func _reconcile(ac: Aircraft, s: Array) -> void:
	if ac.crashed:
		return
	# The state is one way old when it arrives, and the server applied our input one way
	# late: our aircraft is a full round trip ahead of it.
	var latency := rtt if rtt > 0.0 else 0.1
	var server_pos: Vector3 = s[0] + (s[2] as Vector3) * latency
	var err := server_pos - ac.global_position
	if err.length() > SNAP_DISTANCE:
		_apply_state(ac, s, true)
		ac.global_position = server_pos
		return
	ac.global_position += err * CORRECTION
	ac.linear_velocity += ((s[2] as Vector3) - ac.linear_velocity) * CORRECTION
	var q: Quaternion = ac.global_basis.get_rotation_quaternion()
	ac.global_basis = Basis(q.slerp(s[1], CORRECTION))

func _apply_state(ac: Aircraft, s: Array, teleport: bool) -> void:
	ac.global_transform = Transform3D(Basis(s[1] as Quaternion), s[0])
	ac.linear_velocity = s[2]
	ac.angular_velocity = s[3]
	ac.pilot.throttle = s[4]
	var flags: int = s[5]
	ac.pilot.fire_primary = flags & 4 != 0
	ac.pilot.gear_down = flags & 8 != 0
	if teleport:
		ac.reset_physics_interpolation()

## Remote aircraft: interpolate the buffered snapshots INTERP_DELAY behind.
func _update_replicas() -> void:
	if not _has_clock:
		return
	var t := _now() + _clock_offset - INTERP_DELAY
	for key: StringName in _buffers:
		var ac := battle.world.get_node_or_null(NodePath(key)) as Aircraft
		var buf: Array = _buffers[key]
		if ac == null or buf.is_empty() or ac.crashed:
			continue
		var a: Array = buf[0]
		var b: Array = buf[buf.size() - 1]
		for i in range(buf.size() - 1):
			if buf[i][0] <= t and buf[i + 1][0] >= t:
				a = buf[i]
				b = buf[i + 1]
				break
		var sa: Array = a[1]
		var sb: Array = b[1]
		var span: float = b[0] - a[0]
		var f := clampf((t - a[0]) / span, 0.0, 1.0) if span > 1e-4 else 1.0
		var pos: Vector3 = (sa[0] as Vector3).lerp(sb[0], f)
		if t > b[0]:
			# Ran out of snapshots: extrapolate briefly.
			pos = (sb[0] as Vector3) + (sb[2] as Vector3) * minf(t - b[0], 0.25)
		var rot: Quaternion = (sa[1] as Quaternion).slerp(sb[1], f)
		ac.global_transform = Transform3D(Basis(rot), pos)
		ac.linear_velocity = (sa[2] as Vector3).lerp(sb[2], f)
		var flags: int = sb[5]
		ac.pilot.fire_primary = flags & 4 != 0
		ac.pilot.throttle = sb[4]
		ac.pilot.gear_down = flags & 8 != 0

# ---- events --------------------------------------------------------------------------

@rpc("authority", "reliable")
func _event(text: String) -> void:
	if not is_server and battle.rules != null:
		battle.hud.feed(text)

func _on_server_hit(target: Node, attacker: Node, _at: Vector3) -> void:
	for id: int in peer_aircraft.keys():
		if peer_aircraft[id] == attacker and (target is Aircraft or target is GroundUnit):
			_hit_confirm.rpc_id(id)

@rpc("authority", "reliable")
func _hit_confirm() -> void:
	battle.hud.show_hit()

@rpc("authority", "reliable")
func _ground_destroyed(index: int) -> void:
	_mark_ground_destroyed(index)

func _mark_ground_destroyed(index: int) -> void:
	var units: Array = battle.rules.ground_units
	if index >= 0 and index < units.size():
		var u: GroundUnit = units[index]
		if not u.is_destroyed:
			u.hp = 0.0
			u.on_bullet_hit(0, Guns.get_preset("mg17"), 0.0, null, u.global_position)

func _pilot_rows() -> Array:
	var rows := []
	for a: Aircraft in battle.rules.pilots:
		var p: Dictionary = battle.rules.pilots[a]
		rows.append([String(a.name), p.kills, p.ground_kills, p.score, p.alive])
	return rows

@rpc("authority", "reliable")
func _match_over(result: Dictionary, rows: Array) -> void:
	var rules: MatchRules = battle.rules
	if rules == null:
		return
	_apply_rows(rows)
	rules.over = true
	rules.result = result
	rules.match_over.emit(result)

# ---- replays -------------------------------------------------------------------------

## Authoritative side (offline or server): start recording the battle.
func start_recording() -> void:
	recording = true
	_rec_header = []
	for a: Aircraft in battle.rules.pilots:
		_rec_header.append(_describe(a))
	_rec_frames.clear()
	_rec_events.clear()
	var rules: MatchRules = battle.rules
	rules.event.connect(func(t): _rec_events.append([_rec_time(), "event", t]))
	for u: GroundUnit in rules.ground_units:
		var index := rules.ground_units.find(u)
		u.destroyed.connect(func(_u, _a): _rec_events.append([_rec_time(), "ground", index]))

func _rec_time() -> float:
	return Engine.get_physics_frames() / 120.0

func _record_tick() -> void:
	if Engine.get_physics_frames() % REPLAY_EVERY != 0:
		return
	# Aircraft that joined since the start (network players) are announced once.
	for a: Aircraft in battle.rules.pilots:
		if not _rec_header.any(func(d): return d.name == String(a.name)) and not _rec_events.any(func(e): return e[1] == "add" and e[2].name == String(a.name)):
			_rec_events.append([_rec_time(), "add", _describe(a)])
	_rec_frames.append(_build_snapshot(_rec_time(), 2))

func save_replay(path := "") -> String:
	if _rec_frames.is_empty():
		return ""
	DirAccess.make_dir_recursive_absolute("user://replays")
	if path == "":
		path = "user://replays/%s.replay" % Time.get_datetime_string_from_system().replace(":", "-")
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return ""
	f.store_var({"version": REPLAY_VERSION, "header": _rec_header, "events": _rec_events,
		"frames": _rec_frames, "map": battle.world.spec.id})
	f.close()
	return path

static func load_replay(path: String) -> Dictionary:
	var f := FileAccess.open_compressed(path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD)
	if f == null:
		return {}
	var d = f.get_var()
	f.close()
	if not (d is Dictionary) or d.get("version", 0) != REPLAY_VERSION:
		return {}
	return d

static func latest_replay() -> String:
	var dir := DirAccess.open("user://replays")
	if dir == null:
		return ""
	var files := Array(dir.get_files()).filter(func(f): return f.ends_with(".replay"))
	if files.is_empty():
		return ""
	files.sort()
	return "user://replays/" + files[files.size() - 1]

## Viewer side: play a loaded replay through the client code path.
func start_playback(data: Dictionary) -> void:
	playback = data
	_own_name = ""
	for d: Dictionary in data.header:
		_spawn_replica(d)
	_pb_frame = 0
	_pb_event = 0
	var first: Array = Wire.decode_snapshot(data.frames[0])
	playback_time = first[0]
	_match_index = first[5]
	_has_clock = false

func playback_length() -> Vector2:
	if not playback.has("_length"):
		var a: Array = Wire.decode_snapshot(playback.frames[0])
		var b: Array = Wire.decode_snapshot(playback.frames[playback.frames.size() - 1])
		playback["_length"] = Vector2(a[0], b[0])
	return playback["_length"]

func _playback_step(delta: float) -> void:
	if playback_paused:
		return
	playback_time += delta * playback_speed
	# Hold at the end (no extrapolation past the last recorded frame).
	var end_time := playback_length().y + INTERP_DELAY
	if playback_time >= end_time:
		if playback_time - delta * playback_speed < end_time:
			battle.hud.flash("End of replay - Esc for the menu")
		playback_time = end_time
	var events: Array = playback.events
	while _pb_event < events.size() and events[_pb_event][0] <= playback_time:
		var e: Array = events[_pb_event]
		match e[1]:
			"event":
				battle.hud.feed(e[2])
			"ground":
				_mark_ground_destroyed(e[2])
			"add":
				_spawn_replica(e[2])
		_pb_event += 1
	var frames: Array = playback.frames
	while _pb_frame < frames.size():
		var s: Array = Wire.decode_snapshot(frames[_pb_frame])
		if s[0] > playback_time + INTERP_DELAY:
			break
		_snapshot_local(s)
		_pb_frame += 1
	_clock_offset = playback_time - _now()
	_update_replicas()

## The same handling as a received snapshot, with the playback clock as "now".
func _snapshot_local(s: Array) -> void:
	_apply_snapshot(s)
	_clock_offset = playback_time - _now()
	_has_clock = true
