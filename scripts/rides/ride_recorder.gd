class_name RideRecorder
extends RideFile
## Writes one ride to `RideLog.DIR` (issue #26). It only reads the live scene, from outside, so no
## game script carries recording code.

## Beside a recording's name while a program is taking it. Making a folder is the one step only one
## program can win: looking for the file first and creating it after leaves a gap for another.
const CLAIM := ".claim"
const MOST_IN_A_SECOND := 99


## Opens the ride's file under a name nobody has: `RideLog.numbered` steps past every one that is
## there, itself or its frames file. False (and an error) when the disk refuses.
func open(ride_id: String, when := Time.get_datetime_dict_from_system()) -> bool:
	DirAccess.make_dir_recursive_absolute(RideLog.DIR)
	var first := RideLog.DIR.path_join(RideLog.file_name(ride_id, when))
	for number in range(1, MOST_IN_A_SECOND + 1):
		var at := RideLog.numbered(first, number)
		if DirAccess.make_dir_absolute(at + CLAIM) == ERR_ALREADY_EXISTS:
			continue
		var is_free := not (
			FileAccess.file_exists(at) or FileAccess.file_exists(FrameLog.path_beside(at))
		)
		var opened := is_free and open_file(at, RideLog.COLUMNS, Time.get_ticks_usec())
		DirAccess.remove_absolute(at + CLAIM)
		if is_free:
			return opened
	push_error("%s: no free name" % first)
	return false


func record(ride: Node) -> void:
	if not is_open():
		return
	var sample := RideRecorder.sample(ride)
	var now := Time.get_ticks_usec()
	sample["time_s"] = (now - started_usec) / 1000000.0
	sample["tick"] = Engine.get_physics_frames()
	add(sample, now)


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
		"view_pitch_deg": rad_to_deg(atan2(view.y, Vector2(view.x, view.z).length())),
		"held": player.frozen,
		"glance": player.glancing,
	}
	if ride.has_method("player_progress"):
		var progress: float = ride.call("player_progress")
		taken["progress_m"] = progress
		taken["loop"] = loop_of(ride)
		taken["void_gap_m"] = progress - (ride.get("void_logic") as VoidLogic).progress
	var station := ride.get_node_or_null("HUD/StationLabel") as Label
	if station:
		taken["station"] = station.text
	return taken


## The loop the ride is on; null in a scene without one.
static func loop_of(ride: Node) -> Variant:
	var course := ride as Course
	return course.loop_logic.loop_count if course else ride.get("loop")


## `Player._physics_process`'s own test for a wall ride, on the state the tick left.
static func _is_riding(player: Player) -> bool:
	var forward_speed := -(player.transform.basis.inverse() * player.velocity).z
	return WallrunLogic.can_wallrun(
		player.is_grounded(), WallrunLogic.is_rideable_normal(player._wall_normal()), forward_speed
	)
