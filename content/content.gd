class_name Content
extends RefCounted
## Registry of content packs: aircraft, maps and gun types as data files (JSON, plus PNG
## heightmaps), never code, so a server can hand its packs to clients safely.
##
## A pack is a folder with pack.json and any of aircraft/*.json, maps/*.json (+ .png),
## guns/*.json. Built-in packs live in res://content/, the player's own in user://content/,
## and packs downloaded from servers in user://content_cache/<hash>/ (loaded on demand).
## Everything is validated on load; a bad file is skipped with an error, never half-used.

const FORMAT := 1
const MAX_PACK_BYTES := 32 * 1024 * 1024
const MAX_FILES := 1024
const MAX_JSON_BYTES := 512 * 1024
const MAX_HEIGHTMAP := 1025
const BUILTIN_DIR := "res://content"
const USER_DIR := "user://content"
const CACHE_DIR := "user://content_cache"

## pack id -> {id, name, version, author, description, dir, hash, bytes, aircraft: [], maps: [], guns: [], builtin}
static var packs: Dictionary = {}
static var errors: Array[String] = []
static var _aircraft: Dictionary = {}    # id -> {data: Dictionary, pack: String}
static var _maps: Dictionary = {}        # id -> {spec: MapSpec, pack: String}
static var _loaded := false
## True while the registry holds a server's pack set (client in a network game).
static var server_session := false

static func ensure_loaded() -> void:
	if not _loaded:
		reload_packs()

static func _clear() -> void:
	packs.clear()
	errors.clear()
	_aircraft.clear()
	_maps.clear()
	Guns.extra.clear()
	_loaded = true

## Forgets everything and loads the built-in and the player's packs again.
static func reload_packs() -> void:
	_clear()
	server_session = false
	var dirs: Array[String] = []
	for root: String in [BUILTIN_DIR, USER_DIR]:
		if not DirAccess.dir_exists_absolute(root):
			continue
		var names := Array(DirAccess.get_directories_at(root))
		names.sort()
		if "core" in names:      # core first: other packs may use its gun types
			names.erase("core")
			names.push_front("core")
		for n: String in names:
			dirs.append(root.path_join(n))
	for dir in dirs:
		load_pack(dir)
	for e in errors:
		push_warning("content: " + e)

## Loads one pack folder. Returns the pack id, or "" if the pack itself is unusable
## (single bad files inside a usable pack are skipped and reported in `errors`).
static func load_pack(dir: String) -> String:
	var files := _list_files(dir)
	if files.is_empty():
		errors.append("%s: no pack.json" % dir)
		return ""
	var total := 0
	for f: String in files:
		total += FileAccess.get_file_as_bytes(dir.path_join(f)).size()
	if files.size() > MAX_FILES or total > MAX_PACK_BYTES:
		errors.append("%s: pack too large (%d files, %d bytes)" % [dir, files.size(), total])
		return ""
	var info: Variant = _read_json(dir.path_join("pack.json"))
	if not info is Dictionary:
		errors.append("%s/pack.json: %s" % [dir, info if info is String else "not an object"])
		return ""
	var pid: Variant = info.get("id")
	if not (pid is String and (pid as String).is_valid_identifier() and (pid as String).length() <= 32):
		errors.append("%s/pack.json: id must be a short identifier" % dir)
		return ""
	if packs.has(pid):
		errors.append("%s: pack \"%s\" is already loaded from %s" % [dir, pid, packs[pid].dir])
		return ""
	if int(info.get("format", FORMAT)) > FORMAT:
		errors.append("%s: made for a newer game version (format %s)" % [dir, info.get("format")])
		return ""
	var pack := {"id": pid, "name": str(info.get("name", pid)).left(48), "version": str(info.get("version", "1")).left(16),
		"author": str(info.get("author", "")).left(64), "description": str(info.get("description", "")).left(600),
		"dir": dir, "hash": pack_hash(dir), "bytes": total, "aircraft": [], "maps": [], "guns": [],
		"builtin": dir.begins_with("res://")}
	packs[pid] = pack
	for f: String in files:
		if f.begins_with("guns/") and f.ends_with(".json"):
			_load_gun(pack, f)
	for f: String in files:
		if f.begins_with("aircraft/") and f.ends_with(".json"):
			_load_aircraft(pack, f)
		elif f.begins_with("maps/") and f.ends_with(".json"):
			_load_map(pack, f)
	return pid

static func _load_gun(pack: Dictionary, f: String) -> void:
	var gid := f.get_file().get_basename()
	var d: Variant = _read_json(pack.dir.path_join(f))
	var errs: Array[String] = []
	if not d is Dictionary:
		errs.append(d if d is String else "not an object")
	elif not gid.is_valid_identifier() or Guns.has_preset(gid):
		errs.append("gun id \"%s\" is invalid or already exists" % gid)
	var p := Guns.parse_preset(d, errs) if errs.is_empty() else {}
	if not errs.is_empty():
		_report(pack, f, errs)
		return
	Guns.extra[gid] = p
	pack.guns.append(gid)

