class_name RideSession
extends Node
## One ride from the rides list (issue #26). It stands at the tree's root beside the ride's scene,
## never in it: it brings the scene up, says once how to get back, records, and goes back to the
## list on `BACK_KEY`.

const NODE_NAME := "RideSession"
const MENU_SCENE := "res://scenes/rides.tscn"
## Clear of the riding hand, on every keyboard, and used by no scene (`test_rides_smoke.gd`).
const BACK_KEY := KEY_BACKSPACE
const HINT_SECONDS := 5.0
const HINT_FADE := 0.5
const HINT_LAYER := 100
const HINT_FONT_SHARE := 0.03  ## of the window's height
const AFTER_THE_RIDE := 1000  ## physics priority: a row is the tick's end, not its middle

var recorder := RideRecorder.new()
var frames := FrameRecorder.new()

var _entry: Dictionary
var _ride: Node
var _hint: CanvasLayer


func _init(entry: Dictionary) -> void:
	_entry = entry
	name = NODE_NAME
	process_physics_priority = AFTER_THE_RIDE


## Swaps the ride's scene in at the end of the frame. Not OK when it does not load; the list then
## stays and this session is of no use.
func begin() -> Error:
	var error := get_tree().change_scene_to_file(_entry["scene"])
	if error == OK:
		get_tree().scene_changed.connect(_on_ride_up, CONNECT_ONE_SHOT)
	return error


func is_riding() -> bool:
	return _ride != null


func _on_ride_up() -> void:
	_ride = get_tree().current_scene
	if recorder.open(_entry["id"]):
		frames.open(recorder.path, recorder.started_usec)
	for file: RideFile in [recorder, frames]:
		file.lost.connect(_show_hint)
	RenderingServer.frame_post_draw.connect(_on_drawn)
	_show_hint()


func _physics_process(_delta: float) -> void:
	if is_riding():
		recorder.record(_ride)


## The frame has been handed over for display; it is not on the screen yet.
func _on_drawn() -> void:
	if is_riding():
		frames.record(RideRecorder.loop_of(_ride), get_window().size)


## Headless and minimised, `frame_post_draw` never comes.
func _process(_delta: float) -> void:
	if RideSession.is_headless():
		_on_drawn()
	elif not DisplayServer.window_can_draw():
		frames.skip()


static func is_headless() -> bool:
	return DisplayServer.get_name() == "headless"


func _exit_tree() -> void:
	recorder.close()
	frames.close()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or not is_riding():
		return
	if key.keycode == BACK_KEY:
		_go_back()
	elif key.keycode == KEY_L and _ride is Course:
		# A course's own L is for debug builds, and the download is a release one. In a debug build
		# both ask, and the director starts one loop at a time.
		(_ride.get_node("SwallowDirector") as SwallowDirector).begin_loop(
			_ride as Course, _ride.get_node("Player") as Player
		)


func _go_back() -> void:
	_ride = null
	get_tree().change_scene_to_file(MENU_SCENE)
	queue_free()


## How to get back, and what of the ride is not being recorded.
func _show_hint() -> void:
	end_hint()
	var text := "Backspace: back to the list"
	if not recorder.is_open():
		text += "\nThis ride is NOT recorded"
	elif not frames.is_open():
		text += "\nThe frame times are not recorded"
	_hint = CanvasLayer.new()
	_hint.layer = HINT_LAYER
	var label := Label.new()
	label.text = text
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var font_size := roundi(get_window().size.y * HINT_FONT_SHARE)
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_constant_override("outline_size", font_size / 3)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	_hint.add_child(label)
	add_child(_hint)
	var tween := _hint.create_tween()
	tween.tween_interval(HINT_SECONDS)
	tween.tween_property(label, "modulate:a", 0.0, HINT_FADE)
	tween.tween_callback(end_hint)


func end_hint() -> void:
	if _hint:
		_hint.queue_free()
	_hint = null
