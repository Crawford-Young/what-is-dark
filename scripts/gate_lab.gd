extends Node3D
## Gate lab (4.1 T7): one straight lane per gate variant, side by side on x,
## for T8's sightline campaign. Lane (travel along -Z, floor top y = 0):
##   spawn (already moving at SPAWN_SPEED) -> RUN_UP_LENGTH of run-up ->
##   approach-start line (a visible floor strip) -> D m -> gate near edge ->
##   runout (retract) or a void then a landing floor (deploy: DEPLOY_GAP; blocks:
##   the BlockSeq void, N blocks + N + 1 gaps).
## Tall side walls (WALL_HEIGHT) flank every floor so a lane cannot be skirted.
## Retract lanes are walled unbroken; deploy lanes are walled up to the gate
## plane and again along the landing floor, but NOT over the void: a wall there
## would be wall-rideable and let a rider skip the bridge. Blocks lanes (#17)
## follow the same rule: walls stop at the near lip and resume at the landing
## floor, so the blocks' void is unwalled.
## Every gate starts hidden and is revealed the tick the rider crosses its
## lane's approach line (user ruling, T7) -- so D is the true sightline budget.
## Station cycling follows the surf_lab pattern.
## Keys: N/P = next/previous station, R = restart the current station.

const GATE_DISTANCES := [15.0, 20.0, 30.0, 40.0]  ## approach line -> gate near edge, m
const TIMED_DISTANCE := 50.0  ## the timed gate's fixed approach distance
const TIMED_WINDOW := 1.0  ## timed re-close window, s (feel-picked, user pick 2026-10-14)
const RUN_UP_LENGTH := 60.0  ## spawn -> approach line
const SPAWN_SPEED := 35.0  ## m/s along the lane at every spawn (ride-1 line speed 34-39)
const SPAWN_HEIGHT := 1.5  ## spawn origin y (the feet): 1.5 m above standing rest, ~0.28 s of fall, so
## the rider starts airborne. Landing without jump held still bleeds it to ~11 m/s; ride 2
## crossed the line at 15-19 m/s, kept as natural speed (user ruling 2026-10-14).
const SPAWN_BACK := 4.0  ## floor extends this far behind the spawn (+z)
const RUNOUT_LENGTH := 60.0  ## floor past a retract gate
const LANDING_LENGTH := 40.0  ## landing floor past a deploy gate's void gap
const LANE_WIDTH := 16.0  ## floor width = gate corridor width: no way around a barrier
const DEPLOY_GAP := 35.0  ## void length of a deploy lane (GateNode.gap_length)
const BLOCKS_DISTANCE := 30.0  ## blocks lanes' approach distance (unruled; the deploy mid-band)
const NATURAL_SPEED := 17.0  ## owner's natural line speed, m/s (ride 2: 15-19; ruling 2026-10-14)
const NATURAL_PITCH := NATURAL_SPEED * CourseLaw.AIRTIME  ## ~12.84 m: a flat jump at it
const NATURAL_GAP := 6.0  ## BLOCKS-6 gap, m; its block depth is the rest of the pitch
## [edge-to-edge gap m, block count, block depth m] per blocks lane (#17).
## A flat jump lands on the next block iff its reach is in BlockSeq.reach_window() =
## gap .. gap + 2 x depth: BLOCKS-3 3-13 m, BLOCKS-5 5-14 m, BLOCKS-6 6-19.7 m, so all take
## FLAT_REACH (8.31 m at RUN_SPEED) and NATURAL_PITCH (speed = reach / AIRTIME).
## A chain also drifts r - (gap + depth) per jump. BLOCKS-3 and BLOCKS-5 (pitch 8 and 9.5 m)
## are sized for run speed and drift off at natural speed. BLOCKS-6 is pitched at natural
## speed: hopping on every landing crosses at 14.7-21.5 m/s (BlockSeq.chain_window()), and
## walking forward before each jump crosses from 8.0 m/s (reach = gap). Ground time bleeds
## speed toward RUN_SPEED. Voids: 4 x 5 + 5 x 3 = 35 m, 3 x 4.5 + 4 x 5 = 33.5 m,
## 3 x 6.84 + 4 x 6 = 44.5 m (longer, because the pitch is longer).
const BLOCK_LANES := [[3.0, 4, 5.0], [5.0, 3, 4.5], [NATURAL_GAP, 3, NATURAL_PITCH - NATURAL_GAP]]
const BLOCK_WIDTH := 3.0  ## stepping block x extent, m (lane centre; every blocks lane)
const BLOCK_THICKNESS := 1.0  ## stepping block y extent, m (every blocks lane)
const WALL_HEIGHT := 12.0  ## side walls: well over the 6 m barrier, out of wall-kick reach
const WALL_THICKNESS := 1.0
const LANE_SPACING := 40.0  ## lane centre-to-centre on x
const FLOOR_THICKNESS := 1.0
const LINE_DEPTH := 0.5  ## approach-line strip z-length
const FACE_FORWARD := Vector3(0.0, 0.0, -1.0)

var _station := 0
var _lowest_geometry_y := INF
var _kill_y := -1000.0

var STATIONS: Array = []  ## populated by _build_lanes(): [{"label","spawn","face","gate","line_z"}, ...]

@onready var _player: Player = $Player
@onready var _speed_label: Label = $HUD/SpeedLabel
@onready var _station_label: Label = $HUD/StationLabel
@onready var _gate_label: Label = $HUD/GateLabel


func _ready() -> void:
	_build_lanes()
	_kill_y = _lowest_geometry_y - 10.0  # from the FINAL built geometry (T1's builder rule)
	_reset_to_station()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_N:
				_station = (_station + 1) % STATIONS.size()
				_reset_to_station()
			KEY_P:
				_station = (_station - 1 + STATIONS.size()) % STATIONS.size()
				_reset_to_station()
			KEY_R:
				_reset_to_station()


