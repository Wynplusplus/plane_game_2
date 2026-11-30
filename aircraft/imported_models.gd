class_name ImportedModels
extends RefCounted
## Aircraft models the player imported from their own IL-2 Sturmovik 1946 install
## (ui/model_import.gd runs the exporter into user://il2_models/). Purely visual: flight,
## collision and damage always come from the aircraft's data file, so a battle is the same
## with or without imported models, and nothing is sent over the network.
##
## index.json (written by the exporter): {"aircraft": [{"class", "name", "file", "flyable",
## "nodes", "hooks"}, ...]}. Models are glTF with -Z forward and +Y up (our axes).

const DEFAULT_DIR := "user://il2_models"
## Where the models are: DEFAULT_DIR unless a test sets `override_dir` (a static var with an
## initializer would be reset on first use, so the override starts empty).
static var override_dir: String

static func folder() -> String:
	return override_dir if override_dir != "" else DEFAULT_DIR

static var _index: Dictionary = {}       # class (lower case) -> entry
static var _loaded := false
## file -> PackedScene. A GLTFState can only generate its scene once (a second call returns
## empty nodes), so the first scene is packed and every aircraft instances a copy.
static var _scenes: Dictionary = {}

static func reload_index() -> void:
	_index.clear()
	_scenes.clear()
	_loaded = true
	var text := FileAccess.get_file_as_string(folder().path_join("index.json"))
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
		reload_index()
	return _index.size()

static func enabled() -> bool:
	var settings: Node = Engine.get_main_loop().root.get_node_or_null("Settings") if Engine.get_main_loop() else null
	return settings == null or settings.get("use_imported_models") != false

static func has_model(il2_class: String) -> bool:
	if il2_class == "":
		return false
	if not _loaded:
		reload_index()
	return _index.has(il2_class.to_lower())

## A fresh instance of the imported model, or null (missing or unreadable file).
static func instantiate(il2_class: String) -> Node3D:
	if not has_model(il2_class):
		return null
	var file: String = _index[il2_class.to_lower()].file
	var packed: PackedScene = _scenes.get(file)
	if packed == null:
		var path := folder().path_join(file)
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if doc.append_from_file(path, state) != OK:
			push_warning("imported models: cannot read " + path)
			_index.erase(il2_class.to_lower())
			return null
		var scene := doc.generate_scene(state)
		if scene == null:
			_index.erase(il2_class.to_lower())
			return null
		_own(scene, scene)
		packed = PackedScene.new()
		if packed.pack(scene) != OK:
			scene.free()
			_index.erase(il2_class.to_lower())
			return null
		scene.free()
		_scenes[file] = packed
	return packed.instantiate() as Node3D

static func _own(n: Node, owner: Node) -> void:
	for c in n.get_children():
		c.owner = owner
		_own(c, owner)

## The propeller nodes of an imported model (Prop1_D0, Prop2_D0, ...). Each gets meta
## "spin_axis": its rotation axis in its own frame. The nodes' frames differ between models
## (mostly local Y, sometimes X or Z), but a propeller always turns about the flight direction,
## so the axis is the local one that points most along the model's nose (-Z).
static func propellers(model: Node) -> Array[Node3D]:
	var out: Array[Node3D] = []
	_collect(model, out)
	for p in out:
		p.set_meta("spin_axis", spin_axis(p, model))
	return out

static func spin_axis(prop: Node3D, model: Node) -> Vector3:
	var b := Basis.IDENTITY
	var n: Node = prop
	while n != null and n is Node3D:
		b = (n as Node3D).transform.basis * b
		if n == model:
			break
		n = n.get_parent()
	var best := Vector3.RIGHT
	var best_dot := -1.0
	for axis: Vector3 in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		var d := absf((b * axis).normalized().dot(Vector3.FORWARD))
		if d > best_dot:
			best_dot = d
			best = axis
	return best

static func _collect(n: Node, out: Array[Node3D], discs := false) -> void:
	var nm := String(n.name).to_lower()
	if n is Node3D and nm.ends_with("_d0") and (nm.begins_with("proprot") if discs else (nm.begins_with("prop") and not nm.begins_with("proprot"))):
		out.append(n)
	for c in n.get_children():
		_collect(c, out, discs)

## The spinning-propeller discs (PropRot1_D0, ...): shown instead of the blades at speed.
static func propeller_discs(model: Node) -> Array[Node3D]:
	var out: Array[Node3D] = []
	_collect(model, out, true)
	for d in out:
		d.visible = false
	return out

## Removes all imported models.
static func remove_all() -> void:
	if not DirAccess.dir_exists_absolute(folder()):
		reload_index()
		return
	for f in DirAccess.get_files_at(folder()):
		DirAccess.remove_absolute(folder().path_join(f))
	reload_index()
