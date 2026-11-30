extends Control
## Main menu: hangar (aircraft select with a turning 3D preview and a data card), battle
## setup, settings and key bindings. Built in code, original look: dark slate panels with
## a contrail-white accent.

const ACCENT := Color(0.86, 0.92, 0.98)
const PANEL := Color(0.07, 0.09, 0.12, 0.88)
const REBINDABLE := [
	["pitch_up", "Pitch up"], ["pitch_down", "Pitch down"], ["roll_left", "Roll left"],
	["roll_right", "Roll right"], ["yaw_left", "Yaw left"], ["yaw_right", "Yaw right"],
	["throttle_up", "Throttle up"], ["throttle_down", "Throttle down"],
	["fire_primary", "Fire guns"], ["fire_secondary", "Secondary weapons"],
	["flaps_cycle", "Flaps (cycle)"], ["gear", "Landing gear"], ["brake", "Wheel brakes"],
	["zoom", "Zoom"], ["free_look", "Free look"], ["camera_next", "Camera view"],
	["control_mode", "Mouse aim / direct"], ["scoreboard", "Scoreboard (hold)"],
	["chat", "Chat (everyone)"], ["chat_team", "Chat (team)"], ["next_target", "Next aircraft (spectating)"],
]

var _pages: Dictionary = {}
var _selected := "spitfire_mk5"
var _card: RichTextLabel
var _preview_root: Node3D
var _preview_model: Node3D
var _waiting_action := ""
var _bind_buttons: Dictionary = {}
var _settings: Node

## Command-line start without the menu (exported builds can't take a scene path):
## --dedicated / --host / --join / --replay / --battle go straight to a battle (which reads
## the same options), --training and --free-flight to those scenes.
static var _cmdline_handled := false

static func start_scene_from_args(args: PackedStringArray) -> String:
	for a in args:
		for flag in ["--dedicated", "--host", "--join", "--replay", "--battle"]:
			if a == flag or a.begins_with(flag + "="):
				return "res://scenes/battle.tscn"
		if a == "--training":
			return "res://scenes/training.tscn"
		if a == "--free-flight":
			return "res://scenes/test_flight.tscn"
	return ""

func _ready() -> void:
	if not _cmdline_handled:
		_cmdline_handled = true
		var target := start_scene_from_args(OS.get_cmdline_user_args())
		if target != "":
			get_tree().change_scene_to_file.call_deferred(target)
			return
	Content.restore_local()   # back from a server that had its own packs
	_settings = get_node("/root/Settings")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_selected = _settings.battle.aircraft
	_build_background()
	var title := _label("PLANE GAME 2", 54)
	title.position = Vector2(48, 30)
	add_child(title)
	var sub := _label("air combat 1941-45", 18)
	sub.modulate = Color(1, 1, 1, 0.6)
	sub.position = Vector2(52, 98)
	add_child(sub)
	_pages.main = _main_page()
	_pages.hangar = _hangar_page()
	_pages.settings = _settings_page()
	_pages.bindings = _bindings_page()
	_pages.multiplayer = _multiplayer_page()
	_pages.welcome = _welcome_page()
	_pages.official = _official_page()
	_pages.models = _models_page()
	_pages.freeflight = _freeflight_page()
	for p in _pages.values():
		add_child(p)
	_show("main" if _settings.first_run_done or DisplayServer.get_name() == "headless" else "welcome")
	if return_page != "":
		_show(return_page)
		return_page = ""
	# --official-queue=<aircraft> [--official-url=<url>]: queue at once (tests, shortcuts).
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--official-url="):
			_settings.battle.official_url = arg.trim_prefix("--official-url=")
		elif arg.begins_with("--name="):
			_settings.battle.player_name = arg.trim_prefix("--name=")
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--official-queue=") and not _auto_queued:
			_auto_queued = true
			_show("official")
			_pick_official(arg.trim_prefix("--official-queue="))
			_queue.url = _settings.battle.get("official_url", "")
			_queue.join(_official_pick, _settings.battle.get("player_name", "Pilot"))
	for arg in OS.get_cmdline_user_args():
		if arg == "--menu-shot":
			_show("hangar")
		elif arg.begins_with("--menu-shot="):
			_show(arg.trim_prefix("--menu-shot="))

func _process(delta: float) -> void:
	if _preview_model:
		_preview_model.rotate_y(delta * 0.4)

