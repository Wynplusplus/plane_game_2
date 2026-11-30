extends SceneTree
## Loads all content packs and prints every validation error (for data work).
func _initialize() -> void:
	Content.reload_packs()
	for e in Content.errors:
		print("ERROR ", e)
	print("aircraft: %d, maps: %d, errors: %d" % [Content.aircraft_ids().size(), Content.map_ids().size(), Content.errors.size()])
	quit(1 if not Content.errors.is_empty() else 0)
