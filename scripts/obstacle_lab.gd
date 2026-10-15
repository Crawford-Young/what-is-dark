extends Node3D
## Obstacle lab (4.1 T11): parent §5.3's obstacle vocabulary at both bite levels,
## two lanes side by side on x. No new mechanic code -- the collision solver
## supplies the punishment. Lane (travel along -Z, floor top y = 0):
##   SPEED-COST: one solid walled straight with a row every CLUSTER_SPACING.
##     A clip scrubs speed and breaks the hop chain; the rider keeps moving.
##   HARD-STOP: the same rows, each mid-gap over a GAP_LENGTH void. A clip kills
##     horizontal speed over the drop -> kill plane -> respawn (the lab's
##     stand-in for the course's existing fall/reset path).
## Every row is a SCREEN (user ruling 2026-10-15, "Screens, both lanes"): wall to
## wall and full height (WALL_HEIGHT), so there is no over, around or wall-kick
## path -- the T11 free-standing shapes were optional (probe ride: 6 rows, 0
## clips). Over the void the screen also overhangs each lane edge by OVERHANG
## and reaches down to the floor bottom. Its only lines are 2-3 openings per row
## (parent §5.3's >=2-lines floor, plan R2 #12), each >= LINE_MIN_WIDTH wide,
## built from the pillar / lintel / sill vocabulary:
##   slot   (PILLAR rows) -- full height: forces lateral aim.
##   window (HURDLE rows) -- a sill under feet height SILL_HEIGHT: forces a pass
##     near the hop apex.
##   arch   (ARCH rows)   -- speed-cost: floor to a strict ARCH_LINTEL_HEIGHT
##     lintel, a ground-level pass; hard-stop: a window sized to the arc over the
##     void, HS_ARCH_SILL_HEIGHT to HS_ARCH_LINTEL_HEIGHT.
## Capsule 0.35 x 1.8 m, origin at the feet: "feet >= sill" means the sill's ridge
## apex sits at the sill height. Sill tops are 45 deg ridges and the speed-cost lintel's
## rider-facing edge is a 45 deg chamfer (user rulings 2026-10-15), so a graze clips
## and deflects rather than landing (sill) or meeting a vertical face (lintel).
## Obstacle bodies are named Obs* and carry no metadata -- the `obstacle` role is
## declared in 4.1b's lab fixture manifests (plan R1 #16).
## Station cycling follows the gate_lab pattern. The hard-stop lane has one
## station per row, advanced automatically as the rider lands past each one, so
## a fall respawns before the row that caused it.
## Keys: N/P = next/previous station, R = restart the current station.

const LANE_WIDTH := 8.4
const LINE_MIN_WIDTH := 1.6  ## narrowest opening counted as a line = the arch opening
const SCREEN_DEPTH := 0.6  ## screen thickness along z
const OVERHANG := 8.0  ## hard-stop screens reach this far past each lane edge over the void.
## Ruled 2.5 m; widened because scripted max-air-turn curves (AIR_ACCEL 150 / AIR_CAP 1.5) strafed
## out past it and back onto the far floor -- landings crossed the row plane at |x| up to 10.46 m
## (capsule edge 10.81 m); the screen edge sits at 12.2 m
const OPENING_WIDTH := 2.0  ## slot and window width
const ARCH_WIDTH := 1.6  ## arch opening width
const SILL_HEIGHT := 1.5  ## window sill top (feet), both lanes
const ARCH_LINTEL_HEIGHT := 2.2  ## speed-cost arch lintel underside (strict, user ruling 2026-10-15):
## 0.4 m over the 1.8 m capsule, so a hopping rider must land within ~0.5 m of the screen
const HS_ARCH_SILL_HEIGHT := 1.2  ## hard-stop arch window: feet 1.2-2.6 m mid-gap fits every
const HS_ARCH_LINTEL_HEIGHT := 4.4  ## lip-level jump arc (apex 2.51 m + 1.8 m capsule = 4.31 m)
const SILL_RIDGE_RISE := SCREEN_DEPTH / 2.0  ## every sill tops out in a 45 deg ridge (user ruling
## 2026-10-15, "Ridge-top sills"): a square prism turned 45 deg spanning the full depth, its apex
## at the sill height. Faces steeper than player.gd FLOOR_LIMIT_DEG 38, so a graze clips instead
## of landing on a flat top and auto-hopping off it (the screen-sweep hop-pad finding).
const LINTEL_CHAMFER := 0.3  ## speed-cost arch lintel: the rider-facing underside edge is cut
## back 45 deg by this much (user ruling 2026-10-15, "Chamfer the lintel"), so a head hit deflects
## down and keeps part of its speed; the 2.2 m clear height holds under the rest of the depth

