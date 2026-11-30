extends TestCase
## R1: content packs (aircraft, maps and guns as validated data).

const TMP := "user://test_packs"

func _write_pack(name: String, files: Dictionary) -> String:
	var dir := TMP.path_join(name)
	for f: String in files:
		DirAccess.make_dir_recursive_absolute(dir.path_join(f).get_base_dir())
		var v: Variant = files[f]
		if v is Image:
			(v as Image).save_png(dir.path_join(f))
		else:
			var fa := FileAccess.open(dir.path_join(f), FileAccess.WRITE)
			fa.store_string(v if v is String else JSON.stringify(v))
			fa.close()
	return dir

func _cleanup() -> void:
	_rm(TMP)
	Content.reload_packs()

func _rm(path: String) -> void:
	for d in DirAccess.get_directories_at(path):
		_rm(path.path_join(d))
	for f in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)

func test_core_pack_loads_cleanly() -> void:
	Content.reload_packs()
	note("packs %s, %d aircraft, maps %s" % [Content.packs.keys(), Content.aircraft_ids().size(), Content.map_ids()])
	var core_errors := Content.errors.filter(func(e: String): return e.begins_with("core") or e.begins_with("res://"))
	check(core_errors.is_empty(), "core pack errors: %s" % [core_errors])
	check(Content.packs.has("core"), "no core pack")
	for id in ["spitfire_mk5", "bf109_f4", "p51d"]:
		check(Content.has_aircraft(id), "missing aircraft " + id)
	check(Content.has_map("coast") and Content.has_map("valley"), "missing maps")
	check(Content.packs.core.aircraft.size() >= 240, "core roster incomplete: %d aircraft" % Content.packs.core.aircraft.size())
	for id: String in SAMPLE_AIRCRAFT:
		check(Content.has_aircraft(id), "sample aircraft missing: " + id)
	for id in Content.packs.core.aircraft:
		var e := Content.aircraft(id).plane_elo
		check(e >= 0 and e <= 100, "%s plane elo %d outside 0-100" % [id, e])
	check(Content.packs.core.hash.length() == 64 and Content.packs.core.hash == Content.pack_hash("res://content/core"), "hash not stable")

func test_every_aircraft_round_trips() -> void:
	for id in Content.aircraft_ids():
		var s := Content.aircraft(id)
		var errs: Array[String] = []
		var back := AircraftSpec.from_dict(s.to_dict(), errs)
		check(back != null and JSON.stringify(back.to_dict()) == JSON.stringify(s.to_dict()), "%s does not round-trip: %s" % [id, errs])
		check(Content.aircraft(id) != Content.aircraft(id), "aircraft() must return a fresh spec")

func test_coast_map_matches_the_original() -> void:
	var file := Content.map("coast")
	var original := MapSpec.new()
	var a := file.to_dict()
	var b := original.to_dict()
	a.erase("description")
	b.erase("description")
	check(JSON.stringify(a) == JSON.stringify(b), "coast.json differs from the built-in defaults")
	var t1 := TerrainWorld.new(file)
	var t2 := TerrainWorld.new()
	var worst := 0.0
	for k in 50:
		var p := Vector3(-15000 + k * 600.0, 0, 7000 - k * 280.0)
		worst = maxf(worst, absf(t1.ground_height(p) - t2.ground_height(p)))
	check(worst == 0.0, "terrain differs by %.3f m" % worst)
	t1.free()
	t2.free()

func test_valley_map_is_consistent() -> void:
	var t := TerrainWorld.new(Content.map("valley"))
	tree.root.add_child(t)
	world = t
	await tree.physics_frame
	await tree.physics_frame
	var space := t.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var worst := 0.0
	var highest := 0.0
	for k in 200:
		var x := rng.randf_range(-17000.0, 17000.0)
		var z := rng.randf_range(-17000.0, 17000.0)
		var q := PhysicsRayQueryParameters3D.create(Vector3(x, 5000, z), Vector3(x, -500, z))
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			worst = maxf(worst, absf(hit.position.y - t.ground_height(Vector3(x, 0, z))))
		highest = maxf(highest, t.ground_height(Vector3(x, 0, z)))
	for af in t.airfields:
		var c: Vector3 = af.center
		var dev := 0.0
		for s in range(-6, 7):
			var p: Vector3 = c + (af.heading as Vector3) * s * 100.0
			dev = maxf(dev, absf(t.ground_height(p) - c.y))
		check(dev < 1.0, "airfield %d not flat (%.1f m)" % [af.team, dev])
	note("valley: collision error %.3f m, highest sampled ground %.0f m" % [worst, highest])
	check(worst < 0.5, "collision and ground_height disagree by %.2f m" % worst)
	check(highest > 1000.0, "valley ridges too low (%.0f m)" % highest)