# ---- layout helpers ------------------------------------------------------------------

func _label(text: String, size_px := 18) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", ACCENT)
	return l

func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(260, 44)
	b.add_theme_font_size_override("font_size", 20)
	b.pressed.connect(cb)
	return b

func _panel(rect: Rect2) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = PANEL
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(18)
	p.add_theme_stylebox_override("panel", sb)
	p.position = rect.position
	p.size = rect.size
	return p

func _show(page: String) -> void:
	for k: String in _pages:
		_pages[k].visible = k == page
	if _preview_root:
		_preview_root.get_parent().get_parent().visible = page == "hangar"

func _build_background() -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.16, 0.24, 0.34)
	add_child(bg)
	var grad := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.42, 0.56, 0.72))
	g.set_color(1, Color(0.08, 0.1, 0.14))
	var tex := GradientTexture2D.new()
	tex.gradient = g
	tex.fill_from = Vector2(0.5, 0.0)
	tex.fill_to = Vector2(0.5, 1.0)
	grad.texture = tex
	grad.stretch_mode = TextureRect.STRETCH_SCALE
	grad.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(grad)

# ---- pages ---------------------------------------------------------------------------

func _main_page() -> Control:
	var box := VBoxContainer.new()
	box.position = Vector2(56, 180)
	box.add_theme_constant_override("separation", 12)
	box.add_child(_button("Official battles", func(): _show("official")))
	box.add_child(_button("Hangar / Battle", func(): _show("hangar")))
	box.add_child(_button("Multiplayer", func(): _show("multiplayer")))
	box.add_child(_button("Training", _training))
	box.add_child(_button("Watch last replay", func(): _start_battle("replay")))
	box.add_child(_button("Free flight", func(): _show("freeflight")))
	box.add_child(_button("Aircraft models", func(): _show("models")))
	box.add_child(_button("Settings", func(): _show("settings")))
	box.add_child(_button("Key bindings", func(): _show("bindings")))
	box.add_child(_button("Quit", func(): get_tree().quit()))
	return box

static var _aircraft_rows: Array = []   # [id, name, nation, year, elo], sorted

static func aircraft_rows() -> Array:
	if _aircraft_rows.is_empty():
		for id: String in Content.aircraft_ids():
			var sp := Content.aircraft(id)
			_aircraft_rows.append([id, sp.display_name, sp.nation if sp.nation != "" else "Other", sp.year, sp.plane_elo])
		_aircraft_rows.sort_custom(func(a, b): return [a[2], a[3], a[1]] < [b[2], b[3], b[1]])
	return _aircraft_rows

## A nation filter and a scrollable list of aircraft (year, plane elo); calls `on_pick(id)`.
func _aircraft_picker(on_pick: Callable, size: Vector2, selected := "") -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var nation := OptionButton.new()
	var nations: Array[String] = ["All nations"]
	for r: Array in aircraft_rows():
		if not r[2] in nations:
			nations.append(r[2])
	for n in nations:
		nation.add_item(n)
	box.add_child(nation)
	var items := ItemList.new()
	items.custom_minimum_size = size
	items.add_theme_font_size_override("font_size", 15)
	box.add_child(items)
	var shown: Array = []
	var fill := func():
		items.clear()
		shown.clear()
		var want: String = nations[nation.selected]
		for r: Array in aircraft_rows():
			if want != "All nations" and r[2] != want:
				continue
			var elo := int(official_elo.get(r[0], r[4]))
			var i := items.add_item("%s   %d   elo %d" % [r[1], r[3], elo])
			items.set_item_tooltip(i, "%s, %d" % [r[2], r[3]])
			shown.append(r[0])
			if r[0] == selected:
				items.select(i)
		items.ensure_current_is_visible.call_deferred()
	nation.item_selected.connect(func(_i): fill.call())
	items.item_selected.connect(func(i: int): on_pick.call(shown[i]))
	fill.call()
	box.set_meta("refresh", fill)
	return box