## One row per cluster, the same openings in both sections: [kind, centre x],
## lane-relative, kind "slot" | "window" | "arch". The openings keep T11's
## lateral line layout; the screen fills everything else.
const ROWS := [
	{"label": "PILLAR-1", "openings": [["slot", -2.25], ["slot", 2.25]]},
	{"label": "HURDLE-3", "openings": [["window", -2.9], ["window", 0.0], ["window", 2.9]]},
	{"label": "ARCH-1", "openings": [["arch", -2.8], ["arch", 0.0], ["arch", 2.8]]},
	{"label": "PILLAR-2", "openings": [["slot", -2.9], ["slot", 0.0], ["slot", 2.9]]},
	{"label": "HURDLE-2", "openings": [["window", -1.6], ["window", 1.6]]},
	{"label": "ARCH-PILLAR", "openings": [["arch", -2.8], ["slot", 0.0], ["slot", 2.9]]},
]

const RUN_UP_LENGTH := 40.0  ## spawn -> first row
const CLUSTER_SPACING := 30.0  ## row to row
const RUNOUT_LENGTH := 30.0  ## floor past the last row (hard-stop: past its far lip)
const GAP_LENGTH := 6.0  ## hard-stop void, row centred in it; under the 8.31 m flat jump
## reach at RUN_SPEED, so every hard-stop gap is clearable from a bare run
const SPAWN_SPEED := 18.0  ## m/s along the lane at every spawn -- inside the 15-19 m/s
## natural speed the user kept in the gate lab (2026-10-14)
const SPAWN_HEIGHT := 1.5  ## spawn origin (feet) y: the rider starts airborne, as in gate_lab
const SPAWN_BACK := 4.0  ## floor extends this far behind the spawn (+z)
const STATION_INSET := 2.0  ## a hard-stop row station spawns this far past the previous far lip
const WALL_HEIGHT := 12.0  ## side walls and screen tops, out of wall-kick reach (gate_lab value;
## scripted wall-kick chains in a lane-width corridor peak at feet 5.1 m)
const WALL_THICKNESS := 1.0
const LANE_SPACING := 40.0  ## lane centre-to-centre on x
const FLOOR_THICKNESS := 1.0
const FACE_FORWARD := Vector3(0.0, 0.0, -1.0)

var _station := 0
var _lowest_geometry_y := INF
var _kill_y := -1000.0

var STATIONS: Array = []  ## [{"label","spawn","face","section"}, ...]
var CLUSTERS: Array = []  ## [{"section","label","x","z","bodies"}, ...] -- every Obs* body, by row

@onready var _player: Player = $Player
@onready var _speed_label: Label = $HUD/SpeedLabel
@onready var _station_label: Label = $HUD/StationLabel


func _ready() -> void:
	_build_speed_cost(0.0)
	_build_hard_stop(LANE_SPACING)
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
	_advance_checkpoint()


func _reset_to_station() -> void:
	var s: Dictionary = STATIONS[_station]
	_player.teleport(s["spawn"], s["face"])
	_player.velocity = (s["face"] as Vector3) * SPAWN_SPEED  # teleport() zeroes velocity
	_station_label.text = s["label"]


## Landing past the next station's spawn on the same lane makes it the current
## station, so a later fall respawns there rather than at the lane start.
func _advance_checkpoint() -> void:
	var next := _station + 1
	if next >= STATIONS.size() or STATIONS[next]["section"] != STATIONS[_station]["section"]:
		return
	if _player.is_grounded() and _player.global_position.z <= (STATIONS[next]["spawn"] as Vector3).z:
		_station = next
		_station_label.text = STATIONS[_station]["label"]


func _row_z(index: int) -> float:
	return -(RUN_UP_LENGTH + index * CLUSTER_SPACING)


