extends Node3D
## Pursuit lab (4.1 T14): the pace-leash void (VoidLogic, spec §6.1) on a flat
## STRAIGHT_LENGTH straight for T15's pursuit campaign. The only lab with a
## VoidWall. Lane (travel along -Z, floor top y = 0, progress = -z):
##   speed feeder -- runway, two FEEDER_DROP ramps over a FEEDER_GAP (the surf
##     lab's transfer unit), lip at z = 0 -- then the flat straight.
## The floor runs back under the whole feeder (surf_lab XFER's catch-field
## pattern): ramp 2's faces dip below the floor top for |x| > ~3.6 m, so the
## floor meets them in a crease a low line runs straight onto, there is no
## bare floor end face at the lip, and a short transfer lands on floor.
## The feeder exists for the pull-away scenario: the T3 law takes 11.0 -> 23.5
## -> 30.7 m/s over two 7.0 m drops, above PACE_CAP 25 (two 3.0 m drops reach
## only 21.5, below it -- plan R3 M3). Before z = 0 the path offset clamps to
## progress 0.
## The lab owns its VoidLogic exactly as a Course does: posture off the camera
## and the glance, advance() every physics tick, a catch respawns. Every reset
## starts a fresh VoidLogic START_GAP behind the spawn.
## Station cycling follows the gate_lab pattern.
## Keys: N/P = next/previous station, R = restart, 0/2/5 = loop (and restart).

const STRAIGHT_SPAWN := VoidLogic.OPENING_END + 10.0  ## clear of loop 0's pursuit-free stretch, so every loop pursues from the spawn
const START_GAP := 200.0  ## void start, m behind the spawn (T15 convergence scenario)
## Sized for T15's convergence run at the measured clean-lap rate 21.8 m/s from START_GAP: the
## close is cap-limited at PACE_CAP - 21.8 = 3.2 m/s until the trail error falls to
## 3.2 / CORRECTION_GAIN = 6.4 m, then 0.5 s of decay reaches 5 m. Worst case is loop 5
## (target 25): (200 - 31.4) / 3.2 + 0.5 = 53.2 s -> 21.8 x 53.2 = 1160 m past the 160 m spawn
## = 1320 m, + 80 m runout. (Loop 0, target 60: 42.3 s, 921 m.)
const STRAIGHT_LENGTH := 1400.0
const LANE_WIDTH := 30.0  ## wide as the surf lab's fields: off-ramp landings drift ~9 m either side
const FLOOR_THICKNESS := 1.0
const LOOP_KEYS := {KEY_0: 0, KEY_2: 2, KEY_5: 5}  ## trail-target sweep (T15)

## Speed feeder: surf_lab's ramp construction and its XFER/CHAIN transfer unit.
const FACE_ANGLE_DEG := 51.34
const SPINE_PITCH_DEG := 12.0
const FEEDER_DROP := 7.0  ## per ramp (plan R3 M3)
const FEEDER_GAP := 8.0  ## lip-1 -> ramp-2 entry, the measured transfer unit
const FEEDER_STEP_DOWN := 2.0  ## ramp-2 entry sits this far below lip-1
const FEEDER_LIP_HEIGHT := 4.0  ## lip-2 spine above the straight (the surf lab's field drop)
const RAMP_HALF_WIDTHS := [6.0, 10.0]  ## ramp 2 wide to catch airstrafe drift (as XFER/CHAIN)
const RUNWAY_LENGTH := 12.0
const PAD_CLEARANCE := 0.5
const FACE_FORWARD := Vector3(0.0, 0.0, -1.0)

const POSTURE_NAMES := {Posture.AWAY: "AWAY", Posture.GLANCING: "GLANCING", Posture.FACING: "FACING"}

var loop := 0
var void_logic := VoidLogic.new()
var STATIONS: Array = []  ## populated in _ready(): [{"label", "spawn", "face"}, ...]

var _station := 0
var _lowest_geometry_y := INF
var _kill_y := -1000.0
var _last_progress := 0.0
var _last_void_progress := 0.0

@onready var _player: Player = $Player
@onready var _path: Path3D = $LanePath
@onready var _void_wall: VoidWall = $VoidWall
@onready var _speed_label: Label = $HUD/SpeedLabel
@onready var _station_label: Label = $HUD/StationLabel
@onready var _pursuit_label: Label = $HUD/PursuitLabel


func _ready() -> void:
	var curve := Curve3D.new()
	curve.add_point(Vector3.ZERO)
	curve.add_point(Vector3(0.0, 0.0, -STRAIGHT_LENGTH))
	_path.curve = curve
	STATIONS.append({"label": "STRAIGHT", "spawn": Vector3(0.0, 1.0, -STRAIGHT_SPAWN), "face": FACE_FORWARD})
	var back_z := _build_feeder()
	_add_box(Vector3(0.0, -FLOOR_THICKNESS / 2.0, (back_z - STRAIGHT_LENGTH) / 2.0),
		Vector3(LANE_WIDTH, FLOOR_THICKNESS, back_z + STRAIGHT_LENGTH), Color(0.4, 0.4, 0.42))
	_kill_y = _lowest_geometry_y - 10.0  # from the FINAL built geometry (T1's builder rule)
	_reset_to_station()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.physical_keycode
		if LOOP_KEYS.has(key):
			loop = LOOP_KEYS[key]
			_reset_to_station()
			return
		match key:
			KEY_N:
				_station = (_station + 1) % STATIONS.size()
				_reset_to_station()
			KEY_P:
				_station = (_station - 1 + STATIONS.size()) % STATIONS.size()
				_reset_to_station()
			KEY_R:
				_reset_to_station()