## Official battles: matchmaking by plane elo on the official servers.
func _official_page() -> Control:
	var p := _panel(Rect2(300, 130, 900, 560))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 28)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	left.add_child(_label("Official battles", 22))
	var intro := _label("Pick an aircraft. Every aircraft has a plane elo from 0 to 100; a battle takes aircraft up to 10 points below the highest in it, and bots fill empty places after a minute. Plane elos follow the results of official battles.", 14)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size = Vector2(440, 0)
	left.add_child(intro)
	_official_picker = _aircraft_picker(func(id): _pick_official(id), Vector2(460, 330), _settings.battle.get("aircraft", ""))
	left.add_child(_official_picker)
	_official_choice = _label("", 16)
	left.add_child(_official_choice)
	cols.add_child(left)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 8)
	right.custom_minimum_size = Vector2(340, 0)
	right.add_child(_label("Matchmaker", 14))
	var url := LineEdit.new()
	url.text = _settings.battle.get("official_url", OFFICIAL_MATCHMAKER)
	url.placeholder_text = "https://..."
	right.add_child(url)
	_official_status = _label("", 15)
	_official_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_official_status.custom_minimum_size = Vector2(340, 90)
	right.add_child(_official_status)
	var join := _button("Join the queue", func():
		_settings.battle.official_url = url.text.strip_edges()
		_settings.save_settings()
		_queue.url = url.text.strip_edges()
		if _queue.url == "":
			_official_status.text = "Enter the matchmaker's address first."
			return
		_official_status.text = "Joining ..."
		_queue.join(_official_pick, _settings.battle.get("player_name", "Pilot")))
	right.add_child(join)
	right.add_child(_button("Leave the queue", func():
		_queue.cancel()
		_official_status.text = "Left the queue."))
	right.add_child(_button("Back", func():
		_queue.cancel()
		_show("main")))
	cols.add_child(right)
	p.add_child(cols)
	_queue = OfficialQueue.new()
	add_child(_queue)
	_queue.elo_table.connect(func(t: Dictionary):
		official_elo = t
		_refresh_official())
	_queue.waiting.connect(func(st: Dictionary):
		var wait := int(st.get("wait_s", 0))
		_official_status.text = "In the queue: plane elo %d\n%d player(s) in your range\nwaiting %d:%02d (bots join after %d s)" % [
			int(st.get("elo", 0)), int(st.get("players", 0)), wait / 60, wait % 60, int(st.get("max_wait_s", 60))])
	_queue.matched.connect(func(info: Dictionary):
		_official_status.text = "Battle found - joining ..."
		_settings.battle.address = str(info.address)
		_settings.battle.port = int(info.port)
		var battle := load("res://scenes/battle.gd")
		if not _auto_queued:
			_settings.save_settings()
		battle.config = _settings.battle.duplicate()
		battle.config.merge({"net": "client", "address": str(info.address), "port": int(info.port), "join_token": str(info.join_token),
			"aircraft": str(info.aircraft), "spawn_delay": 0.0, "official": true}, true)
		get_tree().change_scene_to_file("res://scenes/battle.tscn"))
	_queue.failed.connect(func(r: String): _official_status.text = r)
	p.visibility_changed.connect(func():
		if p.visible:
			_queue.url = url.text.strip_edges()
			_queue.fetch_elo())
	_pick_official(_settings.battle.get("aircraft", Content.aircraft_ids()[0]))
	return p

func _pick_official(id: String) -> void:
	if not Content.has_aircraft(id):
		id = Content.aircraft_ids()[0]
	_official_pick = id
	_refresh_official()

func _refresh_official() -> void:
	if _official_picker:
		(_official_picker.get_meta("refresh") as Callable).call()
	if _official_choice:
		var spec := Content.aircraft(_official_pick)
		_official_choice.text = "Flying: %s (plane elo %d)" % [spec.display_name, int(official_elo.get(_official_pick, spec.plane_elo))]

