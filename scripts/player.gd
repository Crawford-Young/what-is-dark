class_name Player
extends CharacterBody3D
## Node layer: reads input + raycasts, delegates all math to logic scripts.
## Source movement core (momentum lab, ADOPTED 2026-07-24): YawDrain-buffered
## yaw, auto-hop on held jump, pre-slide surf clip on steep contacts.

const MOUSE_SENS := 0.002
const GLANCE_TURN_SPEED := 18.0
const FLOOR_LIMIT_DEG := 38.0  ## lab-parity classification boundary: steeper than
## this = wall (surfable in 3b). Every existing lap floor is flat (normal y = 1.0),
## so nothing reclassifies; 38° must hold so future pitched ramps read as walls.
const ACTIVATE_RANGE := 200.0  ## gate-activate ray length (m). Generous on purpose: the
## gate lab measures natural click distances, so range must never be the binding limit.
## Colliders a wall ride never uses: chasm and barrier lips (#26), tagged `ride=False` in the
## builder and grouped by `Zone`.
const NO_RIDE_GROUP := "no_ride"

var frozen := false
var glancing := false
var _jump_was_down := false
var _rays_stale := false
## is_on_floor() reports the last move_and_slide, so after a teleport it still
## describes where the body WAS: a grounded restart would apply one tick of
## ground friction to the spawn velocity (issue #20). Cleared by the next slide.
var _floor_stale := false
## Esc freed the cursor: until a click takes it back it belongs to the desktop, so its motion turns
## nothing. Kept here because a display server without a mouse always reports a free cursor.
var _cursor_free := false
## The click that took the cursor back does only that; the next one works a gate.
var _click_spent := false

var _yaw := 0.0
var _pitch := 0.0
var _glance_amount := 0.0
var _yaw_drain := YawDrain.new()  ## drains render-rate mouse yaw across physics
## ticks in a bounded window; camera facing uses the same smoothed yaw as the
## wish direction (single rotation path — see YawDrain docstring)

@onready var _head: Node3D = $Head


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	floor_snap_length = 0.0
	wall_min_slide_angle = 0.0
	floor_max_angle = deg_to_rad(FLOOR_LIMIT_DEG)


func _unhandled_input(event: InputEvent) -> void:
	# The cursor comes first: a held rider (a fall, a catch) can still leave the window.
	var before := Input.MOUSE_MODE_VISIBLE if _cursor_free else Input.MOUSE_MODE_CAPTURED
	var after := mouse_mode_after(event, before)
	if after != before:
		Input.mouse_mode = after
		_cursor_free = after == Input.MOUSE_MODE_VISIBLE
		_click_spent = not _cursor_free
	if frozen or _cursor_free:
		return
	if event is InputEventMouseMotion:
		_yaw_drain.add_delta(-event.relative.x * MOUSE_SENS)
		_pitch = clampf(_pitch - event.relative.y * MOUSE_SENS, -1.2, 1.2)


## The mouse mode `event` leaves: Esc frees the cursor, a left click takes it back.
static func mouse_mode_after(event: InputEvent, current: Input.MouseMode) -> Input.MouseMode:
	if event.is_action_pressed(&"ui_cancel"):
		return Input.MOUSE_MODE_VISIBLE
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		return Input.MOUSE_MODE_CAPTURED
	return current