func test_invalid_content_is_rejected() -> void:
	var good := Content.aircraft("spitfire_mk5").to_dict()
	var cases := {
		"unknown field": {"wing_flex": 3},
		"mass out of range": {"mass": 1e9},
		"unknown gun": {"guns": [{"gun": "laser", "pos": [1, 0, 0], "rounds": 10}]},
		"gun outside the aircraft": {"guns": [{"gun": "mg17", "pos": [30, 0, 0], "rounds": 10}]},
		"bad power table": {"power_mil": [[3000, 1000], [1000, 1100]]},
		"wrong type": {"display_name": 5},
		"plane elo above 100": {"plane_elo": 120},
		"plane elo not whole": {"plane_elo": 40.5},
		"bad IL-2 class": {"il2_class": "../../etc"},
	}
	for label: String in cases:
		var d := good.duplicate(true)
		d.merge(cases[label], true)
		var errs: Array[String] = []
		check(AircraftSpec.from_dict(d, errs) == null and not errs.is_empty(), "accepted: " + label)
	var errs2: Array[String] = []
	check(MapSpec.from_dict({"id": "x", "airfields": [{"team": 0}, {"team": 0}]}, errs2) == null, "map without a team-1 airfield accepted")
	errs2.clear()
	check(MapSpec.from_dict({"id": "x", "size": 500000}, errs2) == null, "huge map accepted")
	errs2.clear()
	check(MapSpec.from_dict({"id": "x", "terrain": {"heightmap": "../../etc/passwd.png"}}, errs2) == null, "path in heightmap name accepted")
	# Whole packs: bad JSON is skipped, a duplicate aircraft id is refused.
	_write_pack("broken", {"pack.json": {"id": "broken"}, "aircraft/a.json": "{ not json", "aircraft/spitfire_mk5.json": good})
	Content.reload_packs()
	var pid := Content.load_pack(TMP.path_join("broken"))
	check(pid == "broken", "pack itself should load")
	check(Content.packs.broken.aircraft.is_empty(), "broken files were used")
	check(Content.errors.size() >= 2, "errors not reported: %s" % [Content.errors])
	note("reported: %s" % [Content.errors])
	_cleanup()

func test_pack_adds_gun_aircraft_and_heightmap_map() -> void:
	var spec := Content.aircraft("bf109_f4").to_dict()
	spec.id = "test_fighter"
	spec.display_name = "Test Fighter"
	spec.guns = [{"gun": "test_gun", "pos": [0, 0, -2.5], "rounds": 100}]
	var img := Image.create(65, 65, false, Image.FORMAT_L8)
	for y in 65:
		for x in 65:
			img.set_pixel(x, y, Color.from_hsv(0, 0, float(x) / 64.0))
	var base_map := Content.map("coast").to_dict()
	base_map.id = "ramp"
	base_map.terrain = {"heightmap": "ramp.png", "heightmap_min": 0, "heightmap_max": 1000, "detail_height": 0}
	base_map.sea = {"coast": "none"}
	_write_pack("extra", {
		"pack.json": {"id": "extra", "name": "Extra", "version": "2"},
		"guns/test_gun.json": {"name": "Test 15 mm", "group": "cannon", "caliber": 15, "muzzle_velocity": 850,
			"rpm": 700, "mass": 0.07, "cd": 0.32, "damage": 18, "he": 4, "tracer_every": 4},
		"aircraft/test_fighter.json": spec,
		"maps/ramp.json": base_map,
		"maps/ramp.png": img,
	})
	Content.reload_packs()
	check(Content.load_pack(TMP.path_join("extra")) == "extra", "pack not loaded: %s" % [Content.errors])
	check(Content.has_aircraft("test_fighter"), "aircraft not loaded: %s" % [Content.errors])
	check(Content.has_map("ramp"), "map not loaded: %s" % [Content.errors])
	if not (Content.has_aircraft("test_fighter") and Content.has_map("ramp")):
		_cleanup()
		return
	var t := TerrainWorld.new(Content.map("ramp"))
	var west := t.terrain_height(-15900, 9000)
	var east := t.terrain_height(15900, 9000)
	note("heightmap ramp: west %.0f m, east %.0f m" % [west, east])
	check(west < 50.0 and east > 950.0, "heightmap not applied")
	t.free()
	var ac := spawn(Content.aircraft("test_fighter"), 1500.0, 110.0)
	ac.pilot.fire_primary = true
	for i in 120:
		await tree.physics_frame
	var ammo: Vector2i = ac.weapons.total_ammo("cannon")
	note("pack aircraft fired %d of %d rounds" % [ammo.y - ammo.x, ammo.y])
	check(ammo.x < ammo.y and not ac.crashed, "pack aircraft did not fly and fire")
	check(Content.manifest(["extra"])[0].hash == Content.pack_hash(TMP.path_join("extra")), "manifest hash")
	_cleanup()