## Imports aircraft models from the player's own IL-2 Sturmovik 1946 install.
func _models_page() -> Control:
	var p := _panel(Rect2(300, 130, 900, 560))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 9)
	col.add_child(_label("Aircraft models from IL-2 Sturmovik 1946", 22))
	var intro := _label("Plane Game 2 comes with simple built-in models. If you own IL-2 Sturmovik 1946 (GOG or Steam), you can show its aircraft models instead. They are read from your installed copy and stay on this computer: they are never shared with other players or uploaded. Flight, damage and online battles stay exactly the same.", 14)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size = Vector2(840, 0)
	col.add_child(intro)
	col.add_child(_label("IL-2 Sturmovik 1946 folder", 15))
	var path := LineEdit.new()
	var found := ModelImport.candidates()
	path.text = _settings.battle.get("il2_path", found[0] if not found.is_empty() else "")
	path.placeholder_text = "the folder that holds files.SFS"
	col.add_child(path)
	var status := _label("", 15)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size = Vector2(840, 50)
	col.add_child(status)
	var importer := ModelImport.new()
	add_child(importer)
	var refresh := func():
		var n := ImportedModels.count()
		status.text = ("%d imported aircraft models are in use." % n) if n > 0 else "No imported models: the built-in models are used."
		if not ModelImport.is_install(path.text.strip_edges()):
			status.text += "\nNo IL-2 Sturmovik 1946 install found at that folder yet."
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.add_child(_button("Download the importer", func():
		status.text = "Downloading the importer (OpenIL2 tools, about 3 MB, open source under the GPL) ..."
		importer.download_tool()))
	row.add_child(_button("Import models", func():
		_settings.battle.il2_path = path.text.strip_edges()
		_settings.save_settings()
		importer.run(path.text.strip_edges())))
	row.add_child(_button("Remove imported models", func():
		ImportedModels.remove_all()
		refresh.call()))
	col.add_child(row)
	var use := CheckBox.new()
	use.text = "Use imported models"
	use.button_pressed = _settings.use_imported_models
	use.toggled.connect(func(on):
		_settings.use_imported_models = on
		_settings.save_settings())
	col.add_child(use)
	col.add_child(_button("Back", func(): _show("main")))
	p.add_child(col)
	importer.progress.connect(func(t: String, _n: int): status.text = t)
	importer.finished.connect(func(_ok: bool, t: String):
		refresh.call()
		status.text = t + "\n" + status.text)
	p.visibility_changed.connect(func(): if p.visible: refresh.call())
	return p

## First start: name and mouse feel, then training or straight to the menu.
func _welcome_page() -> Control:
	var p := _panel(Rect2(340, 160, 560, 420))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	col.add_child(_label("Welcome, pilot", 26))
	var intro := _label("Plane Game 2 is a realistic WWII air combat game. You aim with the mouse and an instructor flies the aircraft where you point. Training shows you the basics in about ten minutes.", 15)
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	intro.custom_minimum_size = Vector2(500, 0)
	col.add_child(intro)
	col.add_child(_label("Pilot name", 15))
	var name_edit := LineEdit.new()
	name_edit.text = _settings.battle.get("player_name", "Pilot")
	name_edit.max_length = 24
	col.add_child(name_edit)
	col.add_child(_slider_row("Mouse sensitivity", 0.3, 3.0, 0.05, _settings.mouse_sensitivity, func(v): _settings.mouse_sensitivity = v))
	var finish := func(train: bool):
		_settings.battle.player_name = name_edit.text.strip_edges() if name_edit.text.strip_edges() != "" else "Pilot"
		_settings.first_run_done = true
		_settings.save_settings()
		if train:
			_training()
		else:
			_show("main")
	col.add_child(_button("Start training", func(): finish.call(true)))
	col.add_child(_button("Skip to the menu", func(): finish.call(false)))
	p.add_child(col)
	return p

func _training() -> void:
	_settings.save_settings()
	get_tree().change_scene_to_file("res://scenes/training.tscn")