func _build_speed_cost(x: float) -> void:
	var far_z := _row_z(ROWS.size() - 1) - RUNOUT_LENGTH
	_add_floor(x, SPAWN_BACK, far_z)
	_add_walls(x, SPAWN_BACK, far_z)
	for i in ROWS.size():
		_build_row("speed_cost", "SC", i, x)
	STATIONS.append({"label": "SPEED-COST", "spawn": Vector3(x, SPAWN_HEIGHT, 0.0),
		"face": FACE_FORWARD, "section": "speed_cost"})


## Floor segments run lip to lip with a GAP_LENGTH void centred on each row.
## Walls follow the floor only: a wall over the void would be wall-rideable
## past the row (the gate_lab deploy-lane ruling).
func _build_hard_stop(x: float) -> void:
	var near_z := SPAWN_BACK
	var spawn_z := 0.0
	for i in ROWS.size():
		var near_lip := _row_z(i) + GAP_LENGTH / 2.0
		_add_floor(x, near_z, near_lip)
		_add_walls(x, near_z, near_lip)
		_build_row("hard_stop", "HS", i, x)
		STATIONS.append({"label": "HS-%d %s" % [i + 1, ROWS[i]["label"]],
			"spawn": Vector3(x, SPAWN_HEIGHT, spawn_z), "face": FACE_FORWARD, "section": "hard_stop"})
		near_z = near_lip - GAP_LENGTH
		spawn_z = near_z - STATION_INSET
	_add_floor(x, near_z, near_z - RUNOUT_LENGTH)
	_add_walls(x, near_z, near_z - RUNOUT_LENGTH)


## Builds ROWS[index] as a screen across the lane at x: full-height pillars between
## the openings, a ridge-topped sill under and a lintel over any opening that stops
## short of the screen's bottom or top (the speed-cost lintel chamfered). Every box is
## its own Obs* body named Obs<section tag><row number><part><letter>, e.g. ObsHS6SillB.
## The cluster's "openings" ([{"x0","x1","y0","y1"}], lane-absolute) is the bypass
## sweep's contract.
func _build_row(section: String, tag: String, index: int, x: float) -> void:
	var z := _row_z(index)
	var bottom := 0.0 if section == "speed_cost" else -FLOOR_THICKNESS
	var half := LANE_WIDTH / 2.0 + (0.0 if section == "speed_cost" else OVERHANG)
	var openings := _row_openings(section, index, x, bottom)
	var bodies: Array = []
	var cursor := x - half
	for n in openings.size():
		var o: Dictionary = openings[n]
		var letter := String.chr(65 + n)
		if o["x0"] > cursor:
			bodies.append(_add_screen_box("Obs%s%dPillar%s" % [tag, index + 1, letter], z,
				cursor, o["x0"], bottom, WALL_HEIGHT))
		var part := "Obs%s%d%%s%s" % [tag, index + 1, letter]
		if o["y0"] > bottom:
			bodies.append(_add_screen_box(part % "Sill", z, o["x0"], o["x1"], bottom, o["y0"] - SILL_RIDGE_RISE))
			bodies.append(_add_diamond(part % "Ridge", Vector3((o["x0"] + o["x1"]) / 2.0,
				o["y0"] - SILL_RIDGE_RISE, z), o["x1"] - o["x0"], SILL_RIDGE_RISE))
		if o["y1"] < WALL_HEIGHT and section == "speed_cost":
			bodies.append_array(_add_chamfered_lintel(part, z, o["x0"], o["x1"], o["y1"]))
		elif o["y1"] < WALL_HEIGHT:
			bodies.append(_add_screen_box(part % "Lintel", z, o["x0"], o["x1"], o["y1"], WALL_HEIGHT))
		cursor = o["x1"]
	if x + half > cursor:
		bodies.append(_add_screen_box("Obs%s%dPillar%s" % [tag, index + 1, String.chr(65 + openings.size())],
			z, cursor, x + half, bottom, WALL_HEIGHT))
	CLUSTERS.append({"section": section, "label": ROWS[index]["label"], "x": x, "z": z,
		"bodies": bodies, "openings": openings})


