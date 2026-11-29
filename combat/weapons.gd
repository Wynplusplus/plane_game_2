class_name Weapons
extends Node3D
## An aircraft's guns: rate of fire, ammunition, convergence and harmonisation. All guns
## fire on PilotInput.fire_primary (the reference setup's left mouse button).
##
## Each gun is aimed at a point on the nose axis at the convergence distance, raised by the
## bullet drop to that distance (harmonised), so its rounds cross the gunsight line there.

var aircraft: Aircraft
var guns: Array[Dictionary] = []    # {preset, pos (local), dir (local), ammo, ammo_max, timer, count}
var convergence: float = 300.0
var _projectiles: ProjectileSystem
var _flashes: Array[MeshInstance3D] = []

func setup(owner_aircraft: Aircraft, spec: AircraftSpec) -> void:
	aircraft = owner_aircraft
	convergence = spec.convergence
	for g: Array in spec.guns:
		var preset: Dictionary = Guns.get_preset(g[0])
		var pos: Vector3 = g[1]
		var ammo: int = g[2]
		guns.append({"preset": preset, "pos": pos, "dir": aim_dir_for(pos, preset, convergence),
			"ammo": ammo, "ammo_max": ammo, "timer": 0.0, "count": 0})

## Local firing direction of a gun at `pos` harmonised to `distance` on the nose axis.
static func aim_dir_for(pos: Vector3, preset: Dictionary, distance: float) -> Vector3:
	var v: float = preset.muzzle_velocity
	# Flight time with drag (first-order): t = (exp(k d) - 1) / (k v).
	var k := Guns.drag_k(preset)
	var t := (exp(k * distance) - 1.0) / (k * v)
	var drop := 0.5 * 9.81 * t * t
	var target := Vector3(0.0, drop, -distance)
	return (target - pos).normalized()

## Time of flight (s) of a round over `distance` with quadratic drag (flat-fire solution of
## dv/dx = -k v): t = (exp(k d) - 1) / (k v0).
## Capped at MAX_FLIGHT_TIME: far beyond gun range the iteration in intercept() would
## otherwise run away (exp overflow) when the target outruns the rounds.
const MAX_FLIGHT_TIME := 6.0

static func flight_time(preset: Dictionary, distance: float) -> float:
	var k := Guns.drag_k(preset)
	return minf((exp(minf(k * distance, 20.0)) - 1.0) / (k * float(preset.muzzle_velocity)), MAX_FLIGHT_TIME)

## Aim point to hit a target moving at constant velocity: iterates the drag-correct time of
## flight to the predicted position (relative to the shooter's motion). With `add_drop`
## the gravity drop is added (AA); aircraft guns are already harmonised for it.
static func intercept(shooter_pos: Vector3, shooter_vel: Vector3, target_pos: Vector3, target_vel: Vector3, preset: Dictionary, add_drop := false) -> Vector3:
	var t := flight_time(preset, shooter_pos.distance_to(target_pos))
	var rel := target_pos - shooter_pos
	for i in 5:
		rel = (target_pos + (target_vel - shooter_vel) * t) - shooter_pos
		t = flight_time(preset, rel.length())
	var aim := shooter_pos + rel
	if add_drop:
		aim.y += 0.5 * 9.81 * t * t
	return aim

## Lead for aircraft guns from a muzzle velocity alone (generic drag).
static func lead_point(shooter_pos: Vector3, shooter_vel: Vector3, target_pos: Vector3, target_vel: Vector3, muzzle_v: float) -> Vector3:
	var preset := {"muzzle_velocity": muzzle_v, "caliber": 12.7, "mass": 0.045, "cd": 0.3}
	return intercept(shooter_pos, shooter_vel, target_pos, target_vel, preset)

## Muzzle velocity of the main armament (first gun), for lead calculation.
func main_muzzle_velocity() -> float:
	return float(guns[0].preset.muzzle_velocity) if not guns.is_empty() else 800.0

func _ready() -> void:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.75, 0.3)
	var sphere := SphereMesh.new()
	sphere.radius = 0.25
	sphere.height = 0.5
	sphere.material = mat
	for g in guns:
		var flash := MeshInstance3D.new()
		flash.mesh = sphere
		flash.position = g.pos + Vector3(0, 0, -0.4)
		flash.visible = false
		flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(flash)
		_flashes.append(flash)

func total_ammo(group: String) -> Vector2i:
	var a := Vector2i.ZERO
	for g in guns:
		if g.preset.group == group:
			a += Vector2i(g.ammo, g.ammo_max)
	return a

func rearm() -> void:
	for g in guns:
		g.ammo = g.ammo_max

func _physics_process(delta: float) -> void:
	if aircraft == null:
		return
	if _projectiles == null or not is_instance_valid(_projectiles):
		_projectiles = WorldQuery.projectiles(aircraft)
	var firing := aircraft.pilot.fire_primary and aircraft.can_fight() and _projectiles != null
	var basis := aircraft.global_basis
	for i in guns.size():
		var g: Dictionary = guns[i]
		var flash_on := false
		if firing and g.ammo > 0:
			g.timer -= delta
			var interval: float = 60.0 / g.preset.rpm
			while g.timer <= 0.0 and g.ammo > 0:
				g.timer += interval
				g.ammo -= 1
				g.count += 1
				var world_dir: Vector3 = basis * g.dir
				var origin: Vector3 = aircraft.global_transform * (g.pos + Vector3(0, 0, -0.5))
				var vel: Vector3 = aircraft.linear_velocity + world_dir * float(g.preset.muzzle_velocity)
				_projectiles.spawn(origin, vel, g.preset, aircraft, g.count % int(g.preset.tracer_every) == 0)
				flash_on = true
		else:
			g.timer = maxf(g.timer - delta, 0.0)
		if i < _flashes.size():
			_flashes[i].visible = flash_on and Engine.get_physics_frames() % 2 == 0
