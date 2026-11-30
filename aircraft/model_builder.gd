class_name ModelBuilder
extends RefCounted
## Original low-poly aircraft models generated from an AircraftSpec: a lofted fuselage,
## tapered or elliptical wings and tail, canopy, spinner and propeller. Flat-shaded on
## purpose. The physics does not depend on any of this.

const FUSELAGE_PROFILE := [
	Vector2(0.00, 0.10), Vector2(0.03, 0.40), Vector2(0.09, 0.82), Vector2(0.22, 1.0),
	Vector2(0.45, 1.0), Vector2(0.72, 0.62), Vector2(0.92, 0.30), Vector2(1.00, 0.16),
]
const RING_SEGMENTS := 14

## The aircraft's visual: the model imported from the player's IL-2 1946 install when there is
## one (and imported models are switched on), otherwise the built-in placeholder below.
## Meta "propellers": the nodes to spin; "prop_axis": their local spin axis.
static func build(spec: AircraftSpec) -> Node3D:
	if ImportedModels.enabled() and ImportedModels.has_model(spec.il2_class):
		var model := ImportedModels.instantiate(spec.il2_class)
		if model != null:
			var root := Node3D.new()
			root.name = "Visual"
			root.add_child(model)
			root.set_meta("propellers", ImportedModels.propellers(model))
			root.set_meta("prop_discs", ImportedModels.propeller_discs(model))
			root.set_meta("prop_axis", Vector3.RIGHT)
			root.set_meta("imported", true)
			return root
	return build_placeholder(spec)

## Original low-poly model from the spec numbers (always available).
static func build_placeholder(spec: AircraftSpec) -> Node3D:
	var root := Node3D.new()
	root.name = "Visual"
	var paint := StandardMaterial3D.new()
	paint.albedo_color = spec.paint
	paint.roughness = 0.75
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.1, 0.1, 0.1)
	dark.roughness = 0.6
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.45, 0.6, 0.75, 0.55)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.metallic = 0.3
	glass.roughness = 0.1

	var nose_z := spec.engine_z - 0.35
	var tail_z := maxf(spec.htail_z, spec.vtail_z) + 0.9
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_fuselage(st, spec, nose_z, tail_z)
	var semi := spec.wingspan * 0.5
	var root_chord := _root_chord(spec.wing_area, spec.wingspan, spec.wing_taper, spec.elliptical_wing)
	var dih := deg_to_rad(spec.wing_dihedral_deg)
	for side: float in [-1.0, 1.0]:
		var span_dir := Vector3(side * cos(dih), sin(dih), 0.0)
		_lifting_surface(st, Vector3(0, spec.wing_y, spec.wing_ac_z), span_dir, semi, root_chord,
			spec.wing_taper, spec.elliptical_wing, 0.14, 0.09)
		var h_root := _root_chord(spec.htail_area, spec.htail_span, 0.6, spec.elliptical_wing)
		_lifting_surface(st, Vector3(0, spec.htail_y, spec.htail_z), Vector3(side, 0, 0), spec.htail_span * 0.5,
			h_root, 0.6, spec.elliptical_wing, 0.1, 0.08)
	var v_root := 2.0 * spec.vtail_area / (spec.vtail_height * 1.55)
	_lifting_surface(st, Vector3(0, spec.vtail_y - spec.vtail_height * 0.45, spec.vtail_z), Vector3.UP,
		spec.vtail_height * 1.05, v_root, 0.55, spec.elliptical_wing, 0.1, 0.08)
	st.generate_normals()
	var body := MeshInstance3D.new()
	body.name = "Airframe"
	body.mesh = st.commit()
	body.material_override = paint
	root.add_child(body)

	var canopy := MeshInstance3D.new()
	canopy.name = "Canopy"
	var sph := SphereMesh.new()
	sph.radius = spec.fuselage_radius * 0.55
	sph.height = spec.fuselage_radius * 0.9
	sph.radial_segments = 12
	sph.rings = 6
	canopy.mesh = sph
	canopy.material_override = glass
	canopy.transform = Transform3D(Basis().scaled(Vector3(1.0, 1.0, 2.6)),
		Vector3(0, spec.fuselage_radius * spec.fuselage_height_ratio * 0.78, spec.canopy_z))
	root.add_child(canopy)

	var props: Array[Node3D] = []
	var positions := spec.engine_positions()
	for i in positions.size():
		var at: Vector3 = positions[i]
		var on_centre := absf(at.x) < 0.01
		if not on_centre or spec.engine_kind != "piston":
			# Engine nacelle (or jet / rocket pod) along the flight direction.
			var nac := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			var r := clampf(spec.prop_diameter * 0.14, 0.35, 0.7) if spec.engine_kind == "piston" else 0.45
			cyl.top_radius = r * 0.85
			cyl.bottom_radius = r
			cyl.height = 3.2 if spec.engine_kind == "piston" else 3.8
			cyl.radial_segments = 10
			nac.mesh = cyl
			nac.material_override = paint if spec.engine_kind == "piston" else dark
			nac.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), at + Vector3(0, 0, 1.4))
			if not on_centre or spec.engine_kind != "rocket":
				root.add_child(nac)
		if spec.engine_kind != "piston":
			continue
		var prop := Node3D.new()
		prop.name = "Prop" if i == 0 else "Prop%d" % (i + 1)
		prop.position = Vector3(at.x, at.y, nose_z if on_centre else at.z - 0.35)
		root.add_child(prop)
		var spinner := MeshInstance3D.new()
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = spec.fuselage_radius * 0.38 if on_centre else 0.25
		cone.height = 0.55
		cone.radial_segments = 10
		spinner.mesh = cone
		spinner.material_override = dark
		spinner.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0, -0.2))
		prop.add_child(spinner)
		var blades := 3 if spec.prop_blades <= 0 else spec.prop_blades
		for k in blades:
			var holder := Node3D.new()
			holder.rotation.z = TAU * k / float(blades)
			var blade := MeshInstance3D.new()
			var bb := BoxMesh.new()
			bb.size = Vector3(0.2, spec.prop_diameter * 0.5, 0.04)
			blade.mesh = bb
			blade.material_override = dark
			blade.position = Vector3(0, spec.prop_diameter * 0.25, 0)
			holder.add_child(blade)
			prop.add_child(holder)
		props.append(prop)
	root.set_meta("propellers", props)
	root.set_meta("prop_axis", Vector3.FORWARD)
	return root