## The row's openings, lane-absolute and sorted by x; a slot runs the screen's full height.
func _row_openings(section: String, index: int, x: float, bottom: float) -> Array:
	var openings: Array = []
	for o in ROWS[index]["openings"]:
		var width := ARCH_WIDTH if o[0] == "arch" else OPENING_WIDTH
		var span := Vector2(bottom, WALL_HEIGHT)
		match o[0]:
			"window":
				span = Vector2(SILL_HEIGHT, WALL_HEIGHT)
			"arch":
				span = Vector2(0.0, ARCH_LINTEL_HEIGHT) if section == "speed_cost" \
					else Vector2(HS_ARCH_SILL_HEIGHT, HS_ARCH_LINTEL_HEIGHT)
		openings.append({"x0": x + o[1] - width / 2.0, "x1": x + o[1] + width / 2.0,
			"y0": span.x, "y1": span.y})
	openings.sort_custom(func(a, b): return a["x0"] < b["x0"])
	return openings


func _add_screen_box(obs_name: String, z: float, x0: float, x1: float, y0: float, y1: float) -> StaticBody3D:
	return _add_obs(obs_name, Vector3((x0 + x1) / 2.0, (y0 + y1) / 2.0, z), Vector3(x1 - x0, y1 - y0, SCREEN_DEPTH))


## A square prism along x turned 45 deg about x: a diamond in the y-z plane reaching
## `reach` from its centre in +-y and +-z, so its faces sit at 45 deg.
func _add_diamond(obs_name: String, centre: Vector3, width: float, reach: float) -> StaticBody3D:
	var side := reach * sqrt(2.0)
	return _add_obs(obs_name, centre, Vector3(width, side, side), PI / 4.0)


## A lintel from `y1` to the screen top whose rider-facing (+z) underside edge is cut
## back 45 deg by LINTEL_CHAMFER: a full-depth box above the chamfer, a base box behind
## it, and a diamond whose lower-front face IS the chamfer (the rest of it lies inside
## the other two boxes).
func _add_chamfered_lintel(part: String, z: float, x0: float, x1: float, y1: float) -> Array:
	var c := LINTEL_CHAMFER
	var front := z + SCREEN_DEPTH / 2.0
	var x := (x0 + x1) / 2.0
	return [
		_add_screen_box(part % "Lintel", z, x0, x1, y1 + c, WALL_HEIGHT),
		_add_obs(part % "LintelBase", Vector3(x, y1 + c / 2.0, (z - SCREEN_DEPTH / 2.0 + front - c) / 2.0),
			Vector3(x1 - x0, c, SCREEN_DEPTH - c)),
		_add_diamond(part % "Chamfer", Vector3(x, y1 + c, front - c), x1 - x0, c),
	]


func _add_obs(obs_name: String, centre: Vector3, size: Vector3, tilt_x := 0.0) -> StaticBody3D:
	var body := _box_body(centre, size, Color(0.85, 0.45, 0.15))
	body.rotation.x = tilt_x
	body.name = obs_name
	$Geometry.add_child(body)
	return body


## A floor slab of LANE_WIDTH, top at y = 0, spanning near_z down to far_z.
## Grouped "lab_floor" so tests can check which rows stand over void.
func _add_floor(x: float, near_z: float, far_z: float) -> void:
	var body := _box_body(Vector3(x, -FLOOR_THICKNESS / 2.0, (near_z + far_z) / 2.0),
		Vector3(LANE_WIDTH, FLOOR_THICKNESS, near_z - far_z), Color(0.4, 0.4, 0.42))
	body.add_to_group(&"lab_floor")
	$Geometry.add_child(body)
	_track_lowest(-FLOOR_THICKNESS)


## Both side walls over [far_z, near_z]: inner faces flush with the floor edge.
func _add_walls(x: float, near_z: float, far_z: float) -> void:
	var size := Vector3(WALL_THICKNESS, WALL_HEIGHT, near_z - far_z)
	for side in [-1.0, 1.0]:
		var centre := Vector3(x + side * (LANE_WIDTH + WALL_THICKNESS) / 2.0, WALL_HEIGHT / 2.0,
			(near_z + far_z) / 2.0)
		$Geometry.add_child(_box_body(centre, size, Color(0.3, 0.3, 0.34)))


## A StaticBody3D with `Col` + `Mesh` children, the course's body contract.
func _box_body(centre: Vector3, size: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = centre
	var col := CollisionShape3D.new()
	col.name = "Col"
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
	mesh.name = "Mesh"
	mesh.mesh = box
	body.add_child(mesh)
	return body


## Kill-plane tracking (surf_lab R1 #14): the plane sits below every built surface.
func _track_lowest(y: float) -> void:
	_lowest_geometry_y = minf(_lowest_geometry_y, y)
