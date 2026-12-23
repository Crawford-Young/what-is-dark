extends GutTest
## The ride report against rides on the real pursuit and gate labs (issue #26): scripted input, the
## real recorder, and what happened taken from the live scene, never from the recording.

const WAIT_TICKS := 1200
const KEYS: Array[StringName] = [&"move_forward", &"move_back", &"jump"]

var _lab: Node3D
var _player: Player
var _watch: Watch


## Records each tick after the game has moved, as `RideSession` does, and notes the truth.
class Watch:
	extends Node
	var lab: Node3D
	var player: Player
	var recorder := RideRecorder.new()
	var ticks := 0
	var resets: Array[Dictionary] = []  ## the pursuit lab's: was it a catch, and what stood before it
	var touches: Array[Dictionary] = []  ## the gate lab's: the body landed on, the ticks on it, m/s off
	var _dark: VoidLogic
	var _progress := 0.0
	var _started := 0
	var _headway := 0  ## the last tick the lab's own HUD had the rider at 2 m/s or more
	var _looked := -1  ## and the last one with them turned to the dark
	var _gap := 0.0  ## when the headway ended

	func _init() -> void:
		process_physics_priority = 1000

	func _physics_process(_delta: float) -> void:
		recorder.record(lab)
		ticks += 1
		if "void_logic" in lab:
			_note_the_dark()
		else:
			_note_the_floor()

	func _note_the_floor() -> void:
		var stands: bool = not touches.is_empty() and touches[-1]["off"] < 0.0
		if player.is_on_floor():
			if not stands:
				touches.append({"on": _below(), "ticks": -1, "off": -1.0})
			touches[-1]["ticks"] += 1
		elif stands:
			touches[-1]["off"] = Vector2(player.velocity.x, player.velocity.z).length()

	func _below() -> String:
		var from := player.global_position + Vector3.UP * 0.5
		var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN)
		query.exclude = [player.get_rid()]
		var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
		return str((hit["collider"] as Node).name).left(5) if hit else "nothing"

	func _note_the_dark() -> void:
		var dark: VoidLogic = lab.get("void_logic")
		if dark != _dark:
			if _dark:
				resets.append({
					"caught": _dark.has_caught(_progress), "seconds": (ticks - 1 - _started) / 120.0,
					"stalled": (ticks - 1 - _headway) / 120.0, "gap": _gap,
					"looked": (ticks - 1 - _looked) / 120.0 if _looked >= 0 else -1.0,
				})
			_dark = dark
			_started = ticks
			_headway = ticks
			_looked = -1
			_gap = lab.call("player_progress") - dark.progress
		_progress = lab.call("player_progress")
		var said: String = (lab.get_node("HUD/PursuitLabel") as Label).text
		if ticks == _started or said.is_empty():
			return
		if said.get_slice("player ", 1).to_float() >= VoidLogic.STALL_EPS:
			_headway = ticks
			_gap = _progress - dark.progress
		if not said.ends_with("AWAY"):
			_looked = ticks


func after_each() -> void:
	for key in KEYS:
		Input.action_release(key)
	_watch.recorder.close()
	DirAccess.remove_absolute(_watch.recorder.path)
	_watch.free()
	_lab.free()


func _ride(id: String) -> void:
	var scene: String = RideEntries.all().filter(
		func(entry: Dictionary) -> bool: return entry["id"] == id)[0]["scene"]
	_lab = (load(scene) as PackedScene).instantiate() as Node3D
	add_child(_lab)
	_player = _lab.get_node("Player") as Player
	_watch = Watch.new()
	_watch.lab = _lab
	_watch.player = _player
	_watch.recorder.open("live-test-%d" % OS.get_process_id())
	add_child(_watch)


