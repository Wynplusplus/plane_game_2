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

## The projectile system of the node's own battle world: the nearest ancestor's
## "Projectiles" child first (another world's system can linger in the same World3D while it is
## being freed, e.g. between tests), then any live one in the World3D.
static func projectiles(node: Node3D) -> ProjectileSystem:
	var n: Node = node
	while n != null:
		var p := n.get_node_or_null("Projectiles") as ProjectileSystem
		if p != null and not p.is_queued_for_deletion():
			return p
		n = n.get_parent()
	for p in in_world(node, "projectile_system"):
		if not p.is_queued_for_deletion():
			return p
	return null
