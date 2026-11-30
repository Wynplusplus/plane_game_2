extends SceneTree
## Headless test runner:
##   godot --headless --path . --fixed-fps 120 -s res://tests/run_tests.gd [-- <filter>]
## Runs every test_* method of every tests/test_*.gd (methods may await physics frames).
## Exit code 1 on any failure. <filter> matches a substring of "file:method".

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var filter := ""
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		filter = args[0]
	var passed := 0
	var failed: Array[String] = []
	var files := Array(DirAccess.get_files_at("res://tests"))
	files.sort()
	for file: String in files:
		if not (file.begins_with("test_") and file.ends_with(".gd")):
			continue
		var script: GDScript = load("res://tests/" + file)
		if script == null or not script.can_instantiate():
			if filter == "" or file.contains(filter):
				failed.append(file.get_basename() + " (script failed to load)")
				print("  FAIL %s: script failed to load" % file)
				if OS.get_environment("GITHUB_ACTIONS") == "true":
					print("::error title=%s::script failed to load" % file)
			continue
		for method: Dictionary in script.get_script_method_list():
			var name: String = method.name
			if not name.begins_with("test_"):
				continue
			var label := "%s:%s" % [file.get_basename(), name]
			if filter != "" and not label.contains(filter):
				continue
			var case: TestCase = script.new()
			case.tree = self
			var started := Time.get_ticks_msec()
			await case.call(name)
			case.cleanup()
			if case.checks == 0 and case.errors.is_empty():
				case.errors.append("no checks ran (script error before the first check?)")
			var ms := Time.get_ticks_msec() - started
			if case.errors.is_empty():
				passed += 1
				print("  PASS %s (%d ms)" % [label, ms])
			else:
				failed.append(label)
				print("  FAIL %s (%d ms)" % [label, ms])
				for e in case.errors:
					print("       - " + e)
				if OS.get_environment("GITHUB_ACTIONS") == "true":
					# Annotations are visible on the run page without the logs.
					print("::error title=%s::%s | %s" % [label, "; ".join(case.errors).left(400), " / ".join(case.log_lines).left(300)])
			for line in case.log_lines:
				print("       | " + line)
	print("%d passed, %d failed" % [passed, failed.size()])
	quit(1 if failed.size() > 0 else 0)