func _hangar_page() -> Control:
	var page := Control.new()
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Aircraft list: filtered by nation, sorted by year.
	var list := VBoxContainer.new()
	list.position = Vector2(56, 150)
	list.add_theme_constant_override("separation", 8)
	list.add_child(_aircraft_picker(func(id): _select(id), Vector2(270, 470), _selected))
	list.add_child(_button("Back", func(): _show("main")))
	page.add_child(list)
	# 3D preview.
	var svc := SubViewportContainer.new()
	svc.stretch = true
	svc.position = Vector2(340, 150)
	svc.size = Vector2(560, 380)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	sv.transparent_bg = true
	svc.add_child(sv)
	_preview_root = Node3D.new()
	sv.add_child(_preview_root)
	var cam := Camera3D.new()
	cam.transform = Transform3D(Basis.looking_at(Vector3(0, -4.0, -14.0)), Vector3(0, 4.0, 14.0))
	cam.fov = 45.0
	_preview_root.add_child(cam)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	_preview_root.add_child(sun)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_CLEAR_COLOR
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.6, 0.7)
	env.environment = e
	_preview_root.add_child(env)
	add_child(svc)
	# Data card + battle setup.
	var right := _panel(Rect2(920, 150, 330, 520))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_card = RichTextLabel.new()
	_card.bbcode_enabled = true
	_card.fit_content = true
	_card.custom_minimum_size = Vector2(290, 180)
	_card.add_theme_color_override("default_color", ACCENT)
	col.add_child(_card)
	col.add_child(_label("Map", 15))
	var maps := OptionButton.new()
	var map_ids := Content.map_ids()
	for id: String in map_ids:
		maps.add_item(Content.map(id).display_name)
	maps.selected = maxi(0, map_ids.find(_settings.battle.get("map", "coast")))
	maps.item_selected.connect(func(i): _settings.battle.map = map_ids[i])
	col.add_child(maps)
	col.add_child(_label("Enemy aircraft", 15))
	var enemy := OptionButton.new()
	var ids := Content.aircraft_ids()
	enemy.add_item("Automatic")
	for id: String in ids:
		enemy.add_item(_spec(id).display_name)
	enemy.selected = 0 if _settings.battle.enemy_aircraft == "" else ids.find(_settings.battle.enemy_aircraft) + 1
	enemy.item_selected.connect(func(i): _settings.battle.enemy_aircraft = "" if i == 0 else ids[i - 1])
	col.add_child(enemy)
	col.add_child(_slider_row("Aircraft per team", 1, 8, 1, _settings.battle.bots, func(v): _settings.battle.bots = int(v)))
	col.add_child(_slider_row("Bot skill", 0.1, 1.0, 0.05, _settings.battle.skill, func(v): _settings.battle.skill = v))
	var runway := CheckBox.new()
	runway.text = "Start on the runway"
	runway.button_pressed = _settings.battle.runway_start
	runway.toggled.connect(func(on): _settings.battle.runway_start = on)
	col.add_child(runway)
	var go := _button("To battle", func(): _start_battle())
	col.add_child(go)
	right.add_child(col)
	page.add_child(right)
	page.visibility_changed.connect(func(): svc.visible = page.visible)
	_select(_selected)
	return page

static func _fmt(v: float, step: float) -> String:
	return str(roundi(v)) if step >= 1.0 else str(snappedf(v, step))

func _slider_row(text: String, lo: float, hi: float, step: float, value: float, cb: Callable) -> Control:
	var row := VBoxContainer.new()
	var l := _label("%s: %s" % [text, _fmt(value, step)], 15)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(280, 20)
	s.value_changed.connect(func(v):
		l.text = "%s: %s" % [text, _fmt(v, step)]
		cb.call(v))
	row.add_child(s)
	return row

