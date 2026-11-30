extends SceneTree
## Runs the model import like the menu does (download the pinned importer, then import), for
## checking it end to end:  godot --headless --path . -s res://tools/model_import_check.gd -- <IL-2 folder>

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var install: String = args[0] if not args.is_empty() else ModelImport.candidates().front()
	print("install: ", install, " valid: ", ModelImport.is_install(install))
	var mi := ModelImport.new()
	root.add_child(mi)
	mi.progress.connect(func(t, n): if n % 40 == 0: print(t))
	var done := [false, false, ""]
	mi.finished.connect(func(ok, t): done[0] = true; done[1] = ok; done[2] = t)
	if not ModelImport.tool_ready():
		mi.download_tool()
		while not done[0]:
			await process_frame
		print("download: ", done[1], " ", done[2])
		if not done[1]:
			quit(1)
			return
		done[0] = false
	mi.run(install)
	while not done[0]:
		await process_frame
	print("import: ", done[1], " ", done[2])
	print("models: ", ImportedModels.count(), " bf109: ", ImportedModels.has_model("air.BF_109F4"))
	quit(0 if done[1] else 1)
