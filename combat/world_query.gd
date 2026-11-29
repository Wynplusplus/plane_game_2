class_name WorldQuery
## Group lookups limited to one World3D, so two simulations in one process (a server and a
## client in the network tests, or a hangar preview) never see each other's nodes.

static func in_world(node: Node3D, group: String) -> Array:
	var out := []
	if not node.is_inside_tree():
		return out
	var w := node.get_world_3d()
	for n in node.get_tree().get_nodes_in_group(group):
		if n is Node3D and n.is_inside_tree() and n.get_world_3d() == w:
			out.append(n)
	return out

static func projectiles(node: Node3D) -> ProjectileSystem:
	for p in in_world(node, "projectile_system"):
		return p
	return null
