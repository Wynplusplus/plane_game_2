extends TestCase
## M5-M7: the battle scene sets up a match; settings and key bindings round-trip.

func test_battle_scene_runs() -> void:
	var battle_script := load("res://scenes/battle.gd")
	battle_script.config = {"aircraft": "p51d", "bots": 2, "skill": 0.5, "runway_start": true}
	var scene: Node = load("res://scenes/battle.tscn").instantiate()
	tree.root.add_child(scene)
	await run(5.0)
	var rules: MatchRules = scene.rules
	note("pilots %d, ground units %d, player %s on ground %s, tickets %s" % [rules.pilots.size(), rules.ground_units.size(), scene.aircraft.spec.id, scene.aircraft.gear.on_ground(), rules.tickets])
	check(rules.pilots.size() == 4, "expected 4 pilots")
	check(scene.aircraft.spec.id == "p51d" and scene.aircraft.gear.on_ground() and not scene.aircraft.crashed, "player not parked on the runway")
	check(rules.ground_units.size() > 10, "ground units missing")
	check(not rules.over, "match ended immediately")
	battle_script.config = {}
	scene.free()

func test_menu_and_bindings() -> void:
	var settings = tree.root.get_node("Settings")
	var menu: Control = load("res://scenes/menu.tscn").instantiate()
	tree.root.add_child(menu)
	await tree.process_frame
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_I
	settings.rebind("gear", ev)
	check(Settings.event_text("gear") == "I", "rebind failed: %s" % Settings.event_text("gear"))
	var saved: Dictionary = settings.bindings.duplicate(true)
	settings.reset_bindings()
	check(Settings.event_text("gear") == "G", "reset failed: %s" % Settings.event_text("gear"))
	# Re-applying saved bindings (as on the next start) restores the rebind.
	settings.bindings = saved
	settings.apply()
	check(Settings.event_text("gear") == "I", "saved binding not applied")
	settings.reset_bindings()
	menu.free()