func _key(code: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	_lab.call("_unhandled_input", event)


func _hold(keys: Array[StringName]) -> void:
	for key in KEYS:
		if key in keys:
			Input.action_press(key)
		else:
			Input.action_release(key)


func _turn_by(degrees: float) -> void:
	var event := InputEventMouseMotion.new()
	event.relative = Vector2(-deg_to_rad(degrees) / Player.MOUSE_SENS, 0)
	_player._unhandled_input(event)


func _for_seconds(seconds: float) -> void:
	for i in roundi(seconds * 120.0):
		await get_tree().physics_frame


func _until(done: Callable) -> void:
	for i in WAIT_TICKS:
		if done.call():
			return
		await get_tree().physics_frame
	fail_test("the ride never got there")


func _trail(lab: RideLab) -> RideTrail:
	_watch.recorder._file.flush()
	var table := RideTable.parse(FileAccess.get_file_as_string(_watch.recorder.path))
	assert_eq(table.problems.size(), 0, "a clean recording: %s" % [table.problems])
	return RideTrail.new(table, lab.place)


## The dark a few seconds behind, so a catch need not take the 20 s it does from 200 m.
func _bring_the_dark(gap: float) -> void:
	(_lab.get("void_logic") as VoidLogic).progress = float(_lab.call("player_progress")) - gap


func test_catches_standing_looking_back_and_riding_back() -> void:
	_ride("pursuit-lab")
	await _for_seconds(0.2)
	_key(KEY_2)
	_hold([&"move_forward"])
	await _for_seconds(0.8)
	_bring_the_dark(16.0)
	_turn_by(180.0)
	await _for_seconds(0.1)
	_turn_by(180.0)
	await _for_seconds(0.3)
	_hold([])
	await _until(func() -> bool: return _watch.resets.size() == 2)
	_hold([&"move_back"])
	await _for_seconds(0.3)
	_bring_the_dark(20.0)
	await _until(func() -> bool: return _watch.resets.size() == 3)
	_hold([])
	await _for_seconds(0.3)
	_key(KEY_R)
	await _for_seconds(0.1)

	var truth := _watch.resets
	assert_eq(truth.map(func(r: Dictionary) -> bool: return r["caught"]), [false, true, true, false])
	var lab := LabSurvey.of("pursuit-lab")
	var trail := _trail(lab)
	assert_eq(lab.runs(trail).map(func(run: Dictionary) -> String: return run["how"]),
		[RideLab.LEFT, RideLab.CAUGHT, RideLab.CAUGHT, RideLab.AGAIN, RideLab.UNFINISHED])
	var found := RidePursuit.catches(trail, lab)
	assert_eq(found.size(), 2)
	for i in 2:
		var real := truth[i + 1]
		for number: String in ["seconds", "stalled", "looked"]:
			assert_almost_eq(float(found[i][number]), float(real[number]), 0.03, "%s %d" % [number, i])
		assert_eq(found[i]["loop"], 2)
	assert_almost_eq(float(found[0]["gap"]), float(truth[1]["gap"]), 0.3)
	assert_almost_eq(float(found[0]["speed"]), 0.0, 0.01)
	assert_almost_eq(float(found[0]["closing"]), VoidLogic.CATCH_RATE, 0.2)
	assert_almost_eq(float(found[1]["speed"]), SourceMove.RUN_SPEED, 0.1)


## The two catches where "under 2 m/s forward" alone would mislead: falling beside the lane, and
## riding down the feeder at run speed, where the lab's own count of their progress stands still.
func test_catches_while_falling_and_on_the_feeder() -> void:
	_ride("pursuit-lab")
	await _for_seconds(0.1)
	_key(KEY_2)
	_hold([&"move_forward"])
	await _for_seconds(0.5)
	_hold([])
	_player.velocity = Vector3.ZERO
	_player.global_position.x = 16.0
	await _until(func() -> bool: return _player.global_position.y < -1.0)
	assert_false(_player.is_on_floor())
	_bring_the_dark(0.2)
	await _until(func() -> bool: return _watch.resets.size() == 2)
	_key(KEY_N)
	_hold([&"move_forward"])
	await _for_seconds(0.8)
	_bring_the_dark(0.6)
	await _for_seconds(0.1)
	assert_lt(_player.velocity.z, -10.0, "riding on")
	assert_eq(float(_lab.call("player_progress")), 0.0)
	await _until(func() -> bool: return _watch.resets.size() == 4)
	await _for_seconds(0.2)
	assert_eq(_watch.resets.map(func(r: Dictionary) -> bool: return r["caught"]), [false, true, false, true])
	var lab := LabSurvey.of("pursuit-lab")
	var found := RidePursuit.catches(_trail(lab), lab)
	assert_eq(found.map(func(one: Dictionary) -> Array: return [one["falling"], one["feeder"]]),
		[[true, false], [false, true]])
	assert_almost_eq(float(found[1]["speed"]), SourceMove.RUN_SPEED, 0.1)


## Sets the rider down at run speed just before the lip, instead of walking there from the start.
func _near_the_lip(gate: GateNode) -> void:
	await _for_seconds(0.1)
	_player.global_position = gate.global_position + Vector3(0, 0.02, 4.0)
	_player.velocity = Vector3(0, 0, -SourceMove.RUN_SPEED)
	_hold([&"move_forward"])
	await _until(func() -> bool: return gate.is_revealed())


func test_a_crossing_and_a_fall_at_the_blocks() -> void:
	_ride("gate-lab")
	var lane: Dictionary = (_lab.get("STATIONS") as Array).filter(
		func(one: Dictionary) -> bool: return one["label"] == "BLOCKS-5")[0]
	while _player.global_position.x != (lane["spawn"] as Vector3).x:
		_key(KEY_P)
	var gate: GateNode = lane["gate"]
	await _near_the_lip(gate)
	assert_true(gate.try_activate())
	# Jump off the last metre of the floor and of each block.
	var pitch := gate.block_gap + gate.block_size.z
	var over := gate.global_position.z - gate.void_length() - 1.0
	await _until(func() -> bool:
		var left := fposmod(_player.global_position.z - gate.global_position.z, pitch)
		if left < 1.0:
			_hold([&"move_forward", &"jump"])
		else:
			_hold([&"move_forward"])
		return _player.is_on_floor() and _player.global_position.z < over)
	_key(KEY_R)
	var before := _watch.touches.size()
	await _near_the_lip(gate)
	await _until(func() -> bool: return _player.global_position.y > 0.5)

	assert_eq(_watch.touches.slice(0, before).map(func(t: Dictionary) -> String: return t["on"]),
		["@Stat", "Block", "Block", "Block", "@Stat"])
	var trail := _trail(LabSurvey.of("gate-lab"))
	var tries := RideGate.tries(trail, LabSurvey.of("gate-lab"))
	assert_eq(tries.map(func(one: Dictionary) -> String: return one["how"]),
		[RideGate.CROSSED, RideLab.FELL])
	var stops: Array = tries[0]["stops"]
	assert_eq(stops.map(func(stop: Dictionary) -> int: return stop["at"]), [0, 1, 2, 3, 4])
	for i in 4:
		assert_almost_eq(float(stops[i]["off"]), float(_watch.touches[i]["off"]), 0.01)
		assert_almost_eq(float(stops[i]["stood"]), _watch.touches[i]["ticks"] / 120.0, 0.001)
		assert_true(stops[i]["jumped"])
	assert_eq((tries[1]["stops"] as Array).size(), 1)
	assert_false(tries[1]["stops"][0]["jumped"], "they walked off the lip")