func _settings_page() -> Control:
	var p := _panel(Rect2(340, 110, 560, 680))
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 5)
	col.add_child(_slider_row("Mouse sensitivity", 0.3, 3.0, 0.05, _settings.mouse_sensitivity, func(v): _settings.mouse_sensitivity = v))
	col.add_child(_slider_row("Instructor response (smooth .. sharp)", 0.0, 1.0, 0.05, _settings.instructor_response, func(v): _settings.instructor_response = v))
	col.add_child(_slider_row("Field of view", 55.0, 90.0, 1.0, _settings.fov, func(v): _settings.fov = v))
	col.add_child(_slider_row("Volume", 0.0, 1.0, 0.05, _settings.master_volume, func(v): _settings.master_volume = v))
	col.add_child(_slider_row("Stick response curve", 0.0, 1.0, 0.05, _settings.joy_curve, func(v): _settings.joy_curve = v))
	col.add_child(_slider_row("Stick deadzone", 0.0, 0.3, 0.01, _settings.joy_deadzone, func(v): _settings.joy_deadzone = v))
	col.add_child(_slider_row("HOTAS throttle axis (-1 = off)", -1, 7, 1, _settings.joy_throttle_axis, func(v): _settings.joy_throttle_axis = int(v)))
	col.add_child(_slider_row("3D resolution", 0.5, 1.0, 0.05, _settings.render_scale, func(v): _settings.render_scale = v))
	var opts := HBoxContainer.new()
	var msaa := OptionButton.new()
	for m in [0, 2, 4, 8]:
		msaa.add_item("Anti-aliasing off" if m == 0 else "Anti-aliasing %dx" % m, m)
	msaa.selected = [0, 2, 4, 8].find(_settings.msaa)
	msaa.item_selected.connect(func(i): _settings.msaa = [0, 2, 4, 8][i])
	opts.add_child(msaa)
	var units := OptionButton.new()
	units.add_item("km/h, m")
	units.add_item("mph, ft")
	units.selected = 1 if _settings.units == "imperial" else 0
	units.item_selected.connect(func(i): _settings.units = "imperial" if i == 1 else "metric")
	opts.add_child(units)
	col.add_child(opts)
	var keys := OptionButton.new()
	keys.add_item("Flight keys override the mouse aim on their axis")
	keys.add_item("Flight keys take over the aircraft (mouse looks around)")
	keys.selected = 1 if _settings.key_mode == "handoff" else 0
	keys.item_selected.connect(func(i): _settings.key_mode = "handoff" if i == 1 else "override")
	col.add_child(keys)
	var law := OptionButton.new()
	law.add_item("Mouse aim: instructor (hand-tuned)")
	law.add_item("Mouse aim: neural network (trained for the quickest settle)")
	law.selected = 1 if _settings.aim_law == "neural" else 0
	law.item_selected.connect(func(i): _settings.aim_law = "neural" if i == 1 else "instructor")
	col.add_child(law)
	for item: Array in [["Stronger rudder in mouse aim", "stronger_rudder"], ["Invert mouse Y", "invert_y"], ["Fullscreen", "fullscreen"], ["Vertical sync", "vsync"], ["Shadows", "shadows"], ["Clouds", "clouds"], ["Colour-blind team colours (blue / orange)", "colorblind"]]:
		var c := CheckBox.new()
		c.text = item[0]
		var key: String = item[1]
		c.button_pressed = _settings.get(key)
		c.toggled.connect(func(on): _settings.set(key, on))
		col.add_child(c)
	col.add_child(_button("Apply and back", func():
		_settings.apply()
		_settings.save_settings()
		_show("main")))
	p.add_child(col)
	return p

func _bindings_page() -> Control:
	var p := _panel(Rect2(340, 130, 600, 560))
	var outer := VBoxContainer.new()
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 440)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	for item: Array in REBINDABLE:
		var action: String = item[0]
		grid.add_child(_label(item[1], 16))
		var b := Button.new()
		b.custom_minimum_size = Vector2(220, 30)
		b.pressed.connect(func(): _begin_rebind(action))
		_bind_buttons[action] = b
		grid.add_child(b)
	scroll.add_child(grid)
	outer.add_child(scroll)
	var row := HBoxContainer.new()
	row.add_child(_button("Reset to defaults", func():
		_settings.reset_bindings()
		_refresh_bindings()))
	row.add_child(_button("Save and back", func():
		_settings.save_settings()
		_show("main")))
	outer.add_child(row)
	p.add_child(outer)
	_refresh_bindings()
	return p

## Plane elos from the official matchmaker (aircraft id -> 0-100), when fetched.
static var official_elo: Dictionary = {}
## The official matchmaker's address (players can change it on the page).
const OFFICIAL_MATCHMAKER := "http://77.42.18.89:8090"
## Page to show when the menu opens (an official battle returns to its queue page).
static var return_page := ""
static var _auto_queued := false
var _queue: OfficialQueue
var _official_status: Label
var _official_pick := ""
var _official_picker: Control
var _official_choice: Label
var _browser: ServerBrowser
var _server_list: ItemList
var _servers: Array = []
var _browser_status: Label

