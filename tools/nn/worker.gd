extends SceneTree
## Training worker for the neural mouse-aim law (driven by tools/nn/train.py).
##   godot --headless --path . --fixed-fps 120 -s res://tools/nn/worker.gd -- --dir=<abs dir> --id=<n>
## Waits for <dir>/w<n>_<seq>.job (JSON), flies all its episodes at once in one world and
## writes <dir>/w<n>_<seq>.res. Job modes:
##   eval    - episodes [{cand, sc}], cand -1 = the chase law, else a row of params.f32
##   quit

const SPACING := 4000.0
const WARMUP := 0.25

var dir := ""
var wid := 0
var world: Node3D

func _initialize() -> void:
	_main.call_deferred()

func _main() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dir="):
			dir = a.trim_prefix("--dir=")
		elif a.begins_with("--id="):
			wid = int(a.trim_prefix("--id="))
	var settings := root.get_node_or_null("Settings")
	if settings:
		settings.use_imported_models = false
	world = FlatWorld.new()
	root.add_child(world)
	var seq := 0
	while true:
		var job_path := "%s/w%d_%d.job" % [dir, wid, seq]
		while not FileAccess.file_exists(job_path):
			OS.delay_msec(15)
		OS.delay_msec(5)
		var job: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(job_path))
		if job.get("mode", "") == "quit":
			quit()
			return
		var res: Variant = await _run(job)
		var tmp := "%s/w%d_%d.tmp" % [dir, wid, seq]
		var f := FileAccess.open(tmp, FileAccess.WRITE)
		f.store_string(JSON.stringify(res))
		f.close()
		DirAccess.rename_absolute(tmp, "%s/w%d_%d.res" % [dir, wid, seq])
		seq += 1

func _local_dir(b: Basis, off_deg: float, phi_deg: float) -> Vector3:
	var s := deg_to_rad(off_deg)
	var p := deg_to_rad(phi_deg)
	return (b.x * sin(s) * cos(p) + b.y * sin(s) * sin(p) - b.z * cos(s)).normalized()

func _run(job: Dictionary) -> Variant:
	var layers: Array = job.get("layers", [])
	var all_params := PackedFloat32Array()
	var p_count := 0
	if job.has("params_file"):
		all_params = FileAccess.get_file_as_bytes(job.params_file).to_float32_array()
		p_count = NeuralLaw.param_count(layers)
	var eps: Array = job.episodes
	var acs: Array[Aircraft] = []
	var st: Array[Dictionary] = []
	var t_max := 0.0
	for k in eps.size():
		var e: Dictionary = eps[k]
		var sc: Dictionary = e.sc
		var ac := Aircraft.create(Content.aircraft(sc.ac), "chase")
		world.add_child(ac)
		var pos := Vector3((k % 16) * SPACING, float(sc.alt), (k / 16) * SPACING)
		ac.start_in_air(pos, Vector3.FORWARD, float(sc.v))
		if absf(float(sc.bank0)) > 0.01:
			ac.global_basis = Basis(Vector3.FORWARD, deg_to_rad(float(sc.bank0))) * ac.global_basis
		ac.pilot.mouse_aim = true
		ac.pilot.aim_active = true
		ac.pilot.push_boost = true
		ac.pilot.throttle = 1.0
		var assist: InstructorAssist = ac.instructor()
		var cand := int(e.get("cand", -1))
		if cand >= 0:
			ac.pilot.neural_aim = true
			assist.law_mode = "neural"
			assist.neural = NeuralLaw.new()
			assist.neural.layers = layers
			assist.neural.params = all_params.slice(cand * p_count, (cand + 1) * p_count)
		acs.append(ac)
		st.append({"sc": sc, "hold": -ac.global_basis.z, "aim": Vector3.ZERO, "e": 0.0, "du": 0.0, "set": 0.0,
			"t_hit": -1.0, "prev": Vector3.ZERO, "fail": 0.0, "alt0": float(sc.alt), "max_e_after": 0.0})
		t_max = maxf(t_max, float(sc.T))
	var dt := 1.0 / 120.0
	var ticks := int((t_max + WARMUP) / dt)
	for i in ticks:
		var t := i * dt - WARMUP
		for k in acs.size():
			var ac := acs[k]
			var s: Dictionary = st[k]
			var sc: Dictionary = s.sc
			if t < 0.0:
				ac.pilot.aim_dir = s.hold
				continue
			if s.aim == Vector3.ZERO:
				var b := ac.global_basis
				s.aim = _local_dir(b, float(sc.step), float(sc.phi))
				if sc.kind == "track":
					var ax: Vector3 = s.aim.cross(_local_dir(b, 90.0, float(sc.phi2))).normalized()
					if ax.length() < 0.5:
						ax = b.y
					s.axis = ax
			var aim: Vector3 = s.aim
			if sc.kind == "track" and t <= float(sc.T):
				aim = aim.rotated(s.axis, deg_to_rad(float(sc.rate)) * t)
			ac.pilot.aim_dir = aim
			s.cur = aim
		await physics_frame
		if t < 0.0:
			continue
		for k in acs.size():
			var ac := acs[k]
			var s: Dictionary = st[k]
			var sc: Dictionary = s.sc
			if t > float(sc.T) or s.fail > 0.0:
				continue
			if not ac.can_fight() or ac.global_position.y < s.alt0 - 1500.0 or not ac.global_position.is_finite():
				s.fail = 1.0
				continue
			var err := rad_to_deg((-ac.global_basis.z).angle_to(s.cur))
			var out: Vector3 = ac.instructor().control_input
			s.e += err * dt
			s.du += (out - s.prev).length()
			s.prev = out
			if s.t_hit < 0.0 and err < 1.5:
				s.t_hit = t
			if s.t_hit >= 0.0:
				s.max_e_after = maxf(s.max_e_after, err)
			if err < 3.0:
				s.set += dt * (0.1 * absf(rad_to_deg(ac.sideslip_angle)) + (0.03 * absf(rad_to_deg(ac.bank_angle)) if sc.kind == "step" else 0.0)
					+ 0.05 * rad_to_deg(ac.local_angular_velocity.length()) * (1.0 if sc.kind == "step" else 0.0))
	var res := []
	for k in acs.size():
		var s: Dictionary = st[k]
		var sc: Dictionary = s.sc
		var norm := maxf(float(sc.step), 5.0) if sc.kind == "step" else 10.0
		var cost: float = (s.e + 0.3 * s.du + s.set) / norm + 100.0 * s.fail
		res.append({"cost": cost, "e": s.e, "du": s.du, "set": s.set, "fail": s.fail, "t_hit": s.t_hit, "after": s.max_e_after,
			"final": rad_to_deg((-acs[k].global_basis.z).angle_to(s.get("cur", s.hold))) if is_instance_valid(acs[k]) else 999.0})
		acs[k].queue_free()
	await physics_frame
	return res
