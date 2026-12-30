class_name SliceBlocks
extends Slice
## The first course with a blocks gate between Sh9 and G1 (#17): `slice.tscn` under another root
## script. Before the course starts it lengthens `Sh9Handoff`, pulls `G1Floor`'s near edge back to
## open a void, takes the gurneys out of it and stands one shut, hidden `GateNode` per spacing at
## the near lip. `B` picks the spacing. Distances "at N" are progress, metres along the line.

const GateLab := preload("res://scripts/gate_lab.gd")
const BLOCKS_SCENE_PATH := "res://scenes/slice_blocks.tscn"
## [label, edge-to-edge gap m, block count, block depth m] per spacing, in `B`'s order. BLOCKS-6
## has two blocks, not the lab's three: the three voids then come out about as long as each other
## and marker 650 keeps its floor.
const SPACINGS := [
	["BLOCKS-3", GateLab.BLOCK_LANES[0][0], GateLab.BLOCK_LANES[0][1], GateLab.BLOCK_LANES[0][2]],
	["BLOCKS-5", GateLab.BLOCK_LANES[1][0], GateLab.BLOCK_LANES[1][1], GateLab.BLOCK_LANES[1][2]],
	["BLOCKS-6", GateLab.NATURAL_GAP, 2, GateLab.NATURAL_PITCH - GateLab.NATURAL_GAP],
]
const DEFAULT_SPACING := "BLOCKS-6"
const NEAR_LIP := 614.0
const HANDOFF_FROM := 600.0
const LANDING_TO := 664.0
const REVEAL_AT := NEAR_LIP - GateLab.BLOCKS_DISTANCE
## A pick made between these waits: the floor ahead of this rider must not move.
const HOLD_FROM := NEAR_LIP - 1.0
const HOLD_TO := 650.0
const GATE_SPAN := "Sh9Handoff>G1Floor"
## The gurneys standing between 614 and the longest void's far lip.
const GURNEYS_OVER_VOID: Array[String] = ["C1", "M1", "C2", "M2", "C3", "M3", "C4", "M4",
	"C5", "M5", "C6", "M6"]

## One per spacing, built up front so a click builds nothing.
var gates: Array[GateNode] = []
var _current := 0
var _pick := 0  ## what `B` asked for; equal to `_current` unless it is waiting
var _station_label: Label
var _hint_label: Label


static func spec() -> CourseSpec:
	var s := Slice.spec()
	s.scene_path = BLOCKS_SCENE_PATH
	return s


func _build_spec() -> CourseSpec:
	return spec()  # `SliceBlocks.spec()` here leaves scripts loaded at exit (CLAUDE.md, Gotchas)


## The slice's declarations plus the one span the void makes.
func audit_manifest() -> Variant:
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DECL_PATH))
	manifest["spans"][GATE_SPAN] = {"decl": "gate_deploy", "sightline_m": GateLab.BLOCKS_DISTANCE}
	return manifest


func current_gate() -> GateNode:
	return gates[_current]


func _ready() -> void:
	for gurney in GURNEYS_OVER_VOID:
		$Grief/G1Gurneys.get_node(gurney).free()
	_build_gates()
	_build_hud()
	for i in SPACINGS.size():
		if SPACINGS[i][0] == DEFAULT_SPACING:
			_current = i
	_pick = _current
	_span_floor($Shame/Sh9Handoff, HANDOFF_FROM, NEAR_LIP)
	_stand_up(_current)
	super._ready()


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_apply_pick()
	if not current_gate().is_revealed() and player_progress() >= REVEAL_AT:
		current_gate().reveal()


## Every teleport of the game's (fall, catch, door) comes through here: the gate shuts again.
func reseed_progress(offset: float) -> void:
	super.reseed_progress(offset)
	current_gate().reset()
	_apply_pick()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_B:
		_pick = (_pick + 1) % SPACINGS.size()
		_apply_pick()
		_refresh_hud()
		return
	super._unhandled_input(event)


func _apply_pick() -> void:
	if _pick == _current:
		return
	var progress := player_progress()
	if progress >= HOLD_FROM and progress <= HOLD_TO:
		return
	_stand_down(_current)
	_current = _pick
	_stand_up(_current)


func _stand_up(index: int) -> void:
	var gate := gates[index]
	gate.visible = true
	gate.process_mode = Node.PROCESS_MODE_INHERIT
	_span_floor($Grief/G1Floor, NEAR_LIP + gate.void_length(), LANDING_TO)
	_refresh_hud()


## Shut, unseen and out of the physics space (a disabled body is removed from it).
func _stand_down(index: int) -> void:
	var gate := gates[index]
	gate.reset()
	gate.visible = false
	gate.process_mode = Node.PROCESS_MODE_DISABLED


func _build_gates() -> void:
	for spacing in SPACINGS:
		var gate := GateNode.new()
		gate.name = "Gate%s" % str(spacing[0]).replace("-", "")
		gate.kind = "blocks"
		gate.start_hidden = true
		gate.block_gap = spacing[1]
		gate.block_count = spacing[2]
		gate.block_size = Vector3(GateLab.BLOCK_WIDTH, GateLab.BLOCK_THICKNESS, spacing[3])
		gate.position = Vector3(0.0, 0.0, -NEAR_LIP)
		add_child(gate)
		gates.append(gate)
		_stand_down(gates.size() - 1)


## Makes a floor run from `from` to `to`, on private copies: its shape and mesh are shared with
## other floors in the scene.
func _span_floor(body: StaticBody3D, from: float, to: float) -> void:
	var col := body.get_node("Col") as CollisionShape3D
	var mesh_node := body.get_node("Mesh") as MeshInstance3D
	var shape := col.shape.duplicate() as BoxShape3D
	var mesh := mesh_node.mesh.duplicate() as BoxMesh
	shape.size.z = to - from
	mesh.size = shape.size
	col.shape = shape
	mesh_node.mesh = mesh
	body.position.z = -(from + to) / 2.0


## `HUD/StationLabel` names the spacing IN PLACE: the ride recorder writes it to its `station`.
func _build_hud() -> void:
	var hud := CanvasLayer.new()
	hud.name = "HUD"
	_station_label = _label("StationLabel", 20.0, 24)
	_hint_label = _label("HintLabel", 54.0, 16)
	hud.add_child(_station_label)
	hud.add_child(_hint_label)
	add_child(hud)


func _label(label_name: String, top: float, font_size: int) -> Label:
	var label := Label.new()
	label.name = label_name
	label.position = Vector2(20.0, top)
	label.add_theme_font_size_override("font_size", font_size)
	return label


func _refresh_hud() -> void:
	_station_label.text = SPACINGS[_current][0]
	var waiting := "" if _pick == _current else " (%s waiting)" % SPACINGS[_pick][0]
	_hint_label.text = "B: next spacing" + waiting
