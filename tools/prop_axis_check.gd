extends SceneTree
## Checks that every imported propeller spins about the flight direction:
##   godot --headless --path . -s res://tools/prop_axis_check.gd
func _initialize() -> void:
	ImportedModels.reload_index()
	var bad := []
	var n := 0
	for id in Content.aircraft_ids():
		var spec := Content.aircraft(id)
		if not ImportedModels.has_model(spec.il2_class):
			continue
		var v := ModelBuilder.build(spec)
		root.add_child(v)
		for p: Node3D in v.get_meta("propellers", []):
			n += 1
			var axis: Vector3 = p.get_meta("spin_axis")
			var b := Basis.IDENTITY
			var q: Node = p
			while q != null and q is Node3D:
				b = (q as Node3D).transform.basis * b
				q = q.get_parent()
			var world_axis := (b * axis).normalized()
			var along := absf(world_axis.dot(Vector3.FORWARD))
			if along < 0.95:
				bad.append("%s %s axis %s -> world %s (%.2f)" % [id, p.name, axis, world_axis, along])
		v.free()
	for b in bad:
		print("OFF ", b)
	print("propellers %d, not along the flight direction %d" % [n, bad.size()])
	quit()