func _physics_process(delta: float) -> void:
	if frozen:
		return
	_yaw += _yaw_drain.drain_tick()
	rotation.y = _yaw
	glancing = Input.is_action_pressed(&"glance")
	_glance_amount = move_toward(_glance_amount, PI if glancing else 0.0, GLANCE_TURN_SPEED * delta)
	_head.rotation.y = _glance_amount
	_head.rotation.x = _pitch if not glancing else -_pitch

	var input_2d := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")
	var jump_down := Input.is_action_pressed(&"jump")
	var wish_dir := transform.basis * Vector3(input_2d.x, 0.0, input_2d.y)
	wish_dir.y = 0.0
	if wish_dir.length_squared() > 0.000001:
		wish_dir = wish_dir.normalized()
	var forward_speed := -(transform.basis.inverse() * velocity).z

	var wall_normal := _wall_normal()
	var on_wall := WallrunLogic.is_rideable_normal(wall_normal)
	var air_wish_speed := minf(SourceMove.RUN_SPEED, SourceMove.AIR_CAP)

	var on_floor := is_grounded()
	if WallrunLogic.can_wallrun(on_floor, on_wall, forward_speed):
		velocity = SourceMove.apply_gravity(velocity, delta)
		velocity = WallrunLogic.ride_velocity(velocity, wall_normal)
		if WallrunLogic.jump_pressed(_jump_was_down, jump_down):
			velocity = WallrunLogic.kick_velocity(velocity, wall_normal)
	elif on_floor and jump_down:
		# Auto-hop: jump fires on the landing frame, friction never bites.
		velocity = SourceMove.jump(velocity)
		velocity = SourceMove.accelerate(velocity, wish_dir, air_wish_speed, SourceMove.AIR_ACCEL, delta)
	elif on_floor:
		velocity = SourceMove.apply_friction(velocity, delta)
		velocity = SourceMove.accelerate(velocity, wish_dir, SourceMove.RUN_SPEED, SourceMove.GROUND_ACCEL, delta)
	else:
		velocity = SourceMove.accelerate(velocity, wish_dir, air_wish_speed, SourceMove.AIR_ACCEL, delta)
		velocity = SourceMove.apply_gravity(velocity, delta)

	var pre_slide_velocity := velocity
	move_and_slide()
	_floor_stale = false
	var steep: Array[Vector3] = []
	for i in get_slide_collision_count():
		var normal := get_slide_collision(i).get_normal()
		if normal.dot(Vector3.UP) < cos(deg_to_rad(FLOOR_LIMIT_DEG)):  # steeper than floor_max_angle
			steep.append(normal)
	if steep.size() > 0 and not is_on_floor():
		# Godot GROUNDED move_and_slide deletes horizontal-into-wall velocity on
		# steep walls (anti-climb). Recompute from the pre-slide velocity with
		# Source clip semantics (lab lesson, 9822c47).
		velocity = SourceMove.clip_multi(pre_slide_velocity, steep)
	_jump_was_down = jump_down
	_rays_stale = false

	if Input.is_action_just_pressed(&"activate") and not _click_spent:
		_activate_gate()
	_click_spent = false


## The wall a ride may use: the left ray's hit, else the right's, skipping any collider in
## `NO_RIDE_GROUP` (a chasm or barrier lip, #26).
func _wall_normal() -> Vector3:
	var raw := Vector3.ZERO
	if _ride_hit($RayWallLeft):
		raw = $RayWallLeft.get_collision_normal()
	elif _ride_hit($RayWallRight):
		raw = $RayWallRight.get_collision_normal()
	return WallrunLogic.wall_normal_after_shift(_rays_stale, raw)


func _activate_gate() -> void:
	var from := ($Head/Camera as Camera3D).global_position
	var query := PhysicsRayQueryParameters3D.create(from, from + camera_forward() * ACTIVATE_RANGE)
	query.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return
	var gate := GateNode.resolve_gate(hit.collider as Node)
	if gate:
		gate.try_activate_from(hit.collider)


func _ride_hit(ray: RayCast3D) -> bool:
	if not ray.is_colliding():
		return false
	var body := ray.get_collider() as Node
	return body == null or not body.is_in_group(NO_RIDE_GROUP)


func camera_forward() -> Vector3:
	return -($Head/Camera as Camera3D).global_transform.basis.z


## Floor state that honours `_floor_stale`: false on the first tick after a teleport or
## shift_to, when is_on_floor() still reports the pre-teleport surface (#20, #40, #43).
func is_grounded() -> bool:
	return is_on_floor() and not _floor_stale


func teleport(pos: Vector3, face_dir: Vector3) -> void:
	global_position = pos
	velocity = Vector3.ZERO
	_floor_stale = true
	_yaw = atan2(-face_dir.x, -face_dir.z)
	rotation.y = _yaw
	_pitch = 0.0
	_glance_amount = 0.0
	# The head turns now, not on the next tick: a held rider has none until the fade-in is over.
	_head.rotation = Vector3.ZERO
	glancing = false
	_jump_was_down = false
	_rays_stale = true
	_yaw_drain.reset()


func shift_to(pos: Vector3) -> void:
	global_position = pos
	# Carried velocity arrives intact (#40, same rule as teleport, #20): is_on_floor()
	# is stale after the move, so no friction or jump on the first tick.
	_floor_stale = true
	_rays_stale = true
