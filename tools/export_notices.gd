extends SceneTree
## Release-only tool. Ships the notices from the exact engine used for export,
## without an online lookup or a dependency on the source checkout at play time.

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		quit(2)
		return
	var file := FileAccess.open(args[0], FileAccess.WRITE)
	if file == null:
		quit(1)
		return
	file.store_line("Godot Engine %s · https://godotengine.org/license" % Engine.get_version_info().string)
	file.store_line(Engine.get_license_text())
	for component in Engine.get_copyright_info():
		file.store_line("\n" + str(component.name))
		for part in component.parts:
			file.store_line("  Files: " + ", ".join(part.files))
			for owner in part.copyright:
				file.store_line("  " + str(owner))
			file.store_line("  License: " + str(part.license))
	var licenses := Engine.get_license_info()
	var names := licenses.keys()
	names.sort()
	for title in names:
		file.store_line("\n" + str(title) + "\n" + str(licenses[title]))
	file.close()
	quit(0)
