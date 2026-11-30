class_name ModelImport
extends Node
## Installs aircraft models from the player's own IL-2 Sturmovik 1946 install.
##
## Plane Game 2 ships no IL-2 files. This runs the OpenIL2 exporter (`il2 export-aircraft`,
## a separate GPL program, downloaded on request and checked against a pinned SHA-256) on the
## player's install; the exported models go to user://il2_models/ and never leave this
## computer: they're only used for drawing, never sent to other players or servers.

signal progress(text: String, count: int)
signal finished(ok: bool, text: String)

const TOOL_VERSION := "tools-v0.3.0"
const TOOL_BASE := "https://github.com/Wynplusplus/open1946_enhanced/releases/download/"
const TOOLS := {
	"Linux": {"file": "il2-linux-x86_64", "sha256": "73d625825eebe24521a0ed348aeeb13c3f79fefa450d69eeaf42b74c581591c2"},
	"Windows": {"file": "il2-windows-x86_64.exe", "sha256": "b77e943a10e773dee56d19ea145ce0ab0262c5b6b92ce01766e27f638bbe6630"},
}
const TOOL_DIR := "user://tools"

var _http: HTTPRequest
var _pid := -1
var _pipe: FileAccess
var _err_pipe: FileAccess
var _buffer := ""
var _count := 0
var _last_line := ""

func _ready() -> void:
	_http = HTTPRequest.new()
	_http.timeout = 120.0
	add_child(_http)

## Likely install folders on this computer (GOG via Heroic or Galaxy, Steam).
static func candidates() -> Array[String]:
	var home := OS.get_environment("HOME")
	var out: Array[String] = []
	var list: Array[String] = []
	if OS.get_name() == "Windows":
		for drive in ["C:", "D:"]:
			list.append_array([drive + "/GOG Games/IL-2 Sturmovik 1946", drive + "/Program Files (x86)/GOG Galaxy/Games/IL-2 Sturmovik 1946",
				drive + "/Program Files (x86)/Steam/steamapps/common/IL-2 Sturmovik 1946", drive + "/Program Files (x86)/Ubisoft/IL-2 Sturmovik 1946"])
	else:
		list.append_array([home + "/Games/Heroic/IL-2 Sturmovik 1946", home + "/Games/IL-2 Sturmovik 1946", home + "/GOG Games/IL-2 Sturmovik 1946",
			home + "/.local/share/Steam/steamapps/common/IL-2 Sturmovik 1946", home + "/.steam/steam/steamapps/common/IL-2 Sturmovik 1946",
			home + "/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common/IL-2 Sturmovik 1946"])
	for p in list:
		if is_install(p):
			out.append(p)
	return out

## An IL-2 1946 install folder holds its .SFS archives at the top level.
static func is_install(path: String) -> bool:
	if path == "" or not DirAccess.dir_exists_absolute(path):
		return false
	for f in DirAccess.get_files_at(path):
		if f.to_lower() == "files.sfs":
			return true
	return false

static func tool_info() -> Dictionary:
	return TOOLS.get(OS.get_name(), {})

static func tool_path() -> String:
	var info := tool_info()
	return ProjectSettings.globalize_path(TOOL_DIR.path_join(info.get("file", "il2"))) if not info.is_empty() else ""

static func _sha256(path: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	while not f.eof_reached():
		ctx.update(f.get_buffer(65536))
	return ctx.finish().hex_encode()

## The exporter is present and matches the pinned checksum.
static func tool_ready() -> bool:
	var info := tool_info()
	return not info.is_empty() and FileAccess.file_exists(tool_path()) and _sha256(tool_path()) == info.sha256

## Downloads the exporter (the player agreed on the page).
func download_tool() -> void:
	var info := tool_info()
	if info.is_empty():
		finished.emit(false, "The importer is only available for Linux and Windows.")
		return
	DirAccess.make_dir_recursive_absolute(TOOL_DIR)
	_http.download_file = tool_path()
	progress.emit("Downloading the importer ...", 0)
	_http.request_completed.connect(func(result, code, _h, _b):
		if result != HTTPRequest.RESULT_SUCCESS or code != 200:
			finished.emit(false, "Download failed (%s)." % (("HTTP %d" % code) if result == HTTPRequest.RESULT_SUCCESS else "network error"))
			return
		if _sha256(tool_path()) != info.sha256:
			DirAccess.remove_absolute(tool_path())
			finished.emit(false, "The downloaded importer did not match its checksum and was deleted.")
			return
		if OS.get_name() != "Windows":
			OS.execute("chmod", ["+x", tool_path()])
		finished.emit(true, "Importer ready."), CONNECT_ONE_SHOT)
	_http.request(TOOL_BASE + TOOL_VERSION + "/" + info.file)

## Runs the exporter on `install` into user://il2_models (replacing earlier imports).
func run(install: String) -> void:
	if not is_install(install):
		finished.emit(false, "That folder is not an IL-2 Sturmovik 1946 install (no files.SFS).")
		return
	if not tool_ready():
		finished.emit(false, "The importer is missing; download it first.")
		return
	ImportedModels.remove_all()
	var out := ProjectSettings.globalize_path(ImportedModels.folder())
	DirAccess.make_dir_recursive_absolute(out)
	# Exactly the classes the game's aircraft name (including ones only AI flies in the
	# player's IL-2 version, and aircraft from content packs).
	var args := ["--root", install, "export-aircraft", "--out", out]
	var seen := {}
	for id: String in Content.aircraft_ids():
		var cls := Content.aircraft(id).il2_class
		if cls != "" and not seen.has(cls):
			seen[cls] = true
			args.append_array(["--class", cls])
	var r := OS.execute_with_pipe(tool_path(), args, false)
	if r.is_empty():
		finished.emit(false, "Could not start the importer.")
		return
	_pid = r.pid
	_pipe = r.stdio
	_err_pipe = r.stderr
	_count = 0
	_buffer = ""
	progress.emit("Importing ...", 0)

func running() -> bool:
	return _pid > 0

func _process(_delta: float) -> void:
	if _pid <= 0:
		return
	_read(_pipe)
	_read(_err_pipe)
	if not OS.is_process_running(_pid):
		_read(_pipe)
		var code := OS.get_process_exit_code(_pid)
		_pid = -1
		ImportedModels.reload_index()
		var n := ImportedModels.count()
		if code == 0 and n > 0:
			finished.emit(true, "Imported %d aircraft models." % n)
		else:
			finished.emit(false, "The import failed: %s" % (_last_line if _last_line != "" else "exit code %d" % code))

func _read(pipe: FileAccess) -> void:
	if pipe == null:
		return
	var chunk := pipe.get_buffer(65536)
	if chunk.is_empty():
		return
	_buffer += chunk.get_string_from_utf8()
	var lines := _buffer.split("\n")
	_buffer = lines[lines.size() - 1]
	for i in lines.size() - 1:
		var line := lines[i].strip_edges()
		if line == "":
			continue
		_last_line = line
		if line.begins_with("exported "):
			_count += 1
			progress.emit("Imported %d: %s" % [_count, line.trim_prefix("exported ")], _count)
