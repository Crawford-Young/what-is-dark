extends SceneTree
## just ride-report <file or folder> — reads the recordings of the rides download and prints what
## each one answers (issue #26). A folder reports on every ride in it. Exit 0 when at least one
## of the files was a recording, 2 when none was or the arguments name none.
##
## The arguments are the caller's folder and the path: `--path` moves Godot into the project, so a
## relative path has to be put back where it was typed.

const USAGE := "usage: just ride-report <file or folder>"


## `{path, error}` from the user args. `path` is "" when nothing was typed.
static func resolve(args: PackedStringArray) -> Dictionary:
	if args.size() != 2:
		return {"path": "", "error": USAGE}
	if args[1].is_empty() or args[1].is_absolute_path():
		return {"path": args[1], "error": "" if not args[1].is_empty() else USAGE}
	return {"path": args[0].path_join(args[1]).simplify_path(), "error": ""}


func _initialize() -> void:
	var asked := resolve(OS.get_cmdline_user_args())
	if not str(asked["error"]).is_empty():
		_stop(asked["error"])
		return
	var path: String = asked["path"]
	if not FileAccess.file_exists(path) and not DirAccess.dir_exists_absolute(path):
		_stop("no such file or folder: %s" % path)
		return
	var folder := path.get_base_dir() if FileAccess.file_exists(path) else path
	var pairs := pairs_of(path)
	if pairs.is_empty():
		_stop("no recording in %s: a ride is a .csv file" % path)
		return
	await process_frame  # an answer may build a lab, whose _ready runs only once the tree does
	var found := false
	for pair in pairs:
		var ride: Variant = _text(folder, pair["ride"])
		var frames: Variant = _text(folder, pair["frames"])
		found = found or RideReport.is_recording(ride) or RideReport.is_recording(frames)
		var shown := RideReport.named(pair) + ".csv"
		print("\n".join(RideReport.lines(shown, ride, frames, LabSurvey.of)) + "\n")
	if not found:
		_stop("no recording in %s" % path)
		return
	quit(0)


## The rides in a folder, or the one a file belongs to, with the other file beside it.
static func pairs_of(path: String) -> Array[Dictionary]:
	if not FileAccess.file_exists(path):
		return RideReport.pair_up(DirAccess.get_files_at(path))
	return RideReport.pair_up(DirAccess.get_files_at(path.get_base_dir())).filter(
		func(pair: Dictionary) -> bool: return pair.values().has(path.get_file())
	)


static func _text(folder: String, file_name: String) -> Variant:
	return null if file_name.is_empty() else text_of(folder.path_join(file_name))


## A file's text, a "?" for each zero byte: a power cut can leave some, and a string ends at the
## first, which would hide the rest of the ride.
static func text_of(path: String) -> String:
	var bytes := FileAccess.get_file_as_bytes(path)
	var zero := bytes.find(0)
	while zero >= 0:
		bytes[zero] = ord("?")
		zero = bytes.find(0, zero + 1)
	return bytes.get_string_from_utf8()


func _stop(message: String) -> void:
	printerr(message)
	quit(2)
