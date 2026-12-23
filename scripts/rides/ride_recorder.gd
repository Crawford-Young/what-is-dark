class_name RideRecorder
extends RefCounted
## Writes one ride to `RideLog.DIR` (issue #26). It only reads the live scene, from outside, so no
## game script carries recording code.

const FLUSH_USEC := 1000000  ## the most a killed program can lose

var path := ""
var rows := 0

var _file: FileAccess
var _started_usec := 0
var _flushed_usec := 0


## Opens the ride's file. False (and an error) when the disk refuses.
func open(ride_id: String) -> bool:
	DirAccess.make_dir_recursive_absolute(RideLog.DIR)
	path = RideLog.DIR.path_join(
		RideLog.file_name(ride_id, Time.get_datetime_dict_from_system())
	)
	_file = FileAccess.open(path, FileAccess.WRITE)
	if _file == null:
		push_error("%s: %s" % [path, error_string(FileAccess.get_open_error())])
		return false
	_file.store_line(RideLog.header())
	_file.flush()
	_started_usec = Time.get_ticks_usec()
	_flushed_usec = _started_usec
	return true


func record(ride: Node) -> void:
	if _file == null:
		return
	var sample := RideRecorder.sample(ride)
	var now := Time.get_ticks_usec()
	sample["time_s"] = (now - _started_usec) / 1000000.0
	sample["tick"] = Engine.get_physics_frames()
	_file.store_line(RideLog.row(sample))
	rows += 1
	if now - _flushed_usec >= FLUSH_USEC:
		_file.flush()
		_flushed_usec = now


func close() -> void:
	if _file:
		_file.close()
	_file = null


## The rider and the lap as they stand after a tick. A course has progress, a loop and a void; so
## does the pursuit lab, under the same names; the other labs have only their station.
static func sample(ride: Node) -> Dictionary:
	var player := ride.get_node("Player") as Player
	var at := player.global_position
	var velocity := player.velocity
	var view := player.camera_forward()
	var taken := {
		"x": at.x, "y": at.y, "z": at.z,
		"vx": velocity.x, "vy": velocity.y, "vz": velocity.z,
		"on_floor": player.is_grounded(),
		"riding": _is_riding(player),
		"view_yaw_deg": rad_to_deg(atan2(-view.x, -view.z)),
	}
	if ride.has_method("player_progress"):
		var course := ride as Course
		var progress: float = ride.call("player_progress")
		taken["progress_m"] = progress
		taken["loop"] = course.loop_logic.loop_count if course else ride.get("loop")
		taken["void_gap_m"] = progress - (ride.get("void_logic") as VoidLogic).progress
	var station := ride.get_node_or_null("HUD/StationLabel") as Label
	if station:
		taken["station"] = station.text
	return taken


## `Player._physics_process`'s own test for a wall ride, on the state the tick left.
static func _is_riding(player: Player) -> bool:
	var forward_speed := -(player.transform.basis.inverse() * player.velocity).z
	return WallrunLogic.can_wallrun(
		player.is_grounded(), WallrunLogic.is_rideable_normal(player._wall_normal()), forward_speed
	)
