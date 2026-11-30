class_name ImportedModels
extends RefCounted
## Aircraft models the player imported from their own IL-2 Sturmovik 1946 install
## (ui/model_import.gd runs the exporter into user://il2_models/). Purely visual: flight,
## collision and damage always come from the aircraft's data file, so a battle is the same
## with or without imported models, and nothing is sent over the network.
##
## index.json (written by the exporter): {"aircraft": [{"class", "name", "file", "flyable",
## "nodes", "hooks"}, ...]}. Models are glTF with -Z forward and +Y up (our axes).

const DIR := "user://il2_models"

static var _index: Dictionary = {}       # class (lower case) -> entry
static var _loaded := false
static var _states: Dictionary = {}      # file -> GLTFState (parsed once, instanced many times)

static func reload() -> void:
	_index.clear()
	_states.clear()
	_loaded = true
	var text := FileAccess.get_file_as_string(DIR.path_join("index.json"))
	if text == "":
		return
	var d: Variant = JSON.parse_string(text)
	if not (d is Dictionary and d.get("aircraft") is Array):
		push_warning("imported models: index.json unreadable")
		return
	for e: Variant in d.aircraft:
		if e is Dictionary and e.get("class") is String and e.get("file") is String:
			var f: String = e.file
			if f.is_valid_filename() and f.ends_with(".glb"):
				_index[(e.class as String).to_lower()] = e

static func count() -> int:
	if not _loaded:
		reload()
	return _index.size()

static func enabled() -> bool:
	var settings: Node = Engine.get_main_loop().root.get_node_or_null("Settings") if Engine.get_main_loop() else null
	return settings == null or settings.get("use_imported_models") != false

static func has_model(il2_class: String) -> bool:
	if il2_class == "":
		return false
	if not _loaded:
		reload()
	return _index.has(il2_class.to_lower())

## A fresh instance of the imported model, or null (missing or unreadable file).
static func instantiate(il2_class: String) -> Node3D:
	if not has_model(il2_class):
		return null
	var file: String = _index[il2_class.to_lower()].file
	var path := DIR.path_join(file)
	var doc := GLTFDocument.new()
	var state: GLTFState = _states.get(file)
	if state == null:
		state = GLTFState.new()
		if doc.append_from_file(path, state) != OK:
			push_warning("imported models: cannot read " + path)
			_index.erase(il2_class.to_lower())
			return null
		_states[file] = state
	var scene := doc.generate_scene(state) as Node3D
	return scene

## The propeller nodes of an imported model (Prop1_D0, Prop2_D0, ...): they turn about their
## local X axis (the game's forward axis before the export's axis conversion).
static func propellers(model: Node) -> Array[Node3D]:
	var out: Array[Node3D] = []
	_collect(model, out)
	return out

static func _collect(n: Node, out: Array[Node3D]) -> void:
	var nm := String(n.name).to_lower()
	if n is Node3D and nm.begins_with("prop") and not nm.begins_with("proprot") and nm.ends_with("_d0"):
		out.append(n)
	for c in n.get_children():
		_collect(c, out)

## Removes all imported models.
static func remove_all() -> void:
	if not DirAccess.dir_exists_absolute(DIR):
		reload()
		return
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(DIR.path_join(f))
	reload()
