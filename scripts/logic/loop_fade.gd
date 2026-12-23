class_name LoopFade
extends RefCounted
## The per-loop fade of a Blender-exported place (issue #24): `wid_common.apply_loop`'s arithmetic on
## the sidecar's own records (`FadeSpec`), for `Zone` to put on its lamps, meshes and materials.
## Every number comes from the sidecar; the surface half, `_fade_group`, is `loop_fade.gdshaderinc`.
##
## Every function wants a `FadeSpec` without errors: a defective key is absent from `fade`. The
## game's loop count never stops, so past the plateau each table holds its last value.

## A lamp may be cut where it lights a white floor this little: 0.1 % of white.
const FAINT := 0.001
## Godot fades a lamp out over its range by (1 - (d / range)^4)^2. At 3 rooms' length that has taken
## 2.5 % at the far end of the room; a longer range only wastes shadow depth.
const ROOMS_REACHED := 3.0
## Godot's glow has 7 levels, `glow_levels/1` to `/7`.
const GLOW_LEVELS := 7
## The brightest a pixel may be, in scene-linear light, before the glow spreads it.
const GLOW_CAP := 200.0
## The bounced light of a lamp, per watt over the square of the distance: one number for every lamp,
## place and loop, fitted on three frames of one place at loop 0 against Blender's.
const BOUNCE := 0.003
## `bounce.gdshaderinc`'s arrays. The school, the place with the most, has 43 lamps.
const BOUNCE_MAX := 64


static func loop_index(loop: int) -> int:
	return clampi(loop, 0, ErosionLogic.PLATEAU_LOOP)


## A lamp or practical is dead when its roll is under the loop's share, strictly: `light_r` is one
## of the record's keys, and `null` (an object that is no lamp's panel) never dies.
static func is_dead(record: Dictionary, fade: Dictionary, loop: int) -> bool:
	return record["light_r"] != null and record["light_r"] < fade["dead"][loop_index(loop)]


## A lamp's Blender watts at this loop, dead or not: the desaturation dims it, and the dominant
## lamps gain as the others die.
static func lamp_watts(light: Dictionary, fade: Dictionary, loop: int) -> float:
	var dimmed: float = 1.0 - fade["lamp_dim"] * fade["desat"][loop_index(loop)]
	return light["energy0_w"] * dimmed * _gain(light, fade, loop)


## Blender's watts as Godot's `light_energy`, for a lamp with decay 2 (and an area lamp whose energy
## is normalized). Both engines light a white Lambert floor square under the lamp:
## - Blender, point: P watts leave as P / 4pi per steradian, so E = P / (4pi d^2) and the floor
##   shows E / pi. Area: a Lambert panel of P watts sends P / pi per steradian straight ahead, so
##   the floor shows P / (pi^2 d^2).
## - Godot folds the pi of Lambert into the energy: the floor shows energy / d^2 for both kinds.
## Measured on both sides: within 0.5 % at 4 m, square under the lamp and 3 m off it.
static func energy(kind: String, watts: float) -> float:
	return watts / (PI * PI) if kind == "area" else watts / (4.0 * PI * PI)


## Godot's lamps end at a range, Blender's never. `room` is the place's length corner to corner.
static func lamp_range(light_energy: float, room: float) -> float:
	return clampf(sqrt(light_energy / FAINT), 1.0, maxf(room * ROOMS_REACHED, 1.0))


## The lamps' light come back off the room, as `bounce.gdshaderinc` uniforms: where it comes from, how
## far it spreads and how much there is, for each lamp that burns at this loop. `room` is the place's
## size. A lamp's bounce comes off as much of the room as the lamp lights to white at loop 0 (energy /
## d^2 = 1), and at most off half its length.
static func bounce(
	lights: Array[Dictionary], fade: Dictionary, loop: int, room: Vector3
) -> Dictionary:
	var half := room[room.max_axis_index()] / 2.0
	var at := PackedVector4Array()
	var light := PackedVector3Array()
	for lamp in lights:
		if is_dead(lamp, fade, loop):
			continue
		var from: Vector3 = lamp["position"]
		var spread := minf(energy(lamp["kind"], lamp["energy0_w"]), half * half)
		at.append(Vector4(from.x, from.y, from.z, spread))
		var color: Color = lamp["color"]
		light.append(Vector3(color.r, color.g, color.b) * lamp_watts(lamp, fade, loop) * BOUNCE)
	return {"bounce_count": at.size(), "bounce_at": at, "bounce_light": light}