## Root chord that gives `area` for the planform.
static func _root_chord(area: float, span: float, taper: float, elliptical: bool) -> float:
	if elliptical:
		return 4.0 * area / (PI * span)
	return 2.0 * area / (span * (1.0 + taper))

static func _profile(t: float) -> float:
	for i in range(1, FUSELAGE_PROFILE.size()):
		var b: Vector2 = FUSELAGE_PROFILE[i]
		if t <= b.x:
			var a: Vector2 = FUSELAGE_PROFILE[i - 1]
			return lerpf(a.y, b.y, (t - a.x) / (b.x - a.x))
	return FUSELAGE_PROFILE[FUSELAGE_PROFILE.size() - 1].y

static func _fuselage(st: SurfaceTool, spec: AircraftSpec, nose_z: float, tail_z: float) -> void:
	var stations := 16
	var rings: Array = []
	for k in stations + 1:
		var t := k / float(stations)
		var r := _profile(t) * spec.fuselage_radius
		var z := lerpf(nose_z, tail_z, t)
		# The rear fuselage rises toward the tail.
		var y_off := spec.fuselage_radius * 0.35 * smoothstep(0.5, 1.0, t)
		var ring: Array[Vector3] = []
		for j in RING_SEGMENTS:
			var a := TAU * j / RING_SEGMENTS
			ring.append(Vector3(cos(a) * r, sin(a) * r * spec.fuselage_height_ratio + y_off, z))
		rings.append(ring)
	for k in stations:
		var r0: Array = rings[k]
		var r1: Array = rings[k + 1]
		for j in RING_SEGMENTS:
			var j1 := (j + 1) % RING_SEGMENTS
			_quad(st, r0[j], r0[j1], r1[j1], r1[j])
	var tail_ring: Array = rings[stations]
	var tail_center := Vector3(0, tail_ring[0].y, tail_z)
	for j in RING_SEGMENTS:
		_tri(st, tail_center, tail_ring[(j + 1) % RING_SEGMENTS], tail_ring[j])

## A tapered (or elliptical) lifting surface lofted from `root` along `span_dir`.
## Chord runs along Z with the quarter-chord line on `root.z`.
static func _lifting_surface(st: SurfaceTool, root: Vector3, span_dir: Vector3, span: float,
		root_chord: float, taper: float, elliptical: bool, t_root: float, t_tip: float) -> void:
	var thick := Vector3.BACK.cross(span_dir).normalized()
	if thick.y < 0.0 or (absf(thick.y) < 0.01 and thick.x < 0.0):
		thick = -thick
	var stations := 6 if elliptical else 2
	var sections: Array = []
	for k in stations + 1:
		var f := k / float(stations)
		var chord := root_chord * (1.0 - (1.0 - taper) * f)
		if elliptical:
			chord = root_chord * sqrt(maxf(1.0 - f * f, 0.04))
		var t := chord * lerpf(t_root, t_tip, f)
		var c := root + span_dir * span * f
		var le := c + Vector3(0, 0, -0.25 * chord)
		var te := c + Vector3(0, 0, 0.75 * chord)
		var mid := c + Vector3(0, 0, 0.05 * chord)
		sections.append([le, mid + thick * t * 0.55, te, mid - thick * t * 0.45])
	for k in stations:
		var s0: Array = sections[k]
		var s1: Array = sections[k + 1]
		for e in 4:
			var e1 := (e + 1) % 4
			_quad(st, s0[e], s0[e1], s1[e1], s1[e])
	var tip: Array = sections[stations]
	_tri(st, tip[0], tip[1], tip[2])
	_tri(st, tip[0], tip[2], tip[3])

static func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_tri(st, a, b, c)
	_tri(st, a, c, d)
