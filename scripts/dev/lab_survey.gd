class_name LabSurvey
extends RefCounted
## Reads a lab's starts, lanes and kill plane off its built scene for the ride report (issue #26),
## so no lane or position is a second copy of the lab's. The scene is up for one call only.

const FACES_PER_STEP := 6  ## vertices `surf_lab.gd` writes per step of a face: two triangles


## The lab of a `RideEntries` id: the `survey` that `RideReport` asks its caller for.
static func of(id: String) -> RideLab:
	var lab := RideLab.new()
	var scene := ""
	for entry in RideEntries.all():
		if entry["id"] == id:
			scene = entry["scene"]
	var built := (load(scene) as PackedScene).instantiate()
	(Engine.get_main_loop() as SceneTree).root.add_child(built)
	for station: Dictionary in built.get("STATIONS"):
		lab.stations[station["label"]] = station["spawn"]
	lab.place.fall_y = built.get("_kill_y")
	for shape: CollisionShape3D in built.get_node("Player").find_children("*", "CollisionShape3D", false, false):
		lab.radius = (shape.shape as CapsuleShape3D).radius
		lab.height = (shape.shape as CapsuleShape3D).height
	match id:
		"gate-lab":
			_read_gates(built, lab)
		"obstacle-lab":
			_read_rows(built, lab)
		"surf-lab":
			_read_seams(built, lab)
	built.free()
	return lab


## A lane per gate: its `kind`, the z of its approach `line`, near `lip` and `far` edge (a wall's
## back, else the landing floor), and by name in `place.boxes` its `blocks`, the floor they `start`
## from and the landing `floor`, "" where there is none.
static func _read_gates(built: Node, lab: RideLab) -> void:
	for station: Dictionary in built.get("STATIONS"):
		var gate: GateNode = station["gate"]
		var at := gate.position
		var solid := gate.thickness if gate.kind == "retract" else gate.void_length()
		var lane := {
			"label": station["label"], "kind": gate.kind, "x": at.x, "line": station["line_z"],
			"lip": at.z, "far": at.z - solid, "blocks": [], "start": "", "floor": "",
		}
		for body: Node3D in gate.find_children("Block*", "StaticBody3D", false, false):
			var block := "%s %s" % [lane["label"], body.name]
			(lane["blocks"] as Array).append(block)
			_add_box(lab, block, body, at)
		for body: Node in built.get_node("Geometry").get_children():
			if not body is StaticBody3D or body.is_in_group(&"lab_wall"):
				continue
			var half := _size(body).z / 2.0
			if not is_equal_approx(body.position.x, at.x):
				continue
			if is_equal_approx(body.position.z - half, lane["lip"]):
				lane["start"] = "%s near floor" % lane["label"]
				_add_box(lab, lane["start"], body, Vector3.ZERO)
			elif is_equal_approx(body.position.z + half, lane["far"]):
				lane["floor"] = "%s far floor" % lane["label"]
				_add_box(lab, lane["floor"], body, Vector3.ZERO)
		lab.lanes.append(lane)


## A lane per row, as `obstacle_lab.gd`'s CLUSTERS has it, plus half its `depth`, the z of the void's
## `near` and `far` lips (the row's own z where there is no void) and how far out the `wall` is.
static func _read_rows(built: Node, lab: RideLab) -> void:
	for cluster: Dictionary in built.get("CLUSTERS"):
		var over_void: bool = cluster["section"] == "hard_stop"
		var half: float = built.get("GAP_LENGTH") / 2.0 if over_void else 0.0
		lab.lanes.append({
			"section": cluster["section"], "label": cluster["label"], "x": cluster["x"],
			"z": cluster["z"], "openings": cluster["openings"], "void": over_void,
			"depth": built.get("SCREEN_DEPTH") / 2.0, "near": cluster["z"] + half,
			"far": cluster["z"] - half, "wall": INF if over_void else built.get("LANE_WIDTH") / 2.0,
		})


## A lane per seam cluster, off the surface's own vertices: the `spine` from the pad to the last
## lip, `side` (how far a face reaches sideways and down from it) and its `joins`, each the z it
## runs `from` and `to`. The two are one for a sharp join.
static func _read_seams(built: Node, lab: RideLab) -> void:
	for body: Node in built.get_node("Geometry").get_children():
		var shape := (body.get_child(0) as CollisionShape3D).shape as ConcavePolygonShape3D
		if shape == null:
			continue
		var faces := shape.get_faces()
		var spine: Array[Vector3] = [faces[0]]
		for i in range(1, faces.size() / 2, FACES_PER_STEP):
			spine.append(faces[i])
		var label: String = lab.stations.find_key(
			lab.stations.values().filter(func(at: Vector3) -> bool: return at.x == spine[0].x)[0])
		lab.lanes.append({
			"label": label, "x": spine[0].x, "spine": spine, "side": (faces[2] - faces[1]).abs(),
			"joins": _joins(spine),
		})


## The bends of a spine, the ones that follow on in the same direction as one.
static func _joins(spine: Array[Vector3]) -> Array[Dictionary]:
	var joins: Array[Dictionary] = []
	var last := 0.0
	for i in range(1, spine.size() - 1):
		var into := spine[i] - spine[i - 1]
		var out := spine[i + 1] - spine[i]
		var bend := atan2(-out.y, -out.z) - atan2(-into.y, -into.z)
		if absf(bend) < 0.001:
			continue
		if signf(bend) == signf(last):
			joins[-1]["to"] = spine[i].z
		else:
			joins.append({"from": spine[i].z, "to": spine[i].z})
		last = bend
	return joins


static func _add_box(lab: RideLab, box: String, body: Node3D, from: Vector3) -> void:
	lab.place.boxes.append({"name": box, "center": from + body.position, "size": _size(body)})


static func _size(body: Node) -> Vector3:
	return ((body.get_child(0) as CollisionShape3D).shape as BoxShape3D).size
