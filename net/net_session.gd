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

const DEFAULT_PORT := 24680
const SNAPSHOT_EVERY := 4        # physics ticks (120 Hz) -> 30 Hz
const DAMAGE_EVERY := 12         # ticks -> 10 Hz
const INTERP_DELAY := 0.1        # s behind the newest snapshot for remote aircraft
const SNAP_DISTANCE := 60.0      # m: own-aircraft error beyond which the client snaps
const CORRECTION := 0.12         # share of the own-aircraft error removed per snapshot

var battle: Node                 # scenes/battle.gd
var is_server: bool = false
var peer_aircraft: Dictionary = {}    # server: peer id -> Aircraft
var player_name: String = "Pilot"
var _tick: int = 0
# Client state.
var _own_name: String = ""
var _buffers: Dictionary = {}         # aircraft name -> Array of [time, state]
var _server_time: float = 0.0
var _clock_offset: float = 0.0        # server time - local time, smoothed
var _has_clock := false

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
	var rules: MatchRules = battle.rules
	rules.event.connect(func(t): _event.rpc(t))
	rules.match_over.connect(func(r): _match_over.rpc(r, _pilot_rows()))
	for u: GroundUnit in rules.ground_units:
		var index := rules.ground_units.find(u)
		u.destroyed.connect(func(_u, _a): _ground_destroyed.rpc(index))
	battle.world.get_node("Projectiles").hit.connect(_on_server_hit)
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

# ---- connection ----------------------------------------------------------------------

func _on_connected() -> void:
	connected.emit()
	_hello.rpc_id(1, player_name, battle._opts.aircraft)

func _on_peer_connected(_id: int) -> void:
	pass  # wait for its hello

func _on_peer_disconnected(id: int) -> void:
	if not is_server or not peer_aircraft.has(id):
		return
	# A bot takes over the aircraft (the pilot keeps their place in the results).
	var ac: Aircraft = peer_aircraft[id]
	peer_aircraft.erase(id)
	if is_instance_valid(ac) and ac.can_fight():
		battle.add_bot(ac)
	_event.rpc("%s left the battle" % battle.rules.pilot_name(ac))
	print("net: peer %d left; a bot flies %s" % [id, ac.name])

## Client -> server: join with a name and an aircraft choice.
@rpc("any_peer", "reliable")
func _hello(pname: String, spec_id: String) -> void:
	if not is_server:
		return
	var id := multiplayer.get_remote_sender_id()
	if peer_aircraft.has(id):
		return
	if not spec_id in battle.AIRCRAFT:
		spec_id = battle.AIRCRAFT[0]
	var ac: Aircraft = battle.spawn_network_player(id, pname.substr(0, 24), spec_id)
	peer_aircraft[id] = ac
	# Everything that exists, to the newcomer; the newcomer, to everyone else.
	var all := []
	for a: Aircraft in battle.rules.pilots:
		all.append(_describe(a))
	_welcome.rpc_id(id, all, String(ac.name), battle.rules.ground_units.map(func(u): return u.is_destroyed))
	for other: int in multiplayer.get_peers():
		if other != id:
			_add_aircraft.rpc_id(other, _describe(ac))
	_event.rpc("%s joined the battle" % pname)
	print("net: %s (peer %d) joined in a %s on team %d" % [pname, id, spec_id, ac.team])

func _describe(a: Aircraft) -> Dictionary:
	var info: Dictionary = battle.rules.pilots[a]
	return {"name": String(a.name), "spec": a.spec.id, "team": a.team, "pilot": info.name,
		"state": _state(a), "destroyed": a.destroyed, "crashed": a.crashed}

# ---- client: world setup -------------------------------------------------------------

@rpc("authority", "reliable")
func _welcome(all: Array, own_name: String, ground_destroyed: Array) -> void:
	_own_name = own_name
	for d: Dictionary in all:
		_spawn_replica(d)
	print("net: joined the server as %s; %d aircraft in the battle" % [own_name, all.size()])
	for i in mini(ground_destroyed.size(), battle.rules.ground_units.size()):
		if ground_destroyed[i]:
			_mark_ground_destroyed(i)

@rpc("authority", "reliable")
func _add_aircraft(d: Dictionary) -> void:
	_spawn_replica(d)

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

# ---- per tick ------------------------------------------------------------------------

func _physics_process(_delta: float) -> void:
	if multiplayer.multiplayer_peer == null or multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return
	_tick += 1
	if is_server:
		if _tick % SNAPSHOT_EVERY == 0 and not multiplayer.get_peers().is_empty():
			_snapshot.rpc(_build_snapshot(_tick % DAMAGE_EVERY == 0))
	else:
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
	return [_tick / 120.0, rules.time_left, rules.tickets[0], rules.tickets[1], planes]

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
	if not is_server:
		battle.hud.feed(text)

func _on_server_hit(target: Node, attacker: Node, _at: Vector3) -> void:
	for id: int in peer_aircraft:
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