static func _load_aircraft(pack: Dictionary, f: String) -> void:
	var d: Variant = _read_json(pack.dir.path_join(f))
	var errs: Array[String] = []
	if not d is Dictionary:
		_report(pack, f, [d if d is String else "not an object"])
		return
	var spec := AircraftSpec.from_dict(d, errs)
	if spec != null and _aircraft.has(spec.id):
		errs.append("aircraft \"%s\" already exists (pack %s)" % [spec.id, _aircraft[spec.id].pack])
	if spec != null and spec.id != f.get_file().get_basename():
		errs.append("id \"%s\" must match the file name" % spec.id)
	if not errs.is_empty():
		_report(pack, f, errs)
		return
	_aircraft[spec.id] = {"data": d, "pack": pack.id}
	pack.aircraft.append(spec.id)

static func _load_map(pack: Dictionary, f: String) -> void:
	var d: Variant = _read_json(pack.dir.path_join(f))
	var errs: Array[String] = []
	if not d is Dictionary:
		_report(pack, f, [d if d is String else "not an object"])
		return
	var m := MapSpec.from_dict(d, errs)
	if m != null:
		m.pack_dir = pack.dir.path_join("maps")
		if _maps.has(m.id):
			errs.append("map \"%s\" already exists (pack %s)" % [m.id, _maps[m.id].pack])
		if m.id != f.get_file().get_basename():
			errs.append("id \"%s\" must match the file name" % m.id)
		if m.heightmap != "":
			var e := check_heightmap(m.pack_dir.path_join(m.heightmap))
			if e != "":
				errs.append(e)
	if not errs.is_empty():
		_report(pack, f, errs)
		return
	_maps[m.id] = {"spec": m, "pack": pack.id}
	pack.maps.append(m.id)

static func _report(pack: Dictionary, f: String, errs: Array) -> void:
	for e: String in errs:
		errors.append("%s/%s: %s" % [pack.id, f, e])

## Loads every pack folder inside `root` (a server's extra content folder).
static func load_dir(root: String) -> void:
	ensure_loaded()
	if not DirAccess.dir_exists_absolute(root):
		errors.append("%s: content folder not found" % root)
		push_warning("content: %s: content folder not found" % root)
		return
	var names := Array(DirAccess.get_directories_at(root))
	names.sort()
	for n: String in names:
		load_pack(root.path_join(n))

## Keeps only the given packs (core always), in their current load order.
static func restrict_to(ids: Array) -> void:
	ensure_loaded()
	if ids.is_empty():
		return
	var dirs: Array[String] = []
	for pid: String in packs:
		if pid == "core" or pid in ids:
			dirs.append(packs[pid].dir)
	activate_dirs(dirs)

## Clears the registry and loads exactly these pack folders, in order.
static func activate_dirs(dirs: Array) -> void:
	_clear()
	for d: String in dirs:
		load_pack(d)
	for e in errors:
		push_warning("content: " + e)

## A local folder holding exactly the pack a manifest entry describes (same id and hash):
## built in, the player's own, or downloaded earlier. "" if there is none.
static func find_local(entry: Dictionary) -> String:
	var pid: String = entry.get("id", "")
	var hash: String = entry.get("hash", "")
	if not pid.is_valid_identifier() or not hash.is_valid_hex_number() or hash.length() != 64:
		return ""
	for dir: String in [BUILTIN_DIR.path_join(pid), USER_DIR.path_join(pid), CACHE_DIR.path_join(hash)]:
		if FileAccess.file_exists(dir.path_join("pack.json")) and pack_hash(dir) == hash:
			return dir
	return ""

## Client joining a server: switch to exactly the server's packs. Returns {"missing":
## [manifest entries to download], "error": text}. Nothing changes unless all are present.
static func activate_manifest(manifest: Array) -> Dictionary:
	var dirs: Array[String] = []
	var missing := []
	for entry: Variant in manifest:
		if not entry is Dictionary:
			return {"missing": [], "error": "bad content list from the server"}
		var dir := find_local(entry)
		if dir == "":
			if DirAccess.dir_exists_absolute(BUILTIN_DIR.path_join(str(entry.get("id")))):
				return {"missing": [], "error": "the server runs a different game version (pack \"%s\" differs)" % entry.get("id")}
			missing.append(entry)
		else:
			dirs.append(dir)
	if not missing.is_empty():
		return {"missing": missing, "error": ""}
	activate_dirs(dirs)
	server_session = true
	for entry: Dictionary in manifest:
		if not packs.has(entry.id):
			return {"missing": [], "error": "pack \"%s\" from the server is invalid: %s" % [entry.id, "; ".join(errors)]}
	return {"missing": [], "error": ""}