func _physics_process(_delta: float) -> void:
	var speed := Vector2(_player.velocity.x, _player.velocity.z).length()
	_speed_label.text = "%.2f m/s" % speed
	if _player.global_position.y < _kill_y:
		_reset_to_station()
		return
	var s: Dictionary = STATIONS[_station]
	var gate: GateNode = s["gate"]
	if not gate.is_revealed() and _player.global_position.z <= s["line_z"]:
		gate.reveal()
	_gate_label.text = "%s / %s" % [GateLogic.State.keys()[gate.logic.state],
		"revealed" if gate.is_revealed() else "hidden"]


## Teleport to the station spawn and put its gate back to SHUT + hidden.
func _reset_to_station() -> void:
	var s: Dictionary = STATIONS[_station]
	_player.teleport(s["spawn"], s["face"])
	_player.velocity = (s["face"] as Vector3) * SPAWN_SPEED  # teleport() zeroes velocity
	(s["gate"] as GateNode).reset()
	_station_label.text = s["label"]


func _build_lanes() -> void:
	var lane := 0
	for kind in ["retract", "deploy"]:
		for d in GATE_DISTANCES:
			_build_lane(lane * LANE_SPACING, "%s-%d" % [kind.to_upper(), int(d)], kind, d, GateLogic.NO_RECLOSE)
			lane += 1
	_build_lane(lane * LANE_SPACING, "TIMED-%d" % int(TIMED_DISTANCE), "retract", TIMED_DISTANCE, TIMED_WINDOW)
	for spec in BLOCK_LANES:
		lane += 1
		_build_lane(lane * LANE_SPACING, "BLOCKS-%d" % int(spec[0]), "blocks", BLOCKS_DISTANCE,
			GateLogic.NO_RECLOSE, spec[0], spec[1], Vector3(BLOCK_WIDTH, BLOCK_THICKNESS, spec[2]))


func _build_lane(x: float, label: String, kind: String, distance: float, window: float,
		block_gap := 0.0, block_count := 0, block_size := BlockSeq.DEFAULT_SIZE) -> void:
	var line_z := -RUN_UP_LENGTH
	var gate_z := line_z - distance

	var gate := GateNode.new()
	gate.kind = kind
	gate.timed_window = window
	gate.corridor_width = LANE_WIDTH
	gate.start_hidden = true
	if kind == "deploy":
		gate.gap_length = DEPLOY_GAP
	elif kind == "blocks":
		gate.block_gap = block_gap
		gate.block_count = block_count
		gate.block_size = block_size
	gate.position = Vector3(x, 0.0, gate_z)
	$Geometry.add_child(gate)

	var far_z := gate_z - RUNOUT_LENGTH
	if kind != "retract":
		far_z = gate_z  # the approach floor ends at the near lip; bridge/blocks span the void
		var landing_near := gate_z - gate.void_length()
		_add_floor(x, landing_near, landing_near - LANDING_LENGTH)
		_add_walls(x, landing_near, landing_near - LANDING_LENGTH)
	_add_floor(x, SPAWN_BACK, far_z)
	_add_walls(x, SPAWN_BACK, far_z)
	_add_line_strip(x, line_z)

	STATIONS.append({"label": label, "spawn": Vector3(x, SPAWN_HEIGHT, 0.0), "face": FACE_FORWARD,
		"gate": gate, "line_z": line_z})


## A floor slab of LANE_WIDTH, top at y = 0, spanning near_z down to far_z.
func _add_floor(x: float, near_z: float, far_z: float) -> void:
	var length := near_z - far_z
	var size := Vector3(LANE_WIDTH, FLOOR_THICKNESS, length)
	var body := StaticBody3D.new()
	body.position = Vector3(x, -FLOOR_THICKNESS / 2.0, (near_z + far_z) / 2.0)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	body.add_child(_box_mesh(size, Color(0.4, 0.4, 0.42), false))
	$Geometry.add_child(body)
	_track_lowest(body.position.y - FLOOR_THICKNESS / 2.0)


## Both side walls over [far_z, near_z]: inner faces flush with the floor edge,
## top at WALL_HEIGHT. Grouped "lab_wall" so tests can inspect their extents.
func _add_walls(x: float, near_z: float, far_z: float) -> void:
	var size := Vector3(WALL_THICKNESS, WALL_HEIGHT, near_z - far_z)
	for side in [-1.0, 1.0]:
		var body := StaticBody3D.new()
		body.position = Vector3(x + side * (LANE_WIDTH + WALL_THICKNESS) / 2.0,
			WALL_HEIGHT / 2.0, (near_z + far_z) / 2.0)
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		col.shape = shape
		body.add_child(col)
		body.add_child(_box_mesh(size, Color(0.3, 0.3, 0.34), false))
		body.add_to_group(&"lab_wall")
		$Geometry.add_child(body)


## The approach-start line: visual only (no collider), so it never bumps a hop.
func _add_line_strip(x: float, z: float) -> void:
	var mesh := _box_mesh(Vector3(LANE_WIDTH, 0.02, LINE_DEPTH), Color(0.1, 1.0, 0.9), true)
	mesh.position = Vector3(x, 0.01, z)
	$Geometry.add_child(mesh)


func _box_mesh(size: Vector3, color: Color, unshaded: bool) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if unshaded:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box.material = mat
	var mesh := MeshInstance3D.new()
	mesh.mesh = box
	return mesh


## Kill-plane tracking (surf_lab R1 #14): the plane sits below every built surface.
func _track_lowest(y: float) -> void:
	_lowest_geometry_y = minf(_lowest_geometry_y, y)
