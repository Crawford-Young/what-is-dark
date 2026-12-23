class_name FrameRecorder
extends RideFile
## Writes a ride's frames file (`FrameLog`, issue #26). Whoever owns it calls `record()` once per
## drawn frame, right after the frame has been handed over for display.

const SETTINGS_USEC := 1000000  ## how often the screen is asked; a new window size shows at once
const VSYNC: Array[String] = ["disabled", "enabled", "adaptive", "mailbox"]  ## by `VSyncMode`

var _card: String
var _driver: String
var _viewport: RID
var _last_usec := 0
var _settings: Dictionary
var _window := Vector2i(-1, -1)
var _asked_usec := 0


## Asks for the card here, before the ride is up: Windows takes a while to name the driver.
func _init() -> void:
	_card = FrameLog.known(RenderingServer.get_video_adapter_name())
	_driver = FrameLog.UNKNOWN
	if _card != FrameLog.UNKNOWN:
		var parts := PackedStringArray([
			RenderingServer.get_current_rendering_driver_name(),
			RenderingServer.get_video_adapter_api_version(),
			RenderingServer.get_current_rendering_method(),
		])
		parts.append_array(OS.get_video_adapter_driver_info())
		_driver = " ".join(parts)


## `started` is the ride file's `started_usec`, so both files are on one clock.
func open(ride_path: String, started: int) -> bool:
	_viewport = (Engine.get_main_loop() as SceneTree).root.get_viewport_rid()
	if not open_file(FrameLog.path_beside(ride_path), FrameLog.COLUMNS, started):
		return false
	_last_usec = started
	RenderingServer.viewport_set_measure_render_time(_viewport, true)
	return true


func record(loop: Variant, window: Vector2i) -> void:
	if not is_open():
		return
	var now := Time.get_ticks_usec()
	var row := FrameLog.frame(
		now - started_usec, now - _last_usec,
		_gpu_ms() if rows >= FrameLog.GPU_ROWS_LATE else 0.0, loop
	)
	_last_usec = now
	if window != _window or now - _asked_usec >= SETTINGS_USEC:
		_window = window
		_asked_usec = now
		var settings := _read_settings()
		if settings != _settings:
			_settings = settings
			row.merge(settings)
	add(row, now)


## Time went by with nothing drawn: the next frame counts from here.
func skip() -> void:
	_last_usec = Time.get_ticks_usec()


func close() -> void:
	if is_open():
		RenderingServer.viewport_set_measure_render_time(_viewport, false)
	super()


func _gpu_ms() -> float:
	return RenderingServer.viewport_get_measured_render_time_gpu(_viewport)


func _read_settings() -> Dictionary:
	return {
		"card": _card,
		"driver": _driver,
		"window": "%dx%d" % [_window.x, _window.y],
		"refresh_hz": FrameLog.refresh(DisplayServer.screen_get_refresh_rate()),
		"vsync": (
			FrameLog.UNKNOWN if RideSession.is_headless()
			else VSYNC[DisplayServer.window_get_vsync_mode()]
		),
	}
