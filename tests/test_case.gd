class_name TestCase
extends RefCounted
## Base class for tests: assertions plus a tiny flight sandbox (flat ground at y = 0).

var tree: SceneTree
var errors: Array[String] = []
## Number of checks evaluated; a test that never reaches one (e.g. it crashed on a script
## error) is reported as a failure by the runner.
var checks: int = 0
var log_lines: Array[String] = []
## A representative sample of the roster for the slower flight tests (the five hand-tuned
## aircraft plus one of each kind: biplane, trainer, attacker, twins, four-engine, jet,
## rocket, tricycle gear, late-war fighters). tools/roster_check.gd flies all of them.
const SAMPLE_AIRCRAFT := ["spitfire_mk5", "bf109_f4", "p51d", "hurricane_2c", "fw190_a4",
	"i153_m62", "u2", "yak9u", "la7", "il2m_late", "bf110g2", "pe2_s110", "b24d", "me262a1a",
	"me163b", "p39q1", "a6m5", "ki84_ia", "p47d27", "tempest5", "tb3_m17"]

var world: Node3D
## Instructor law for spawned aircraft ("chase" = wt-mouse-aim port, "legacy" = own law).
var law := "chase"

const TICKS_PER_SECOND := 120

func check(condition: bool, message: String) -> bool:
	checks += 1
	if not condition:
		errors.append(message)
	return condition

func note(line: String) -> void:
	log_lines.append(line)

func make_world() -> Node3D:
	world = Node3D.new()
	world.name = "TestWorld"
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	world.add_child(ground)
	var proj := ProjectileSystem.new()
	proj.name = "Projectiles"
	world.add_child(proj)
	tree.root.add_child(world)
	return world

func spawn(spec: AircraftSpec, altitude: float, speed: float, heading := Vector3.FORWARD) -> Aircraft:
	if world == null:
		make_world()
	var aircraft := Aircraft.create(spec, law)
	world.add_child(aircraft)
	aircraft.start_in_air(Vector3(0, altitude, 0), heading, speed)
	return aircraft

## Advances the simulation; calls on_tick(aircraft-independent) every physics tick if given.
func run(seconds: float, on_tick: Callable = Callable()) -> void:
	for i in int(seconds * TICKS_PER_SECOND):
		if on_tick.is_valid():
			on_tick.call()
		await tree.physics_frame

func cleanup() -> void:
	if world:
		world.free()
		world = null

static func heading_deg(v: Vector3) -> float:
	return rad_to_deg(atan2(-v.x, -v.z))