func _physics_process(delta: float) -> void:
	var speed := Vector2(_player.velocity.x, _player.velocity.z).length()
	_speed_label.text = "%.2f m/s" % speed
	if _player.global_position.y < _kill_y:
		_reset_to_station()
		return
	var progress := player_progress()
	var dir_to_void := _void_wall.global_position - _player.global_position
	dir_to_void.y = 0.0
	var posture := Posture.evaluate(_player.camera_forward(), dir_to_void, _player.glancing)
	void_logic.advance(progress, posture, delta, loop)
	_sync_void_wall()
	if void_logic.has_caught(progress):
		_reset_to_station()
		return
	_pursuit_label.text = "gap %.1f m / target %.1f m\nplayer %.2f m/s / void %.2f m/s\n%s" % [
		progress - void_logic.progress,
		VoidLogic.trail_target(loop) * VoidLogic.TARGET_MULT[posture],
		(progress - _last_progress) / delta,
		(void_logic.progress - _last_void_progress) / delta,
		POSTURE_NAMES[posture]]
	_last_progress = progress
	_last_void_progress = void_logic.progress


func player_progress() -> float:
	return _path.curve.get_closest_offset(_path.to_local(_player.global_position))


## The lane is straight along -z, so the sheet needs no `CourseProgress` to find its heading.
func _sync_void_wall() -> void:
	_void_wall.place(_path.to_global(Vector3(0.0, 0.0, -void_logic.progress)), FACE_FORWARD)


## Teleport to the station spawn and start a fresh void START_GAP behind it.
func _reset_to_station() -> void:
	var s: Dictionary = STATIONS[_station]
	_player.teleport(s["spawn"], s["face"])
	_last_progress = player_progress()
	void_logic = VoidLogic.new(_last_progress - START_GAP)
	_last_void_progress = void_logic.progress
	_sync_void_wall()
	_station_label.text = "%s / loop %d" % [s["label"], loop]


## Runway + ramp 1 + gap + ramp 2, lip-2 at z = 0 sitting FEEDER_LIP_HEIGHT over
## the straight's head. Built back from the lip so the straight keeps progress = -z.
## Returns the runway's back z, where the catch floor under the feeder ends.
func _build_feeder() -> float:
	var path_len := FEEDER_DROP / sin(deg_to_rad(SPINE_PITCH_DEG))
	var horiz_span := path_len * cos(deg_to_rad(SPINE_PITCH_DEG))
	var entry2 := Vector2(horiz_span, FEEDER_LIP_HEIGHT + FEEDER_DROP)  # (z, y)
	var entry1 := Vector2(entry2.x + FEEDER_GAP + horiz_span, entry2.y + FEEDER_STEP_DOWN + FEEDER_DROP)
	for i in range(2):
		var entry := entry1 if i == 0 else entry2
		_ramp_pair(entry.x - horiz_span / 2.0, entry.y - FEEDER_DROP / 2.0, RAMP_HALF_WIDTHS[i], path_len)
	_add_box(Vector3(0.0, entry1.y + PAD_CLEARANCE - 0.5, entry1.x + RUNWAY_LENGTH / 2.0),
		Vector3(RAMP_HALF_WIDTHS[0] * 2.0, 1.0, RUNWAY_LENGTH), Color(0.5, 0.4, 0.3))
	STATIONS.append({"label": "FEEDER",
		"spawn": Vector3(0.0, entry1.y + 1.0, entry1.x + RUNWAY_LENGTH - 1.0), "face": FACE_FORWARD})
	return entry1.x + RUNWAY_LENGTH


## surf_lab's _ramp_pair on the lane centreline: a ridge of two FACE_ANGLE_DEG
## faces, pitched SPINE_PITCH_DEG down along -z.
func _ramp_pair(peak_mid_z: float, peak_mid_y: float, half_width: float, length: float) -> void:
	var a := deg_to_rad(FACE_ANGLE_DEG)
	var phi := deg_to_rad(SPINE_PITCH_DEG)
	for side in [-1.0, 1.0]:
		var center := Vector3(
			side * half_width * cos(a),
			peak_mid_y - half_width * sin(a) * cos(phi),
			peak_mid_z + half_width * sin(a) * sin(phi))
		var body := _add_box(center, Vector3(half_width * 2.0, 0.5, length), Color(0.45, 0.3, 0.5))
		body.rotation = Vector3(deg_to_rad(-SPINE_PITCH_DEG), 0.0, deg_to_rad(-side * FACE_ANGLE_DEG))
	# the faces' true low corner (outer edge, lip end) -- far below the box centre _add_box tracks
	_track_lowest(peak_mid_y - 2.0 * half_width * sin(a) * cos(phi) - length / 2.0 * sin(phi))


func _add_box(pos: Vector3, size: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	box.material = mat
	var mesh := MeshInstance3D.new()
	mesh.mesh = box
	body.add_child(mesh)
	$Geometry.add_child(body)
	_track_lowest(pos.y - size.y / 2.0)
	return body


## Kill-plane tracking (surf_lab R1 #14): the plane sits below every built surface.
func _track_lowest(y: float) -> void:
	_lowest_geometry_y = minf(_lowest_geometry_y, y)
