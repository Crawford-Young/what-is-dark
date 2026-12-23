class_name ZoneFade
extends Node3D
## A v2 zone's lamps and its per-loop fade (issue #24). `Zone` adds one as `Lamps` and calls
## `apply(loop)` whenever a loop is applied. Every number is `LoopFade`'s, worked out from the
## sidecar; this node only puts them on lamps, meshes, materials and the environment. Each loop is
## set outright, never from the one before, so loop 0 is the shipped place again.

const PER_OBJECT: Array[String] = ["solid", "dead", "gain"]
## Godot's AgX as Blender's "AgX - Medium High Contrast", the look every place is built under: fitted
## on 13 greys (0.005 to 16) and 3 colours, 0.005 RMS on the display value, where the default 1.25 /
## 16.29 leaves 0.022.
const AGX_CONTRAST := 1.5
const AGX_WHITE := 8.0
## At Godot's default a lamp's grazing light stripes the look kitchen's cupboards with their own shadow.
const SHADOW_NORMAL_BIAS := 4.0

var _spec: FadeSpec
var _materials: MaterialSpec
var _patterns: Dictionary
## Sidecar object name -> its meshes: its art, or the boxes `Zone` redrew for a stripped object.
var _drawn: Dictionary[String, Array] = {}
## The layers each mesh of a `gone_at` object ships on, to put it back on.
var _layers: Dictionary[MeshInstance3D, int] = {}
var _room: Vector3
var _environment: Environment


## `room` is the place's size, `patterns` the material by record name.
func _init(
	fade: FadeSpec, materials: MaterialSpec, patterns: Dictionary, drawn: Dictionary[String, Array],
	room: Vector3
) -> void:
	_spec = fade
	_materials = materials
	_patterns = patterns
	_drawn = drawn
	_room = room
	for node in fade.nodes:
		if node["gone_at"] != null:
			for mesh: MeshInstance3D in drawn.get(node["name"], []):
				_layers[mesh] = mesh.layers
	for light in fade.lights:
		add_child(_lamp(light, room.length()))
	for material_name in patterns:
		var record: Dictionary = materials.materials[material_name]
		_set_uniforms(material_name, LoopFade.place_uniforms(fade.fade, record["memory"]))


## Takes a copy of the scene's environment, which other instances of the scene share, and gives it
## Blender's tone curve; from now on the loops set its exposure and its glow. The surfaces' own
## bounced light takes the place of its flat ambient and of the background it would reflect: neither
## would follow the lamps. The caller puts the copy in the scene. `shared` is null where it has none.
func own_environment(shared: Environment) -> Environment:
	_environment = shared.duplicate() as Environment if shared else Environment.new()
	_environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	_environment.tonemap_agx_contrast = AGX_CONTRAST
	_environment.tonemap_agx_white = AGX_WHITE
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	_environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	return _environment


func _enter_tree() -> void:
	get_viewport().size_changed.connect(_apply_glare)


func _exit_tree() -> void:
	get_viewport().size_changed.disconnect(_apply_glare)


func apply(loop: int) -> void:
	for light in _spec.lights:
		var lamp := get_node(_node_name(light)) as Light3D
		lamp.visible = not LoopFade.is_dead(light, _spec.fade, loop)
		lamp.light_energy = _energy(light, loop)
	for node in _spec.nodes:
		_apply_state(node, LoopFade.node_state(node, _spec.fade, loop))
	var bounce := LoopFade.bounce(_spec.lights, _spec.fade, loop, _room)
	for material_name in _patterns:
		var record: Dictionary = _materials.materials[material_name]
		_set_uniforms(material_name, LoopFade.loop_uniforms(
			_spec.fade, loop, record["practical"], record["memory"]
		))
		_set_uniforms(material_name, bounce)
	if _environment:
		_environment.tonemap_exposure = LoopFade.exposure(_spec.fade, loop)
	_apply_glare()


## The bloom reaches over a share of the frame, so a resize changes it too. A place without lamps
## keeps the scene's environment, and with it the scene's own glow.
func _apply_glare() -> void:
	if _environment == null:
		return
	var frame := get_viewport().get_texture().get_size()
	var settings := LoopFade.glow(_spec.glare, _environment.tonemap_exposure, frame)
	for property in settings:
		_environment.set(property, settings[property])


## A gone mesh leaves every layer: it is neither drawn nor casts a shadow, while its children, which
## `visible` would take along, stay.
func _apply_state(node: Dictionary, state: Dictionary) -> void:
	for mesh: MeshInstance3D in _drawn.get(node["name"], []):
		if _layers.has(mesh):
			set_layers(mesh, 0 if state["hidden"] else _layers[mesh])
		for key in PER_OBJECT:
			mesh.set_instance_shader_parameter(key, state[key])


## Changes a node's layers while it is hidden. The renderer pairs each mesh with the lamps that reach
## it, and undoes a pair only while the two still share a layer (Godot 4.7.1, `renderer_scene_cull.cpp`
## `_instance_unpair`). Layers changed on a drawn mesh leave the pair behind when the lamp is freed:
## engine errors, and a crash if the mesh is touched after that. Hiding it undoes its pairs first.
static func set_layers(node: VisualInstance3D, layers: int) -> void:
	if node.layers == layers:
		return
	var shown := node.visible
	node.hide()
	node.layers = layers
	node.visible = shown


func _set_uniforms(material_name: String, uniforms: Dictionary) -> void:
	for key in uniforms:
		(_patterns[material_name] as ShaderMaterial).set_shader_parameter(key, uniforms[key])


## Both kinds fall off with the square of the distance; an area lamp's energy is normalized, so its
## size spreads its watts and adds none.
func _lamp(light: Dictionary, room: float) -> Light3D:
	var loudest := 0.0
	for loop in ErosionLogic.PLATEAU_LOOP + 1:
		loudest = maxf(loudest, _energy(light, loop))
	var reach := LoopFade.lamp_range(loudest, room)
	var lamp: Light3D
	if light["kind"] == "area":
		var area := AreaLight3D.new()
		area.area_size = light["size_m"]
		area.area_normalize_energy = true
		area.area_attenuation = 2.0
		area.area_range = reach
		area.basis = Basis.looking_at(light["direction"], light["up"])
		lamp = area
	else:
		var omni := OmniLight3D.new()
		omni.light_size = light["radius_m"]
		omni.omni_attenuation = 2.0
		omni.omni_range = reach
		lamp = omni
	lamp.name = _node_name(light)
	lamp.position = light["position"]
	# Godot reads a light's colour as sRGB; the sidecar's is scene-linear.
	lamp.light_color = (light["color"] as Color).linear_to_srgb()
	lamp.shadow_enabled = true
	lamp.shadow_normal_bias = SHADOW_NORMAL_BIAS
	return lamp


func _energy(light: Dictionary, loop: int) -> float:
	return LoopFade.energy(light["kind"], LoopFade.lamp_watts(light, _spec.fade, loop))


static func _node_name(light: Dictionary) -> String:
	return (light["name"] as String).validate_node_name()
