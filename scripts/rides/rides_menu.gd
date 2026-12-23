class_name RidesMenu
extends Control
## The rides download's first page (issue #26): the rides of `RideEntries`, by mouse or by arrows
## and Enter. `project.godot`'s `run/main_scene.rides` opens it, in an export with the `rides`
## feature only.

const FONT_SIZE := 15  ## in a window `FONT_WINDOW` high; text grows with the window
const FONT_WINDOW := 720
const TITLE_SHARE := 1.35  ## a title's size over the text's
const TITLE_COLUMN := 16.0  ## the titles' column, in text sizes
const DIM := Color(0.72, 0.74, 0.78)

## The ride the list opens on: the last one ridden.
static var _last := 0

var _starting := false
var _titles: Array[Label] = []

@onready var _rows: VBoxContainer = %Rows
@onready var _note: Label = %Note


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	theme = Theme.new()
	var entries := RideEntries.all()
	for i in entries.size():
		_rows.add_child(_row(i, entries[i]))
	(%Keys as Label).text = "In every ride:  " + "    ".join(
		RideEntries.COMMON_KEYS.map(func(key: Array) -> String: return "%s: %s" % key)
	)
	_note.text = RideEntries.RECORDINGS_NOTE
	(%Folder as Button).pressed.connect(_open_folder)
	resized.connect(_fit_text)
	_fit_text()
	ride_buttons()[_last].grab_focus()
	if RidesCheck.is_asked_for() and not get_tree().root.has_node(RidesCheck.NODE_NAME):
		get_tree().root.add_child.call_deferred(RidesCheck.new())


func ride_buttons() -> Array[Button]:
	var buttons: Array[Button] = []
	for row in _rows.get_children():
		buttons.append(row.get_child(0) as Button)
	return buttons


func start(index: int) -> void:
	if _starting:
		return
	_starting = true
	var entry := RideEntries.all()[index]
	_note.text = "Opening %s ..." % entry["title"]
	# Opening holds the program up, so the words need a frame of their own first.
	for frame in 2:
		await get_tree().process_frame
	var session := RideSession.new(entry)
	get_tree().root.add_child(session)
	var error := session.begin()
	if error != OK:
		session.free()
		_note.text = "%s did not open (%s)." % [entry["title"], error_string(error)]
		push_error(_note.text)
		_starting = false
		return
	_last = index


## A row is one wide button under its words, so all of it takes the click and the focus.
func _row(index: int, entry: Dictionary) -> Control:
	var row := MarginContainer.new()
	var button := Button.new()
	button.pressed.connect(start.bind(index))
	button.mouse_entered.connect(button.grab_focus)
	row.add_child(button)

	var inset := MarginContainer.new()
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side in ["left", "right"]:
		inset.add_theme_constant_override("margin_" + side, 14)
	for side in ["top", "bottom"]:
		inset.add_theme_constant_override("margin_" + side, 5)
	row.add_child(inset)
	var columns := HBoxContainer.new()
	columns.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset.add_child(columns)

	var title := _words("%d  %s" % [index + 1, entry["title"]])
	title.size_flags_horizontal = Control.SIZE_FILL
	_titles.append(title)
	columns.add_child(title)
	var about := VBoxContainer.new()
	about.mouse_filter = Control.MOUSE_FILTER_IGNORE
	about.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	about.alignment = BoxContainer.ALIGNMENT_CENTER
	about.add_theme_constant_override("separation", 0)
	about.add_child(_words(entry["judge"]))
	var keys := _words(entry["keys"])
	keys.add_theme_color_override("font_color", DIM)
	about.add_child(keys)
	columns.add_child(about)
	return row


func _words(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _fit_text() -> void:
	var text_size := maxi(roundi(size.y * FONT_SIZE / FONT_WINDOW), 8)
	theme.default_font_size = text_size
	for title in _titles + [%Heading as Label]:
		title.add_theme_font_size_override("font_size", roundi(text_size * TITLE_SHARE))
	for title in _titles:
		title.custom_minimum_size.x = text_size * TITLE_COLUMN


func _open_folder() -> void:
	DirAccess.make_dir_recursive_absolute(RideLog.DIR)
	OS.shell_show_in_file_manager(ProjectSettings.globalize_path(RideLog.DIR), true)