## Back to the player's own content after a network game.
static func restore_local() -> void:
	if server_session or not _loaded:
		reload_packs()

# ---- queries ----------------------------------------------------------------------------

static func aircraft_ids() -> Array[String]:
	ensure_loaded()
	var out: Array[String] = []
	for pid: String in packs:
		for id: String in packs[pid].aircraft:
			out.append(id)
	return out

static func has_aircraft(id: String) -> bool:
	ensure_loaded()
	return _aircraft.has(id)

## A fresh AircraftSpec (callers may modify it). Unknown ids fall back to the first aircraft.
static func aircraft(id: String) -> AircraftSpec:
	ensure_loaded()
	if not _aircraft.has(id):
		push_warning("content: unknown aircraft \"%s\"" % id)
		id = aircraft_ids()[0]
	var errs: Array[String] = []
	return AircraftSpec.from_dict(_aircraft[id].data, errs)

static func aircraft_pack(id: String) -> String:
	ensure_loaded()
	return _aircraft[id].pack if _aircraft.has(id) else ""

static func map_ids() -> Array[String]:
	ensure_loaded()
	var out: Array[String] = []
	for pid: String in packs:
		for id: String in packs[pid].maps:
			out.append(id)
	return out

static func has_map(id: String) -> bool:
	ensure_loaded()
	return _maps.has(id)

static func map(id: String) -> MapSpec:
	ensure_loaded()
	if not _maps.has(id):
		push_warning("content: unknown map \"%s\"" % id)
		id = map_ids()[0]
	return _maps[id].spec

## Manifest of the loaded packs, as a server announces it: [{id, version, hash, bytes}].
static func manifest(pack_ids: Array = []) -> Array:
	ensure_loaded()
	var out := []
	for pid: String in packs:
		if pack_ids.is_empty() or pid in pack_ids:
			var p: Dictionary = packs[pid]
			out.append({"id": pid, "version": p.version, "hash": p.hash, "bytes": p.bytes})
	return out

# ---- files ------------------------------------------------------------------------------

## Relative paths of the pack's data files (pack.json, *.json, maps/*.png), sorted; empty
## if there is no pack.json. Other files are ignored (and not sent to clients).
static func _list_files(dir: String) -> Array[String]:
	var out: Array[String] = []
	if not FileAccess.file_exists(dir.path_join("pack.json")):
		return out
	out.append("pack.json")
	for sub: String in ["aircraft", "guns", "maps"]:
		if not DirAccess.dir_exists_absolute(dir.path_join(sub)):
			continue
		for f: String in DirAccess.get_files_at(dir.path_join(sub)):
			if f.ends_with(".json") or (sub == "maps" and f.ends_with(".png")):
				out.append(sub + "/" + f)
	out.sort()
	return out

static func pack_files(dir: String) -> Array[String]:
	return _list_files(dir)

## SHA-256 over the pack's data files (paths and contents), so client and server can tell
## whether they have the same pack.
static func pack_hash(dir: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for f in _list_files(dir):
		ctx.update(f.to_utf8_buffer())
		ctx.update(PackedByteArray([0]))
		var bytes := FileAccess.get_file_as_bytes(dir.path_join(f))
		ctx.update(var_to_bytes(bytes.size()))
		ctx.update(bytes)
	return ctx.finish().hex_encode()

## Parsed JSON, or an error message (String) if the file is missing, too big or invalid.
static func _read_json(path: String) -> Variant:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return "missing or empty"
	if bytes.size() > MAX_JSON_BYTES:
		return "file too large"
	var json := JSON.new()
	if json.parse(bytes.get_string_from_utf8()) != OK:
		return "JSON error on line %d: %s" % [json.get_error_line(), json.get_error_message()]
	return json.data

## Checks a heightmap's PNG header (size) before decoding it; "" if fine.
static func check_heightmap(path: String) -> String:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.size() < 24 or bytes.slice(1, 4).get_string_from_ascii() != "PNG":
		return "heightmap %s: missing or not a PNG" % path.get_file()
	var w := (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19]
	var h := (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23]
	if w < 2 or h < 2 or w > MAX_HEIGHTMAP or h > MAX_HEIGHTMAP:
		return "heightmap %s: %dx%d, must be 2..%d pixels per side" % [path.get_file(), w, h, MAX_HEIGHTMAP]
	return ""

## Decoded heightmap (grey, 0..1), or null.
static func load_heightmap(path: String) -> Image:
	if check_heightmap(path) != "":
		return null
	var img := Image.new()
	if img.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) != OK:
		return null
	img.convert(Image.FORMAT_RF)
	return img