func _multiplayer_page() -> Control:
	var p := _panel(Rect2(300, 130, 940, 560))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	# Server list.
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 8)
	left.add_child(_label("Servers", 18))
	_server_list = ItemList.new()
	_server_list.custom_minimum_size = Vector2(520, 380)
	left.add_child(_server_list)
	_browser_status = _label("", 13)
	left.add_child(_browser_status)
	var lrow := HBoxContainer.new()
	lrow.add_child(_button("Refresh", _refresh_servers))
	lrow.add_child(_button("Add address to favourites", func(): _add_favourite()))
	left.add_child(lrow)
	cols.add_child(left)
	# Join / host.
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.add_child(_label("Pilot name", 15))
	var name_edit := LineEdit.new()
	name_edit.text = _settings.battle.get("player_name", "Pilot")
	name_edit.max_length = 24
	col.add_child(name_edit)
	col.add_child(_label("Server address / port", 15))
	var row := HBoxContainer.new()
	_addr_edit = LineEdit.new()
	_addr_edit.text = _settings.battle.get("address", "127.0.0.1")
	_addr_edit.custom_minimum_size = Vector2(220, 0)
	row.add_child(_addr_edit)
	_port_spin = SpinBox.new()
	_port_spin.min_value = 1024
	_port_spin.max_value = 65535
	_port_spin.value = _settings.battle.get("port", NetSession.DEFAULT_PORT)
	row.add_child(_port_spin)
	col.add_child(row)
	col.add_child(_label("Server password (if it has one)", 15))
	var pw := LineEdit.new()
	pw.secret = true
	pw.max_length = 64
	col.add_child(pw)
	var dl := CheckBox.new()
	dl.text = "Download aircraft and maps the server uses"
	dl.button_pressed = _settings.battle.get("allow_downloads", true)
	col.add_child(dl)
	col.add_child(_label("Server list (master server URL, optional)", 13))
	var master := LineEdit.new()
	master.text = _settings.battle.get("master_url", "")
	master.placeholder_text = "https://..."
	master.text_changed.connect(func(t): _settings.battle.master_url = t.strip_edges())
	col.add_child(master)
	var go := func(mode: String):
		_settings.battle.player_name = name_edit.text.strip_edges() if name_edit.text.strip_edges() != "" else "Pilot"
		_settings.battle.address = _addr_edit.text.strip_edges()
		_settings.battle.port = int(_port_spin.value)
		_settings.battle.allow_downloads = dl.button_pressed
		_start_battle(mode, pw.text)
	col.add_child(_button("Join", func(): go.call("client")))
	col.add_child(_button("Host battle", func(): go.call("host")))
	col.add_child(_label("Hosting uses the map, aircraft and bot\nsettings from the hangar.", 12))
	col.add_child(_button("Back", func(): _show("main")))
	cols.add_child(col)
	p.add_child(cols)
	_browser = ServerBrowser.new()
	add_child(_browser)
	_browser.found.connect(_on_server_found)
	_browser.finished.connect(func(): _browser_status.text = "%d server(s)" % _servers.size() if not _servers.is_empty() else "No servers found. Enter an address to join directly.")
	_browser.master_failed.connect(func(r): _browser_status.text = r)
	_server_list.item_selected.connect(func(i: int):
		var e: Dictionary = _servers[i]
		_addr_edit.text = e.address
		_port_spin.value = e.port)
	_server_list.item_activated.connect(func(_i): go.call("client"))
	p.visibility_changed.connect(func(): if p.visible: _refresh_servers())
	return p

var _addr_edit: LineEdit
var _port_spin: SpinBox

func _refresh_servers() -> void:
	_servers.clear()
	_server_list.clear()
	_browser_status.text = "Searching ..."
	_browser.refresh(_settings.battle.get("master_url", ""), _settings.battle.get("favourites", []))

func _on_server_found(e: Dictionary) -> void:
	var info: Dictionary = e.info
	var compatible: bool = int(info.get("protocol", 0)) == NetSession.PROTOCOL
	var text := "%s%s   %s   %d/%d players (+%d bots)   %d ms%s" % [
		"[locked] " if info.get("password", false) else "", NetSession.clean_text(str(info.get("name", "?")), 40),
		NetSession.clean_text(str(info.get("map", "")), 30), int(info.get("players", 0)), int(info.get("max", 0)),
		int(info.get("bots", 0)), e.ping_ms, "" if compatible else "   (different version)"]
	_servers.append(e)
	var i := _server_list.add_item(text)
	_server_list.set_item_tooltip(i, "%s:%d (%s)" % [e.address, e.port, e.source])
	if not compatible:
		_server_list.set_item_custom_fg_color(i, Color(1, 1, 1, 0.4))

func _add_favourite() -> void:
	var f: Array = _settings.battle.get("favourites", [])
	var addr := "%s:%d" % [_addr_edit.text.strip_edges(), int(_port_spin.value)]
	if not addr in f:
		f.append(addr)
	_settings.battle.favourites = f
	_settings.save_settings()
	_browser_status.text = "Saved %s" % addr

func _refresh_bindings() -> void:
	for action: String in _bind_buttons:
		_bind_buttons[action].text = "press a key..." if action == _waiting_action else _settings.event_text(action)

