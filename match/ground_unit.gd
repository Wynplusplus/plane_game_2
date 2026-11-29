class_name GroundUnit
extends StaticBody3D
## A destructible ground target (truck, light tank, AA position) belonging to a team.
## Destroying one costs its team tickets.

signal destroyed(unit: GroundUnit, attacker: Node)

const KINDS := {
	"truck": {"hp": 40.0, "size": Vector3(2.4, 2.4, 6.0), "color": Color(0.36, 0.38, 0.28)},
	"tank": {"hp": 140.0, "size": Vector3(3.2, 2.2, 6.2), "color": Color(0.33, 0.35, 0.3)},
	"pillbox": {"hp": 90.0, "size": Vector3(5.0, 2.0, 5.0), "color": Color(0.55, 0.54, 0.5)},
}

var team: int = 0
var kind: String = "truck"
var hp: float = 40.0
var is_destroyed: bool = false
var _mesh: MeshInstance3D

func setup(unit_team: int, unit_kind: String) -> void:
	team = unit_team
	kind = unit_kind
	hp = KINDS[kind].hp

func _ready() -> void:
	add_to_group("ground_units")
	collision_layer = 2
	var spec: Dictionary = KINDS[kind]
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = spec.size
	shape.shape = box
	shape.position.y = spec.size.y * 0.5
	add_child(shape)
	_mesh = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = spec.size
	_mesh.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = spec.color
	_mesh.material_override = mat
	_mesh.position.y = spec.size.y * 0.5
	add_child(_mesh)

## Projectile-system hook (same signature as Aircraft).
func on_bullet_hit(_shape: int, preset: Dictionary, impact_speed: float, attacker: Node, at: Vector3) -> void:
	if is_destroyed:
		return
	var kinetic: float = preset.damage * pow(impact_speed / float(preset.muzzle_velocity), 2)
	# Armour: rifle-calibre rounds barely hurt a tank.
	var factor := 1.0
	if kind == "tank" and float(preset.caliber) < 12.0:
		factor = 0.1
	hp -= (kinetic + float(preset.he)) * factor
	if hp <= 0.0:
		is_destroyed = true
		Effects.spawn_explosion(get_parent(), at, 1.2)
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.08, 0.08, 0.08)
		_mesh.material_override = mat
		destroyed.emit(self, attacker)
