extends TestCase
## Imported models: every aircraft of a type gets a full copy (a GLTFState generates its
## scene only once), and propeller nodes are found. Uses its own folder, never the player's.

const TEST_DIR := "user://test_imported_models"

func test_many_copies_of_one_model() -> void:
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	# A tiny model: a fuselage box with a propeller and its disc, like the exporter writes.
	var root := Node3D.new()
	root.name = "il2_axes"
	var body := MeshInstance3D.new()
	body.name = "CF_D0"
	body.mesh = BoxMesh.new()
	root.add_child(body)
	var prop := MeshInstance3D.new()
	prop.name = "Prop1_D0"
	prop.mesh = BoxMesh.new()
	body.add_child(prop)
	var disc := MeshInstance3D.new()
	disc.name = "PropRot1_D0"
	disc.mesh = QuadMesh.new()
	prop.add_child(disc)
	for n in [body, prop, disc]:
		n.owner = root
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	check(doc.append_from_scene(root, st) == OK, "test model not built")
	check(doc.write_to_filesystem(st, TEST_DIR.path_join("air.TEST.glb")) == OK, "test model not written")
	root.free()
	var f := FileAccess.open(TEST_DIR.path_join("index.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify({"aircraft": [{"class": "air.TEST", "file": "air.TEST.glb"}]}))
	f.close()
	ImportedModels.override_dir = TEST_DIR
	ImportedModels.reload_index()
	note("index has the test model: %s; files %s" % [ImportedModels.has_model("air.TEST"), DirAccess.get_files_at(TEST_DIR)])
	var counts := []
	for i in 3:
		var m := ImportedModels.instantiate("air.TEST")
		check(m != null, "copy %d missing" % i)
		if m == null:
			break
		var meshes := 0
		var stack: Array = [m]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			stack.append_array(n.get_children())
			if n is MeshInstance3D and n.mesh != null:
				meshes += 1
		counts.append(meshes)
		if i == 0:
			var props := ImportedModels.propellers(m)
			check(props.size() == 1 and ImportedModels.propeller_discs(m).size() == 1, "propeller nodes not found")
			if not props.is_empty():
				var axis: Vector3 = props[0].get_meta("spin_axis")
				note("spin axis: %s" % axis)
				# The test model's nodes are unrotated: the flight direction is local Z.
				check(absf(axis.dot(Vector3.BACK)) > 0.99, "spin axis not along the flight direction: %s" % axis)
		m.free()
	note("mesh nodes per copy: %s" % [counts])
	check(counts == [3, 3, 3], "copies of one model differ: %s" % [counts])
	ImportedModels.override_dir = ""
	ImportedModels.reload_index()
	for x in DirAccess.get_files_at(TEST_DIR):
		DirAccess.remove_absolute(TEST_DIR.path_join(x))
	DirAccess.remove_absolute(TEST_DIR)