func _begin_rebind(action: String) -> void:
	_waiting_action = action
	_refresh_bindings()

func _input(event: InputEvent) -> void:
	if _waiting_action == "":
		return
	var ok: bool = (event is InputEventKey and event.pressed) or (event is InputEventMouseButton and event.pressed) or (event is InputEventJoypadButton and event.pressed)
	if not ok:
		return
	if event is InputEventKey and event.physical_keycode == KEY_ESCAPE:
		_waiting_action = ""
	else:
		_settings.rebind(_waiting_action, event)
		_waiting_action = ""
	_refresh_bindings()
	get_viewport().set_input_as_handled()

# ---- actions -------------------------------------------------------------------------

static func _spec(id: String) -> AircraftSpec:
	return Content.aircraft(id)

func _select(id: String) -> void:
	_selected = id
	_settings.battle.aircraft = id
	var s := _spec(id)
	if _preview_model:
		_preview_model.queue_free()
	_preview_model = ModelBuilder.build(s)
	_preview_root.add_child(_preview_model)
	var guns := {}
	for g: Array in s.guns:
		var name_: String = Guns.get_preset(g[0]).name
		guns[name_] = guns.get(name_, 0) + 1
	var gun_text := ", ".join(guns.keys().map(func(k): return "%d x %s" % [guns[k], k]))
	var mil_hp := 0.0
	for pt in s.power_mil:
		mil_hp = maxf(mil_hp, pt.y)
	var pack := Content.aircraft_pack(id)
	var from := "" if pack == "core" else "\n[color=#9ab]From pack \"%s\"[/color]" % Content.packs[pack].name
	var elo := int(official_elo.get(id, s.plane_elo))
	_card.text = "[font_size=24][b]%s[/b][/font_size]   plane elo %d\n\nTop speed  %d km/h at %d m\nClimb  %.1f m/s\nMass  %d kg   Span  %.1f m\nPower  ~%d hp\nArmament  %s\nG limit  %.0f" % [
		s.display_name, elo, roundi(s.ref_top_speed_kmh), roundi(s.ref_top_speed_alt_m), s.ref_climb_ms,
		roundi(s.mass), s.wingspan, roundi(mil_hp), gun_text, s.g_limit] + from

func _start_battle(mode := "offline", password := "") -> void:
	_settings.save_settings()
	var battle := load("res://scenes/battle.gd")
	battle.config = _settings.battle.duplicate()
	battle.config.net = mode
	battle.config.password = password
	get_tree().change_scene_to_file("res://scenes/battle.tscn")

## Free flight: pick an aircraft and a map, then fly alone (T spawns a target drone).
func _freeflight_page() -> Control:
	var p := _panel(Rect2(300, 130, 900, 560))
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 28)
	var left := VBoxContainer.new()
	left.add_child(_label("Free flight", 22))
	var choice := _label("", 16)
	var pick := func(id: String):
		_settings.battle.aircraft = id
		choice.text = "Flying: " + Content.aircraft(id).display_name
	left.add_child(_aircraft_picker(pick, Vector2(460, 380), _settings.battle.get("aircraft", "")))
	left.add_child(choice)
	cols.add_child(left)
	var right := VBoxContainer.new()
	right.add_theme_constant_override("separation", 10)
	right.custom_minimum_size = Vector2(340, 0)
	right.add_child(_label("Map", 15))
	var maps := OptionButton.new()
	var map_ids := Content.map_ids()
	for id: String in map_ids:
		maps.add_item(Content.map(id).display_name)
	maps.selected = maxi(0, map_ids.find(_settings.battle.get("map", "coast")))
	maps.item_selected.connect(func(i): _settings.battle.map = map_ids[i])
	right.add_child(maps)
	var help := _label("In the air: T spawns a target drone, R starts again, Esc for the menu (change aircraft there).", 14)
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.custom_minimum_size = Vector2(320, 0)
	right.add_child(help)
	right.add_child(_button("Fly", _free_flight))
	right.add_child(_button("Back", func(): _show("main")))
	cols.add_child(right)
	p.add_child(cols)
	pick.call(_settings.battle.get("aircraft", "spitfire_mk5") if Content.has_aircraft(_settings.battle.get("aircraft", "")) else "spitfire_mk5")
	return p

func _free_flight() -> void:
	_settings.save_settings()
	get_tree().change_scene_to_file("res://scenes/test_flight.tscn")
