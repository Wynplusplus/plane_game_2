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
## by half the round trip; large errors snap. Damage, crashes and kills only ever come from
## the server (the client's rounds are cosmetic).
##
## The node must sit at the same path below the multiplayer root on both sides (the battle
## scene's "Net" child).

signal connected
signal connection_failed
signal disconnected

const PROTOCOL := 2              # bump when the messages change; clients must match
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
var password: String = ""             # client: sent with the hello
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
var _transfer := ContentTransfer.new()
var _pending_packs: Array = []
var _active_manifest: Array = []
# Replays: the authoritative side records the snapshots it sends anyway (10 Hz, with
# damage) plus joins, events and ground kills; playback feeds them through the client path.
const REPLAY_EVERY := 12
const REPLAY_VERSION := 2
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
	# A bot takes over the aircraft (the pilot keeps their place in the results).
	var ac: Aircraft = peer_aircraft[id]
	peer_aircraft.erase(id)
	if is_instance_valid(ac) and ac.can_fight():
		battle.add_bot(ac)
	_broadcast_event("%s left the battle" % info.get("name", "A player"))
	print("net: peer %d left; a bot flies %s" % [id, ac.name])

## Client -> server: join with a name, the protocol version and the password.
@rpc("any_peer", "reliable")
func _hello(pname: String, protocol: int, pw: String) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if peers.has(id):
		return
	if protocol != PROTOCOL:
		_refuse(id, "The server runs a different game version (protocol %d, yours %d)." % [PROTOCOL, protocol])
		return
	if battle.server_cfg.password != "" and pw != battle.server_cfg.password:
		_refuse(id, "Wrong password.")
		return
	var clean := pname.strip_edges().left(24)
	if clean == "":
		clean = "Pilot %d" % (peers.size() + 1)
	peers[id] = {"name": clean, "team": _team_for_new_peer(), "ready": -1, "flown": -1, "queue": []}
	_server_info.rpc_id(id, _info_for(id))
	print("net: %s (peer %d) connected, team %d" % [clean, id, peers[id].team])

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
		if multiplayer.multiplayer_peer and is_server:
			multiplayer.multiplayer_peer.disconnect_peer(id))

func _info_for(id: int) -> Dictionary:
	var cfg: ServerConfig = battle.server_cfg
	var team: int = peers[id].team
	return {"name": cfg.name, "motd": cfg.motd, "manifest": Content.manifest(),
		"map": battle.world.spec.id, "rules": battle.rules.to_config(), "match": battle.match_index,
		"over": battle.rules.over, "team": team, "aircraft": cfg.allowed_aircraft(team),
		"spawn_delay": cfg.spawn_delay}

## Called by the battle when a new match has been built: connect to its signals and send
## every player the new map.
func server_match_started() -> void:
	peer_aircraft.clear()
	_wire_match()
	for id: int in peers:
		peers[id].ready = -1
		_server_info.rpc_id(id, _info_for(id))

func _wire_match() -> void:
	var rules: MatchRules = battle.rules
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
	if not is_server or not peers.has(id) or index != battle.match_index:
		return
	peers[id].ready = index
	var all := []
	for a: Aircraft in battle.rules.pilots:
		if is_instance_valid(a):
			all.append(_describe(a))
	var can_spawn: bool = not battle.rules.over and peers[id].flown != index
	_welcome.rpc_id(id, all, battle.rules.ground_units.map(func(u): return u.is_destroyed), can_spawn)