## What the fade does to one exported object: `hidden` is its own mesh only, never its children;
## the rest are the shader's per-object values.
static func node_state(node: Dictionary, fade: Dictionary, loop: int) -> Dictionary:
	var gone: Variant = node["gone_at"]
	return {
		"hidden": gone != null and loop_index(loop) >= gone,
		"solid": 1.0 if node["solid"] else 0.0,
		"dead": 1.0 if is_dead(node, fade, loop) else 0.0,
		"gain": 0.0 if node["light_r"] == null else _gain(node, fade, loop) - 1.0,
	}


## The factor on the light before the tone curve; the sidecar counts in stops.
static func exposure(fade: Dictionary, loop: int) -> float:
	return pow(2.0, fade["exposure0"] + fade["exposure_lift"][loop_index(loop)])


## Blender's Bloom as Godot's glow: `Environment` property -> value, for a frame of `frame` pixels.
## The mix was fitted on both programs' own output at 450 px (0.007 to 0.19 RMS on scene-linear
## light over five pictures): Blender halves the frame while its size lasts and its two widest
## halvings hardly show; it is dimmed on a lone hot pixel, which `GLOW_CAP` stands in for. Godot's
## glow sees the light after the exposure, Blender's compositor before it.
static func glow(glare: Dictionary, light_factor: float, frame: Vector2) -> Dictionary:
	if glare.is_empty():
		return {"glow_enabled": false}
	var reach := maxf(glare["size"] * minf(frame.x, frame.y), 2.0)
	var halvings := floori(log(reach) / log(2.0))
	var levels := clampi(halvings - 2, 1, GLOW_LEVELS)
	var threshold: float = glare["threshold"] * light_factor
	var settings := {
		"glow_enabled": true,
		"glow_blend_mode": Environment.GLOW_BLEND_MODE_ADDITIVE,
		"glow_normalized": true,
		"glow_intensity": glare["strength"] * minf(float(levels) / halvings, 1.0),
		"glow_strength": 1.0,
		"glow_bloom": 0.0,
		"glow_hdr_threshold": threshold,
		"glow_hdr_scale": 2.0 * threshold,
		"glow_hdr_luminance_cap": GLOW_CAP * light_factor,
	}
	for level in range(1, GLOW_LEVELS + 1):
		settings["glow_levels/%d" % level] = 1.0 if level <= levels else 0.0
	return settings


## The fade's constants as `course_pattern.gdshaderinc` uniforms, for one material.
static func place_uniforms(fade: Dictionary, memory: bool) -> Dictionary:
	var u := {
		"fade_on": true,
		"fade_memory": memory,
		"fade_core": fade["core_y_m"],
		"fade_value_dim": fade["value_dim"],
		"fade_emission_dim": fade["emission_dim"],
		"edge_noise_depth": fade["edge_noise_depth_m"],
		"edge_slope": fade["edge_slope"],
		"edge_dark_depth": fade["edge_dark_m"],
		"edge_dark": fade["edge_dark"],
		"hole_slope": fade["hole_slope"],
		"rim_slope": fade["rim_slope"],
		"rim_floor": fade["rim_floor"],
	}
	for noise: String in ["edge_noise", "hole_noise"]:
		for key in MaterialSpec.NOISE_KEYS:
			u["%s_%s" % [noise, key]] = fade[noise][key]
	return u


## The uniforms a loop changes on one material. A memory material desaturates on its own, later
## curve; a practical glow fails with the loop's dead share.
static func loop_uniforms(
	fade: Dictionary, loop: int, practical: bool, memory: bool
) -> Dictionary:
	var n := loop_index(loop)
	return {
		"fade_desat": fade["mem_desat" if memory else "desat"][n],
		"fade_edge": fade["edge_m"][n],
		"fade_holes": fade["holes"][n],
		"fade_glow": 1.0 - fade["dead"][n] if practical else 1.0,
	}


static func _gain(record: Dictionary, fade: Dictionary, loop: int) -> float:
	return fade["dominant_gain"][loop_index(loop)] if record["dominant"] else 1.0
