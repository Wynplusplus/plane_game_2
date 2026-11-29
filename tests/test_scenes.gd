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
	scene.pause.open()
	check(tree.paused and scene.pause.visible, "pause menu did not pause the offline battle")
	scene.pause.close()
	check(not tree.paused and not scene.pause.visible, "pause menu did not resume")
	battle_script.config = {}
	scene.free()

func test_settings_survive_a_bad_file() -> void:
	var cfg := ConfigFile.new()
	cfg.parse('[controls]\nmouse_sensitivity="fast"\ninvert_y=3\n[video]\nfov=1e9\nmsaa=3\n')
	check(Settings._num(cfg, "controls", "mouse_sensitivity", 1.0) == 1.0, "text accepted as a number")
	check(Settings._flag(cfg, "controls", "invert_y", false) == false, "number accepted as a flag")
	check(Settings._num(cfg, "video", "fov", 70.0) == 1e9, "number not read")   # clamped by the caller

static func _keys(action: String) -> Array:
	return InputMap.action_get_events(action).filter(func(e): return e is InputEventKey).map(func(e): return OS.get_keycode_string(e.physical_keycode))

func test_menu_and_bindings() -> void:
	var settings = tree.root.get_node("Settings")
	var menu: Control = load("res://scenes/menu.tscn").instantiate()
	tree.root.add_child(menu)
	await tree.process_frame
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_I
	settings.rebind("gear", ev)
	check(_keys("gear") == ["I"], "rebind failed: %s" % [_keys("gear")])
	var saved: Dictionary = settings.bindings.duplicate(true)
	settings.reset_bindings()
	check(_keys("gear") == ["G"], "reset failed: %s" % [_keys("gear")])
	# Re-applying saved bindings (as on the next start) restores the rebind.
	settings.bindings = saved
	settings.apply()
	check(_keys("gear") == ["I"], "saved binding not applied: %s" % [_keys("gear")])
	settings.reset_bindings()
	menu.free()

func test_gamepad_defaults_and_curve() -> void:
	var settings = tree.root.get_node("Settings")
	var has_pad := InputMap.action_get_events("pitch_up").any(func(e): return e is InputEventJoypadMotion)
	check(has_pad, "no gamepad axis on pitch_up")
	check(InputMap.action_get_events("fire_primary").any(func(e): return e is InputEventJoypadButton), "no gamepad fire button")
	check(is_equal_approx(PlayerController.curve(1.0), 1.0) and is_equal_approx(PlayerController.curve(-1.0), -1.0), "curve must keep full deflection")
	check(PlayerController.curve(0.5) < 0.5 and PlayerController.curve(0.5) > 0.2, "curve not softening the centre: %.3f" % PlayerController.curve(0.5))
	# Rebinding a key keeps the gamepad binding of the same action.
	var ev := InputEventKey.new()
	ev.physical_keycode = KEY_K
	settings.rebind("fire_secondary", ev)
	var events := InputMap.action_get_events("fire_secondary")
	check(events.any(func(e): return e is InputEventKey and e.physical_keycode == KEY_K), "key rebind missing")
	check(events.any(func(e): return e is InputEventJoypadButton), "gamepad binding lost on key rebind")
	check(not events.any(func(e): return e is InputEventKey and e.physical_keycode == KEY_SPACE), "old key still bound")
	settings.reset_bindings()
	check(Settings.event_text("fire_secondary").begins_with("Space"), "reset failed: %s" % Settings.event_text("fire_secondary"))

func test_command_line_start() -> void:
	var menu := load("res://ui/menu.gd")
	check(menu.start_scene_from_args(PackedStringArray(["--dedicated", "--config=x.cfg"])) == "res://scenes/battle.tscn", "--dedicated")
	check(menu.start_scene_from_args(PackedStringArray(["--join=1.2.3.4:5"])) == "res://scenes/battle.tscn", "--join")
	check(menu.start_scene_from_args(PackedStringArray(["--training"])) == "res://scenes/training.tscn", "--training")
	check(menu.start_scene_from_args(PackedStringArray(["--name=x"])) == "", "plain options must open the menu")
