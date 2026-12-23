extends SceneTree
## Writes the rides download's text files into the folder named after `--`: how to use it, and the
## licences of the engine and of what the engine is built from (their notices must ship with it).

const RULE := "\n----------------------------------------\n"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("usage: -s tools/rides/write_texts.gd -- <folder>")
		quit(2)
		return
	var wrote := _write(args[0].path_join("READ ME.txt"), RideEntries.read_me())
	wrote = _write(args[0].path_join("GODOT LICENCE.txt"), _licences()) and wrote
	quit(0 if wrote else 1)


func _licences() -> String:
	var parts: Array[String] = [
		"This program is made with Godot Engine, https://godotengine.org\n\n"
		+ Engine.get_license_text(),
		"Godot Engine contains the works below. The full licence texts follow them.",
	]
	for component in Engine.get_copyright_info():
		for part in component["parts"]:
			parts.append("%s\nCopyright: %s\nLicence: %s" % [
				component["name"], "\n           ".join(PackedStringArray(part["copyright"])),
				part["license"],
			])
	var texts := Engine.get_license_info()
	for licence in texts:
		parts.append("%s\n\n%s" % [licence, texts[licence]])
	return RULE.join(parts) + "\n"


func _write(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		printerr("%s: %s" % [path, error_string(FileAccess.get_open_error())])
		return false
	# Windows' line ends, for whatever opens it.
	return file.store_string(text.replace("\n", "\r\n"))