## Client -> server: fly this aircraft in the current match (once per match).
@rpc("any_peer", "reliable")
func _request_spawn(spec_id: String, index: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not is_server or not peers.has(id):
		return
	var p: Dictionary = peers[id]
	if index != battle.match_index or p.ready != index or p.flown == index or battle.rules.over:
		return
	var allowed: Array = battle.server_cfg.allowed_aircraft(p.team)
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
	if not is_server or not peers.has(id) or not Content.packs.has(pack_id):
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
	return {"name": String(a.name), "spec": a.spec.id, "team": a.team, "pilot": info.name,
		"state": _state(a), "destroyed": a.destroyed, "crashed": a.crashed}

# ---- client: connection, content, matches --------------------------------------------

func _on_connected() -> void:
	connected.emit()
	battle.hud.message = "Connected, waiting for the server ..."
	_hello.rpc_id(1, player_name, PROTOCOL, password)

@rpc("authority", "reliable")
func _refused(reason: String) -> void:
	battle.hud.message = reason
	close()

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
		battle.hud.message = "You have flown in this battle; the next one starts after the results"
		_watch_someone()

## Client -> server via the spawn screen.
func request_spawn(spec_id: String) -> void:
	if _connected() and not is_server:
		_request_spawn.rpc_id(1, spec_id, _match_index)

## Without an own aircraft, the camera follows a team mate (or anyone).
func _watch_someone() -> void:
	for ac: Aircraft in battle.rules.pilots:
		if is_instance_valid(ac) and ac.team == server_info.get("team", 0):
			battle.hud.aircraft = ac
			battle.rig.target = ac
			battle.rig.reset_to(-ac.global_basis.z, true)
			return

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
		ac.shot_down.connect(func(_a, _b, _c): _after_death())
		ac.crashed_into_ground.connect(func(_a, _s): _after_death())

func _after_death() -> void:
	get_tree().create_timer(4.0).timeout.connect(func():
		if is_instance_valid(battle) and battle.rules and not battle.rules.over:
			battle.hud.message = "One life per battle: watching your team until the next one")

# ---- per tick ------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not playback.is_empty():
		_playback_step(delta)
		return
	if recording:
		_record_tick()
	if not _connected():
		return
	_tick += 1
	if is_server:
		_send_chunks()
		if _tick % SNAPSHOT_EVERY == 0 and battle.rules != null:
			var targets := _ready_peers()
			if not targets.is_empty():
				var snap := _build_snapshot(_tick % DAMAGE_EVERY == 0)
				for id in targets:
					_snapshot.rpc_id(id, snap)
	elif battle.rules != null:
		_send_input()
		_update_replicas()

## Position, rotation, velocity, angular velocity, throttle, flags.
## Flags: 1 destroyed, 2 crashed, 4 firing, 8 gear down.
func _state(a: Aircraft) -> Array:
	var flags := (1 if a.destroyed else 0) | (2 if a.crashed else 0) | (4 if a.pilot.fire_primary else 0) | (8 if a.gear.down else 0)
	return [a.global_position, a.global_basis.get_rotation_quaternion(), a.linear_velocity, a.angular_velocity, a.pilot.throttle, flags]

func _build_snapshot(with_damage: bool) -> Array:
	var rules: MatchRules = battle.rules
	var planes := []
	for a: Aircraft in rules.pilots:
		if not is_instance_valid(a):
			continue
		var entry := [String(a.name), _state(a)]
		if with_damage:
			entry.append(a.damage.export_state())
		planes.append(entry)
	return [_tick / 120.0, rules.time_left, rules.tickets[0], rules.tickets[1], planes, battle.match_index]

func _send_input() -> void:
	var own := _own_aircraft()
	if own == null:
		return
	var p := own.pilot
	_pilot_input.rpc_id(1, [p.mouse_aim, p.aim_dir, p.aim_active, p.pitch, p.yaw, p.roll, p.throttle, p.flaps, p.gear_down, p.brake, p.fire_primary, p.fire_secondary])

## Client -> server, every tick, unreliable: the newest input wins.
@rpc("any_peer", "unreliable_ordered")
func _pilot_input(v: Array) -> void:
	if not is_server:
		return
	var ac: Aircraft = peer_aircraft.get(multiplayer.get_remote_sender_id())
	if ac == null or not is_instance_valid(ac) or v.size() != 12:
		return
	var p := ac.pilot
	p.mouse_aim = v[0]
	var aim: Vector3 = v[1]
	p.aim_dir = aim.normalized() if aim.length() > 0.1 else p.aim_dir
	p.aim_active = v[2]
	p.pitch = clampf(v[3], -1, 1)
	p.yaw = clampf(v[4], -1, 1)
	p.roll = clampf(v[5], -1, 1)
	p.throttle = clampf(v[6], 0, 1.1)
	p.flaps = clampf(v[7], 0, 1)
	p.gear_down = v[8]
	p.brake = clampf(v[9], 0, 1)
	p.fire_primary = v[10]
	p.fire_secondary = v[11]

@rpc("authority", "unreliable_ordered")
func _snapshot(s: Array) -> void:
	if battle.rules == null or (s.size() > 5 and s[5] != _match_index):
		return   # not in a match yet, or a late snapshot of the previous one
	var now := _now()
	var server_time: float = s[0]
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
		var ac := world.get_node_or_null(NodePath(entry[0])) as Aircraft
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
			while buf.size() > 12:
				buf.pop_front()
			_buffers[ac.name] = buf

func _own_aircraft() -> Aircraft:
	if _own_name == "":
		return null
	return battle.world.get_node_or_null(NodePath(_own_name)) as Aircraft

## Pull the locally simulated own aircraft toward the server's (older) state.
func _reconcile(ac: Aircraft, s: Array) -> void:
	if ac.crashed:
		return
	var latency := 0.05
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet and enet.get_peer(1):
		latency = enet.get_peer(1).get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME) / 2000.0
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
	for r: Array in rows:
		var ac := battle.world.get_node_or_null(NodePath(r[0])) as Aircraft
		if ac and rules.pilots.has(ac):
			rules.pilots[ac].kills = r[1]
			rules.pilots[ac].ground_kills = r[2]
			rules.pilots[ac].score = r[3]
			rules.pilots[ac].alive = r[4]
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
	var snap := _build_snapshot(true)
	snap[0] = _rec_time()
	_rec_frames.append(var_to_bytes(snap))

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
	var first: Array = bytes_to_var(data.frames[0])
	playback_time = first[0]
	_match_index = first[5] if first.size() > 5 else -1
	_has_clock = false

func playback_length() -> Vector2:
	if not playback.has("_length"):
		var a: Array = bytes_to_var(playback.frames[0])
		var b: Array = bytes_to_var(playback.frames[playback.frames.size() - 1])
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
		var s: Array = bytes_to_var(frames[_pb_frame])
		if s[0] > playback_time + INTERP_DELAY:
			break
		_snapshot_local(s)
		_pb_frame += 1
	_clock_offset = playback_time - _now()
	_update_replicas()

## The same handling as a received snapshot, with the playback clock as "now".
func _snapshot_local(s: Array) -> void:
	_snapshot(s)
	_clock_offset = playback_time - _now()
	_has_clock = true
