class_name FrameLog
extends RefCounted
## The format of the frames file beside a ride's recording (issue #26): CSV, one row per drawn
## frame, for "does it run smoothly on this graphics card".
##
## `time_s` is the ride file's own clock at the end of the frame, `frame_ms` the wall clock since
## the frame before it (the first row: since the ride began). While the window is minimised nothing
## is drawn: no rows, and the next `frame_ms` leaves that time out, so it shows only in `time_s`.
## `gpu_ms` is what the graphics card needed for the frame `GPU_ROWS_LATE` rows further UP: the
## engine reads its timers that much later. Empty where nothing was measured, and on the first
## `GPU_ROWS_LATE` rows, whose times would be from before the ride.
## Two rows late holds only where `driver` starts with `vulkan` (measured) or `d3d12` (inferred: it
## has the same frame queue). On OpenGL it is 6, so there rows 3 to 6 are from before the ride too.
## The last five cells stand on the first row and on any row where one of them changed. `refresh_hz`
## is the screen's; what the system doesn't say is `UNKNOWN`.
## Headless draws nothing: a row is then a turn of the main loop, with an `UNKNOWN` card.

const COLUMNS: Array[String] = [
	"time_s", "frame_ms", "gpu_ms", "loop", "card", "driver", "window", "refresh_hz", "vsync",
]
const UNKNOWN := "unknown"
const GPU_ROWS_LATE := 2  ## Godot's frame queue: `vsync/frame_queue_size` 2 gives 2, 3 gives 3


static func path_beside(ride_path: String) -> String:
	return ride_path.get_basename() + "_frames." + ride_path.get_extension()


## A row's own four cells. `loop` is null where the scene has none, `gpu_ms` 0 when not measured.
static func frame(since_start_usec: int, frame_usec: int, gpu_ms: float, loop: Variant) -> Dictionary:
	return {
		"time_s": since_start_usec / 1000000.0,
		"frame_ms": frame_usec / 1000.0,
		"gpu_ms": gpu_ms if gpu_ms > 0.0 else null,
		"loop": loop,
	}


static func known(text: String) -> String:
	return UNKNOWN if text.is_empty() else text


## The engine says -1 or NaN for a screen it knows nothing of.
static func refresh(hz: float) -> Variant:
	return hz if hz > 0.0 else UNKNOWN
