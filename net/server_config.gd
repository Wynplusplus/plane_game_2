class_name ServerConfig
extends RefCounted
## Settings of a hosted or dedicated server, from a ConfigFile (server.cfg) and/or the
## battle options. Every value is checked; bad values fall back to the default with a
## warning. See docs/hosting.md for a commented example.

var name := "Plane Game 2 server"
var port := 24680
var max_players := 16
var password := ""
var motd := ""
## List the server on a master server (the in-game browser's internet list).
var public := false
var master_url := ""
## Banned addresses, one per line (the console's "ban" adds to it).
var ban_file := "user://bans.txt"
## Content packs offered to clients (ids); empty = every loaded pack.
var packs: Array[String] = []
## Extra folder of packs to load on the server (each subfolder is a pack).
var content_dir := ""
var maps: Array[String] = ["coast"]
var team_size := 4                 # aircraft per team; bots fill the places players don't take
var bot_skill := 0.55
var results_time := 20.0           # s the results stay up before the next map
var spawn_delay := 15.0            # s before a client spawns in its chosen aircraft by itself
## Allowed aircraft per team; empty = all.
var aircraft_team0: Array[String] = []
var aircraft_team1: Array[String] = []
var rules := {}                    # tickets, kill_cost, ground_cost, duration_min, marker_range
var warnings: Array[String] = []

const RULE_LIMITS := {"tickets": [100, 100000], "kill_cost": [0, 10000], "ground_cost": [0, 10000],
	"duration_min": [1.0, 180.0], "marker_range": [0.0, 50000.0]}

## Reads a server.cfg. A missing file gives the defaults plus a warning.
static func load_file(path: String) -> ServerConfig:
	var c := ServerConfig.new()
	var f := ConfigFile.new()
	var err := f.load(path)
	if err != OK:
		c.warnings.append("could not read %s (%s); using defaults" % [path, error_string(err)])
		return c
	c.name = c._text(f, "server", "name", c.name, 48)
	c.port = int(c._num(f, "server", "port", c.port, 1024, 65535))
	c.max_players = int(c._num(f, "server", "max_players", c.max_players, 1, 64))
	c.password = c._text(f, "server", "password", "", 64)
	c.motd = c._text(f, "server", "motd", "", 400)
	c.ban_file = c._text(f, "server", "ban_file", c.ban_file, 400)
	c.public = f.get_value("server", "public", false) == true
	c.master_url = c._text(f, "server", "master_url", "", 400)
	c.packs = c._ids(f, "content", "packs")
	c.content_dir = c._text(f, "content", "dir", "", 400)
	var maps := c._ids(f, "match", "maps")
	if not maps.is_empty():
		c.maps = maps
	c.team_size = int(c._num(f, "match", "team_size", c.team_size, 1, 16))
	c.bot_skill = c._num(f, "match", "bot_skill", c.bot_skill, 0.05, 1.0)
	c.results_time = c._num(f, "match", "results_time", c.results_time, 3.0, 300.0)
	c.spawn_delay = c._num(f, "match", "spawn_delay", c.spawn_delay, 0.0, 120.0)
	for k: String in RULE_LIMITS:
		if f.has_section_key("match", k):
			c.rules[k] = c._num(f, "match", k, 0, RULE_LIMITS[k][0], RULE_LIMITS[k][1])
	c.aircraft_team0 = c._ids(f, "aircraft", "team0")
	c.aircraft_team1 = c._ids(f, "aircraft", "team1")
	return c

## Checks names against the loaded content (call after the packs are active).
func validate_content() -> void:
	maps = maps.filter(func(m): return _known(Content.has_map(m), "map", m))
	if maps.is_empty():
		maps = [Content.map_ids()[0]]
	aircraft_team0 = aircraft_team0.filter(func(a): return _known(Content.has_aircraft(a), "aircraft", a))
	aircraft_team1 = aircraft_team1.filter(func(a): return _known(Content.has_aircraft(a), "aircraft", a))

func _known(ok: bool, what: String, id: String) -> bool:
	if not ok:
		warnings.append("unknown %s \"%s\" ignored" % [what, id])
	return ok

func load_bans() -> PackedStringArray:
	var out := PackedStringArray()
	for line in FileAccess.get_file_as_string(ban_file).split("\n"):
		var t := line.strip_edges()
		if t != "" and not t.begins_with("#"):
			out.append(t)
	return out

func add_ban(address: String) -> void:
	var bans := load_bans()
	if address in bans:
		return
	bans.append(address)
	var f := FileAccess.open(ban_file, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(bans) + "\n")

func remove_ban(address: String) -> bool:
	var bans := load_bans()
	var i := bans.find(address)
	if i < 0:
		return false
	bans.remove_at(i)
	var f := FileAccess.open(ban_file, FileAccess.WRITE)
	if f:
		f.store_string("\n".join(bans) + ("\n" if not bans.is_empty() else ""))
	return true

func allowed_aircraft(team: int) -> Array[String]:
	var list := aircraft_team0 if team == 0 else aircraft_team1
	return list.duplicate() if not list.is_empty() else Content.aircraft_ids()

func map_after(current: String) -> String:
	var i := maps.find(current)
	return maps[(i + 1) % maps.size()]

func _num(f: ConfigFile, s: String, k: String, default: float, lo: float, hi: float) -> float:
	if not f.has_section_key(s, k):
		return default
	var v: Variant = f.get_value(s, k)
	if not (v is int or v is float) or float(v) < lo or float(v) > hi:
		warnings.append("[%s] %s: expected a number in %s..%s; using %s" % [s, k, lo, hi, default])
		return default
	return float(v)

func _text(f: ConfigFile, s: String, k: String, default: String, max_len: int) -> String:
	if not f.has_section_key(s, k):
		return default
	var v: Variant = f.get_value(s, k)
	if not (v is String and (v as String).length() <= max_len):
		warnings.append("[%s] %s: expected text up to %d characters" % [s, k, max_len])
		return default
	return v

func _ids(f: ConfigFile, s: String, k: String) -> Array[String]:
	var out: Array[String] = []
	if not f.has_section_key(s, k):
		return out
	var v: Variant = f.get_value(s, k)
	if not v is Array:
		warnings.append("[%s] %s: expected a list like [\"a\", \"b\"]" % [s, k])
		return out
	for x: Variant in v:
		if x is String and (x as String).is_valid_identifier():
			out.append(x)
		else:
			warnings.append("[%s] %s: \"%s\" is not an id" % [s, k, x])
	return out
