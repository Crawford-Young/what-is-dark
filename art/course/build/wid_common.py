"""Shared look-dev kit for the seven places (#22): scene setup, the per-loop fade, mesh helpers.

Run inside Blender (bpy). A place's builder execs this file, builds its geometry through the
helpers, then calls apply_loop(n) before each render. Notes: docs/places.md.

The fade is visual only (places.md, "The fade, every loop"):
  - every material runs through the WID_Fade group: it desaturates by the scene's
    wid_desat (memory materials use wid_mem_desat) and dissolves geometry beyond the
    place's core along y, by wid_edge metres, into the void;
  - objects with a custom prop `gone_at` are hidden from that loop on (detail loss);
  - lamps with a `light_r` roll die when light_r < the loop's dead fraction (light failure);
    a place's dominant lights roll 1.0 and never die, so plateau keeps one line of light;
  - from loop 2, walls and dressing open ragged holes onto the void (wid_holes);
  - objects with `solid` = 1 (the surfaces you ride: floors, ride walls, ramps) never
    dissolve, open holes or darken with the desat; the v2 export refuses a ridden box that is
    not solid. A no-ride prop that is not solid opens all over here; Godot keeps its upward
    faces whole, because a rider can stand on them;
  - dominant lamps (and their panels) brighten per loop by DOMINANT_GAIN while the scene's
    exposure lifts by EXPOSURE_LIFT: the void stays black, the ridden line stays lit.

Erosion is not visual: it is the geometry Godot plays. Every PLAY box carries a record in its
object's `wid_boxes` custom prop (a JSON list, one entry per box, in mesh order): its role
(course_decl.gd ROLES), its loop-0 world centre and size, and an optional erode
(axis, min, anchor) in the Blender frame. apply_loop(n) re-sizes the eroding boxes with
erosion_logic.gd's formula, so a render at loop n shows the course Godot builds at loop n.
export.py turns the records into the Godot sidecar. They are the collider source: the mesh is
only read to check the records against it. A box tagged ride=False (a chasm or barrier lip, #26)
records "ride": false, and its side faces never carry a wall ride in Godot.

Materials travel as records too, never as nodes (#24, sidecar v2). A texture callback states its
pattern in a `wid_pattern` attribute (kind and literals, in Blender's world metres), and material()
stores the material's full record as JSON in its `wid_material` custom prop. A look the schema
cannot say (an untagged callback, a bump on anything but its own tiles) leaves no record: the place
still builds and renders, but only as a v1 sidecar. A builder whose exported surfaces all carry
records opts in to v2 with the scene prop `wid_sidecar` = 2 (absent = 1). At a place scale other than
1 the record is scaled with what the nodes draw (_textured()), so its literals stay the room's metres.

Scale (#26): reset_scene(name, scale=S) builds a place S times the school's (the kitchen is
at 100; the 10x look kitchen stays at 1).
The rider never scales; the room does. So every look literal measured in the room's metres scales
with it: bevel widths, texture scales, lamp radii, the void bite and its noise, the camera's far
clip and the door pitch (doors()) x S; per-metre haze / S; lamp energy x S^2 (the same light over
S times the distance). Geometry a builder passes (box centres and sizes, lamp positions and sizes)
is already in the room's metres and is never scaled. At S = 1 (the default) every value is exactly
the literal it multiplies and no wid_scale prop is written, so the school exports as it did.
"""
import json
import math
import random

import bpy
import bmesh

# Per-loop fade table, loop 0..5 (places.md).
DESAT = [0.0, 0.20, 0.45, 0.65, 0.80, 0.90]
MEM_DESAT = [0.0, 0.0, 0.0, 0.15, 0.30, 0.35]
EDGE = [0.0, 1.0, 3.0, 6.0, 10.0, 15.0]
DEAD = [0.0, 1 / 6, 1 / 3, 0.5, 0.8, 0.9]
# haze: absorption pulls distance into black, a little scatter haloes the lamps; both thicken per loop
ABSORB = [0.018, 0.020, 0.022, 0.025, 0.028, 0.032]
# late loops punch ragged holes in walls and dressing (noise threshold; 0 = none)
HOLES = [0.0, 0.0, 0.30, 0.37, 0.42, 0.46]
SCATTER = [0.004, 0.0045, 0.005, 0.006, 0.007, 0.008]
# as the practical lights die, the dominant ones flare and the eye adapts to the dark,
# so the surfaces you ride stay readable at plateau (stops of exposure lift per loop)
DOMINANT_GAIN = [1.0, 1.1, 1.3, 1.7, 2.2, 2.8]
EXPOSURE_LIFT = [0.0, 0.05, 0.15, 0.3, 0.45, 0.6]
EXPOSURE0 = -0.6           # the shipped exposure, in stops

# The fade's fixed numbers. _fade_group and apply_loop run on them and export.py writes them to
# sidecar v2's `fade` (#24), so Godot never retypes one. Metres and per-metre rates (these and EDGE) are
# the school's: fade_lengths() brings them to the place's scale. Shares, stops and noise units never scale.
LAMP_DIM = 0.3             # share of a lamp's energy lost at full desat
VALUE_DIM = 0.35           # share of a surface's value lost at full desat
EMISSION_DIM = 0.4         # share of an emission lost at full desat
# Noise Texture inputs, on the world position; lacunarity and distortion are the node's defaults
EDGE_NOISE = {"scale": 0.45, "detail": 6.0, "roughness": 0.65, "lacunarity": 2.0, "distortion": 0.0}
EDGE_NOISE_DEPTH = 4.0     # the most metres the noise (0..1) can hold the void bite back; it never bites early
EDGE_SLOPE = 3.0           # alpha lost per metre past the bite
EDGE_DARK_DEPTH = 4.0      # metres past the shrunken core to reach the full darkening
EDGE_DARK = 0.85           # the full darkening
HOLE_NOISE = {"scale": 0.55, "detail": 8.0, "roughness": 0.6, "lacunarity": 2.0, "distortion": 0.0}
HOLE_SLOPE = 25.0          # alpha per unit of noise over the loop's HOLES threshold
RIM_SLOPE = 6.0            # a hole's scorched rim: brightness per unit of noise over the threshold
RIM_FLOOR = 0.25           # brightness at the hole's lip

# erosion_logic.gd: world_scale(loop) = clamp(loop / PLATEAU_LOOP, 0, 1)
PLATEAU_LOOP = 5

# COURSE holds what the exporter reads besides boxes: the SPAWN, MARKER_n and DOOR empties and
# the LINE curve. It is never exported to the glb.
COLLECTIONS = ("PLAY", "DRESS", "MEMORY", "LIGHT", "CAM", "COURSE")


# ---------------------------------------------------------------- scene

def reset_scene(name, scale=1.0):
    """Empty the file and set up one scene: metric, black void, Cycles on the GPU (CPU without
    one), at `scale` times the school (module docstring). Call it before any
    material: the fade group reads the scale."""
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.curves, bpy.data.lights,
                 bpy.data.cameras, bpy.data.node_groups, bpy.data.collections, bpy.data.worlds):
        for block in list(coll):
            coll.remove(block)
    sc = bpy.context.scene
    sc.name = name
    if "wid_scale" in sc:   # a rebuilt file keeps its scene props; scale 1 leaves none behind
        del sc["wid_scale"]
    if scale != 1.0:
        sc["wid_scale"] = float(scale)
    sc.unit_settings.system = "METRIC"
    sc.render.engine = "CYCLES"
    prefs = bpy.context.preferences.addons["cycles"].preferences
    prefs.compute_device_type = "OPTIX"
    prefs.refresh_devices()
    for d in prefs.devices:
        d.use = d.type == "OPTIX"
    gpu = any(d.use for d in prefs.devices)  # none in a cloud container, where only export runs
    sc.cycles.device = "GPU" if gpu else "CPU"
    sc.cycles.samples = 192
    sc.cycles.use_adaptive_sampling = True
    sc.cycles.use_denoising = True
    sc.cycles.denoiser = "OPTIX" if gpu else "OPENIMAGEDENOISE"
    sc.cycles.max_bounces = 8
    sc.cycles.transparent_max_bounces = 16
    sc.cycles.volume_step_rate = 2.0
    sc.render.resolution_x = 1920
    sc.render.resolution_y = 1080
    sc.render.film_transparent = False
    sc.view_settings.view_transform = "AgX"
    try:
        sc.view_settings.look = "AgX - Medium High Contrast"
    except TypeError:
        pass
    world = bpy.data.worlds.new("Void")
    sc.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputWorld")
    bg = nt.nodes.new("ShaderNodeBackground")
    bg.inputs["Color"].default_value = (0, 0, 0, 1)
    bg.inputs["Strength"].default_value = 0.0
    ab = nt.nodes.new("ShaderNodeVolumeAbsorption")
    ab.name = "Absorb"
    ab.inputs["Color"].default_value = (0.0, 0.0, 0.0, 1)
    ab.inputs["Density"].default_value = ABSORB[0]
    sca = nt.nodes.new("ShaderNodeVolumeScatter")
    sca.name = "Fog"
    sca.inputs["Density"].default_value = SCATTER[0]
    sca.inputs["Anisotropy"].default_value = 0.6
    add = nt.nodes.new("ShaderNodeAddShader")
    nt.links.new(ab.outputs[0], add.inputs[0])
    nt.links.new(sca.outputs[0], add.inputs[1])
    nt.links.new(bg.outputs[0], out.inputs["Surface"])
    nt.links.new(add.outputs[0], out.inputs["Volume"])
    sc.view_settings.exposure = EXPOSURE0
    sc["wid_exposure0"] = EXPOSURE0
    _bloom(sc)
    for c in COLLECTIONS:
        col = bpy.data.collections.new(c)
        sc.collection.children.link(col)
    return sc


def _bloom(sc):
    """Soft glare round the lamps, the way a tired eye sees fluorescents. Best effort: the
    compositor API moved in Blender 5, so a failure here leaves the render unbloomed."""
    try:
        ng = bpy.data.node_groups.new("WID_Comp", "CompositorNodeTree")
        ng.interface.new_socket("Image", in_out="OUTPUT", socket_type="NodeSocketColor")
        rl = ng.nodes.new("CompositorNodeRLayers")
        gl = ng.nodes.new("CompositorNodeGlare")
        for key, val in (("Type", "Bloom"), ("Quality", "High")):
            if key in gl.inputs:
                gl.inputs[key].default_value = val
        for key, val in (("Threshold", 1.0), ("Strength", 0.35), ("Size", 0.6)):
            if key in gl.inputs:
                gl.inputs[key].default_value = val
        out = ng.nodes.new("NodeGroupOutput")
        ng.links.new(rl.outputs["Image"], gl.inputs["Image"])
        ng.links.new(gl.outputs["Image"], out.inputs[0])
        sc.compositing_node_group = ng
        sc.render.use_compositing = True
        sc["wid_bloom"] = "ok"
    except Exception as exc:  # noqa: BLE001 - look-dev nicety, never fatal
        sc["wid_bloom"] = repr(exc)


def place_scale():
    """The scene's scale against the school (reset_scene), 1.0 when it never set one."""
    return bpy.context.scene.get("wid_scale", 1.0)


def fade_lengths():
    """The fade's lengths and per-metre rates at the place's scale, in the room's metres, by their
    sidecar `fade` key: what _fade_group and apply_loop run on, and what export.py writes."""
    S = place_scale()
    return {"edge_m": [e * S for e in EDGE],
            "edge_noise": dict(EDGE_NOISE, scale=EDGE_NOISE["scale"] / S),
            "edge_noise_depth_m": EDGE_NOISE_DEPTH * S,
            "edge_slope": EDGE_SLOPE / S,
            "edge_dark_m": EDGE_DARK_DEPTH * S,
            "hole_noise": dict(HOLE_NOISE, scale=HOLE_NOISE["scale"] / S)}


def doors(length, pitch):
    """Door (or drawer) fronts along a run of `length` m, `pitch` school-scale metres apart:
    (count, width), at least one."""
    n = max(1, round(length / (pitch * place_scale())))
    return n, length / n


def set_fog_color(rgb):
    bpy.context.scene.world.node_tree.nodes["Fog"].inputs["Color"].default_value = (*rgb, 1)


def set_haze(scale):
    """Scale this place's haze. ABSORB and SCATTER are per metre, tuned in the school's 4 m
    corridor; apply_loop already divides them by the place's scale, and this multiplies on top
    (the 10x look kitchen, built at scale 1, thins them by hand)."""
    bpy.context.scene["wid_haze"] = float(scale)


def set_core(y_min, y_max):
    """The place's core along y; the void eats inward from both ends by wid_edge."""
    sc = bpy.context.scene
    sc["wid_core_min"] = float(y_min)
    sc["wid_core_max"] = float(y_max)


def coll(name):
    return bpy.data.collections[name]


# ---------------------------------------------------------------- fade group

def _fade_group():
    ng = bpy.data.node_groups.get("WID_Fade")
    if ng:
        return ng
    ng = bpy.data.node_groups.new("WID_Fade", "ShaderNodeTree")
    io = ng.interface
    io.new_socket("Color", in_out="INPUT", socket_type="NodeSocketColor")
    io.new_socket("Emission", in_out="INPUT", socket_type="NodeSocketFloat")
    io.new_socket("Memory", in_out="INPUT", socket_type="NodeSocketFloat")
    io.new_socket("Color", in_out="OUTPUT", socket_type="NodeSocketColor")
    io.new_socket("Alpha", in_out="OUTPUT", socket_type="NodeSocketFloat")
    io.new_socket("Emission", in_out="OUTPUT", socket_type="NodeSocketFloat")
    N, L = ng.nodes, ng.links
    at = fade_lengths()   # the void bite, its noise and its scorch are in the room's metres
    gi = N.new("NodeGroupInput")
    go = N.new("NodeGroupOutput")

    def attr(name, kind="VIEW_LAYER"):
        a = N.new("ShaderNodeAttribute")
        a.attribute_type = kind
        a.attribute_name = name
        return a.outputs["Fac"]

    def math(op, a, b=None, clamp=False):
        m = N.new("ShaderNodeMath")
        m.operation = op
        m.use_clamp = clamp
        for i, v in enumerate((a, b)):
            if v is None:
                continue
            if isinstance(v, (int, float)):
                m.inputs[i].default_value = v
            else:
                L.new(v, m.inputs[i])
        return m.outputs[0]

    def noise_fac(settings):
        n = N.new("ShaderNodeTexNoise")
        for key, v in settings.items():
            n.inputs[key.title()].default_value = v
        L.new(geo.outputs["Position"], n.inputs["Vector"])
        return n.outputs["Fac"]

    # desaturation: memory materials follow their own, later curve
    desat = N.new("ShaderNodeMix")
    desat.data_type = "FLOAT"
    L.new(gi.outputs["Memory"], desat.inputs["Factor"])
    L.new(attr("wid_desat"), desat.inputs[2])
    L.new(attr("wid_mem_desat"), desat.inputs[3])
    d = desat.outputs[0]
    hs = N.new("ShaderNodeHueSaturation")
    L.new(gi.outputs["Color"], hs.inputs["Color"])
    L.new(math("SUBTRACT", 1.0, d), hs.inputs["Saturation"])
    solid = attr("solid", "OBJECT")
    dim = math("MULTIPLY", math("MULTIPLY", d, VALUE_DIM), math("SUBTRACT", 1.0, solid))
    L.new(math("SUBTRACT", 1.0, dim), hs.inputs["Value"])

    # void bite: distance past the shrunken core along y, roughened by noise
    geo = N.new("ShaderNodeNewGeometry")
    sep = N.new("ShaderNodeSeparateXYZ")
    L.new(geo.outputs["Position"], sep.inputs[0])
    y = sep.outputs["Y"]
    e = attr("wid_edge")
    lo = math("ADD", attr("wid_core_min"), e)
    hi = math("SUBTRACT", attr("wid_core_max"), e)
    past = math("MAXIMUM", math("MAXIMUM", math("SUBTRACT", lo, y), math("SUBTRACT", y, hi)), 0.0)
    v = math("SUBTRACT", past, math("MULTIPLY", noise_fac(at["edge_noise"]), at["edge_noise_depth_m"]))
    edge_alpha = math("SUBTRACT", 1.0, math("MULTIPLY", v, at["edge_slope"], clamp=True))
    # holes: a second, finer noise under a per-loop threshold; memory objects keep whole
    above = math("SUBTRACT", noise_fac(at["hole_noise"]), attr("wid_holes"))
    hole_alpha = math("MAXIMUM", math("MULTIPLY", above, HOLE_SLOPE, clamp=True), gi.outputs["Memory"])
    rim = math("ADD", RIM_FLOOR, math("MULTIPLY", math("MULTIPLY", above, RIM_SLOPE, clamp=True), 1.0 - RIM_FLOOR))
    rim = math("MAXIMUM", math("MAXIMUM", rim, gi.outputs["Memory"]), solid)  # no scorch on what you ride
    alpha = math("MAXIMUM", math("MULTIPLY", edge_alpha, hole_alpha), solid)
    darken = math("SUBTRACT", 1.0, math("MULTIPLY", math("DIVIDE", past, at["edge_dark_m"], clamp=True), EDGE_DARK))
    darken = math("MULTIPLY", darken, rim)
    col = N.new("ShaderNodeMix")
    col.data_type = "RGBA"
    col.blend_type = "MULTIPLY"
    col.inputs["Factor"].default_value = 1.0
    rgba_in = [s for s in col.inputs if s.type == "RGBA"]
    L.new(hs.outputs["Color"], rgba_in[0])
    cv = N.new("ShaderNodeCombineColor")
    for i in range(3):
        L.new(darken, cv.inputs[i])
    L.new(cv.outputs[0], rgba_in[1])
    rgba_out = [s for s in col.outputs if s.type == "RGBA"][0]
    L.new(rgba_out, go.inputs["Color"])
    L.new(alpha, go.inputs["Alpha"])

    # emission: a dead lamp's panel goes dark; the rest dim with the desat, and a dominant
    # panel's gain (object prop, 0 when absent) brightens it as the others die
    alive = math("SUBTRACT", 1.0, attr("dead", "OBJECT"))
    em = math("MULTIPLY", math("MULTIPLY", gi.outputs["Emission"], alive),
              math("SUBTRACT", 1.0, math("MULTIPLY", d, EMISSION_DIM)))
    em = math("MULTIPLY", em, math("ADD", 1.0, attr("gain", "OBJECT")))
    L.new(math("MULTIPLY", em, darken), go.inputs["Emission"])
    return ng


def _node_value(node, socket):
    return round(node.inputs[socket].default_value, 6)  # sockets hold float32: 0.1 reads 0.10000000149


def _textured(tex, N, L):
    """Run a texture callback: its output socket and its pattern record, None when it has no
    wid_pattern tag. Noise and mortar smooth are read off the nodes it made, defaults included.
    What samples through world_tex_coord() is drawn S times larger at place scale S (#26), so there
    the noise scale goes / S and the metre literals (*_m) x S: the record says what the nodes draw."""
    first = len(N)
    out = tex(N, L)
    if not hasattr(tex, "wid_pattern"):
        return out, None
    rec = dict(tex.wid_pattern)
    for n in N[first:]:
        if n.type == "TEX_NOISE":
            rec["noise"] = {s.lower(): _node_value(n, s)
                            for s in ("Scale", "Detail", "Roughness", "Lacunarity", "Distortion")}
        elif n.type == "TEX_BRICK":
            rec["mortar_smooth"] = _node_value(n, "Mortar Smooth")
    S = place_scale()
    if S != 1.0:
        for n in [ln.to_node for n in N[first:] if n.label == PLACE_COORDS for ln in n.outputs[0].links]:
            if n.type == "TEX_NOISE":
                rec["noise"]["scale"] /= S
            else:
                rec.update({k: v * S for k, v in rec.items() if k.endswith("_m")})
    return out, rec


def material(name, color, rough=0.5, metal=0.0, emission=0.0, emit_color=None,
             memory=False, transmission=0.0, coat=0.0, base_tex=None, rough_tex=None, bump=None,
             practical=False):
    """Principled material routed through WID_Fade. base_tex/rough_tex/bump are callbacks
    (nodes, links) -> output socket, for procedural detail. A practical glow (a lit window,
    a screen) is a light with no lamp: its emission fails with the loop's dead fraction.
    Leaves the material's sidecar record in wid_material, when the schema can say it."""
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    N, L = nt.nodes, nt.links
    p = N["Principled BSDF"]
    p.inputs["Roughness"].default_value = rough
    p.inputs["Metallic"].default_value = metal
    p.inputs["Transmission Weight"].default_value = transmission
    p.inputs["Coat Weight"].default_value = coat
    g = N.new("ShaderNodeGroup")
    g.node_tree = _fade_group()
    pattern = {"kind": "plain", "color": list(color)}
    rough_pattern = bump_rec = None
    if base_tex:
        out, pattern = _textured(base_tex, N, L)
        L.new(out, g.inputs["Color"])
    else:
        g.inputs["Color"].default_value = (*color, 1)
    g.inputs["Emission"].default_value = emission
    g.inputs["Memory"].default_value = 1.0 if memory else 0.0
    L.new(g.outputs["Color"], p.inputs["Base Color"])
    L.new(g.outputs["Alpha"], p.inputs["Alpha"])
    if emission:
        ec = emit_color or color
        p.inputs["Emission Color"].default_value = (*ec, 1)
        L.new(g.outputs["Emission"], p.inputs["Emission Strength"])
    if rough_tex:
        out, rough_pattern = _textured(rough_tex, N, L)
        L.new(out, p.inputs["Roughness"])
    if bump:
        b = N.new("ShaderNodeBump")
        b.inputs["Strength"].default_value = 0.25
        L.new(bump(N, L), b.inputs["Height"])
        L.new(b.outputs["Normal"], p.inputs["Normal"])
        # the schema's bump height is the base pattern's own, and only tiles have one
        if pattern and pattern["kind"] == "tiles" and getattr(bump, "wid_pattern", None) == base_tex.wid_pattern:
            bump_rec = {"strength": _node_value(b, "Strength"), "distance_m": _node_value(b, "Distance")}
    if pattern and bool(rough_tex) == bool(rough_pattern) and bool(bump) == bool(bump_rec):
        m["wid_material"] = json.dumps({
            "pattern": pattern, "roughness": rough, "roughness_pattern": rough_pattern, "bump": bump_rec,
            "metallic": metal, "coat": coat, "coat_roughness": _node_value(p, "Coat Roughness"),
            "transmission": transmission, "emission": emission, "emission_color": list(emit_color or color),
            "memory": memory, "practical": practical, "detail": None})
    m["wid_memory"] = memory
    if practical:
        m["wid_emission0"] = emission
    return m


PLACE_COORDS = "place scale"   # label of a mapping node that carries the place's scale


def world_tex_coord(N, L, scale=1.0):
    """World-space position, scaled — procedural patterns line up across separate objects. `scale`
    is per school-scale metre, so a pattern grows with the place."""
    geo = N.new("ShaderNodeNewGeometry")
    mp = N.new("ShaderNodeMapping")
    s = scale / place_scale()
    mp.inputs["Scale"].default_value = (s, s, s)
    if s != scale:
        mp.label = PLACE_COORDS   # _textured() scales the pattern record with it
    L.new(geo.outputs["Position"], mp.inputs["Vector"])
    return mp.outputs[0]


# ---------------------------------------------------------------- geometry

# a box's 8 corners in mesh order (x slowest), and its 6 faces by the side they look at
_CORNERS = [(sx, sy, sz) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
_FACES = {"-x": (0, 1, 3, 2), "+x": (4, 6, 7, 5), "-y": (0, 4, 5, 1), "+y": (2, 3, 7, 6),
          "-z": (0, 2, 6, 4), "+z": (1, 5, 7, 3)}


def _corners(center, size, origin):
    """A box's corners relative to its object's origin. apply_loop rebuilds them the same way,
    so loop 0 lands on the shipped vertices bit for bit."""
    return [(center[0] - origin[0] + sx * (size[0] / 2), center[1] - origin[1] + sy * (size[1] / 2),
             center[2] - origin[2] + sz * (size[2] / 2)) for sx, sy, sz in _CORNERS]


def boxes_object(name, boxes, mats, collection, bevel=0.0, role=None, erode=None, origin=(0, 0, 0),
                 ride=True):
    """One mesh object from many axis-aligned boxes in world coords, boxes =
    [(center, size, mat_index[, opts])], with the object's origin at `origin`.

    role tags every box for the exporter (a course_decl.gd role), or "none" marks the whole
    object visual-only. Untagged boxes in PLAY fail the export. erode = (axis, min, anchor) in
    the Blender frame: axis 0 = x or 1 = y, min the plateau size, anchor -1 / 0 / +1 pins the
    low edge / centre / high edge. ride=False marks a chasm or barrier lip, whose side faces never
    carry a wall ride (#26). bevel is in school-scale metres (x the place's scale). opts overrides
    "role", "erode" and "ride" per box. Its "flush" names
    the faces (e.g. ("+x",)) that abut a neighbour box: their edges stay unbevelled, so a
    floor split into two boxes still reads as one surface."""
    bm = bmesh.new()
    bw = bm.edges.layers.float.new("bevel_weight_edge")
    flush_edges = set()
    records = []
    for b in boxes:
        c, s, mi = b[:3]
        opts = b[3] if len(b) > 3 else {}
        vs = [bm.verts.new(p) for p in _corners(c, s, origin)]
        for side, f in _FACES.items():
            face = bm.faces.new([vs[i] for i in f])
            face.material_index = mi
            if side in opts.get("flush", ()):
                flush_edges.update(face.edges)
        rec = {"role": opts.get("role", role), "center": list(c), "size": list(s)}
        e = opts.get("erode", erode)
        if e is not None:
            rec["erode"] = list(e)
        if not opts.get("ride", ride):   # rideable is the default and records nothing
            rec["ride"] = False
        records.append(rec)
    for e in bm.edges:
        e[bw] = 0.0 if e in flush_edges else 1.0
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    for m in mats:
        me.materials.append(m)
    ob = bpy.data.objects.new(name, me)
    ob.location = origin
    coll(collection).objects.link(ob)
    if role == "none":
        ob["wid_role"] = "none"
    elif any(r["role"] for r in records):
        ob["wid_boxes"] = json.dumps(records)
        ob["wid_origin"] = list(origin)
    if bevel:
        mod = ob.modifiers.new("Bevel", "BEVEL")
        mod.width = bevel * place_scale()
        mod.segments = 2
        # every edge weighs 1 but the flush ones, so a weight limit bevels boxes as an angle one does
        mod.limit_method = "WEIGHT" if flush_edges else "ANGLE"
        mod.harden_normals = True
    return ob


def explicit_colliders(ob, boxes, role):
    """Give a PLAY mesh that is no axis-aligned box (a door ajar at 45 degrees) hand-laid
    collider boxes, boxes = [(center, size)] in world coords. The mesh stays visual; the
    exporter checks each box lies inside the mesh's world bounds instead of matching an
    island, and such boxes may never erode."""
    ob["wid_boxes"] = json.dumps([{"role": role, "center": list(c), "size": list(s)} for c, s in boxes])
    ob["wid_explicit"] = 1
    return ob


def box(name, center, size, mat, collection, bevel=0.0, role=None, erode=None, ride=True):
    """One box with its origin at its centre, so rotations turn it in place."""
    return boxes_object(name, [(center, size, 0)], [mat], collection, bevel, role, erode, origin=center,
                        ride=ride)


def text(name, body, loc, rot, size, mat, collection, align="CENTER", extrude=0.0):
    cu = bpy.data.curves.new(name, "FONT")
    cu.body = body
    cu.size = size
    cu.align_x = align
    cu.align_y = "CENTER"
    cu.extrude = extrude
    cu.materials.append(mat)
    ob = bpy.data.objects.new(name, cu)
    ob.location = loc
    ob.rotation_euler = rot
    coll(collection).objects.link(ob)
    return ob


def area_lamp(name, loc, size, energy, color=(1, 1, 1), panel=None, rng=None, keep=False):
    """A ceiling lamp: area light plus an optional emissive panel that dies with it. energy is at
    school scale (x the place's scale squared); size is the lamp's own, in the room's metres."""
    energy = energy * place_scale() ** 2
    li = bpy.data.lights.new(name, "AREA")
    li.shape = "RECTANGLE"
    li.size, li.size_y = size
    li.energy = energy
    li.color = color
    ob = bpy.data.objects.new(name, li)
    ob.location = loc
    coll("LIGHT").objects.link(ob)
    roll = 1.0 if keep else (rng.random() if rng else 1.0)
    ob["light_r"] = roll
    ob["energy0"] = energy
    ob["dominant"] = keep  # kept area lamps are the place's dominant light
    if panel is not None:
        panel["light_r"] = roll
        panel["dominant"] = keep
    return ob


def point_lamp(name, loc, energy, color, radius=0.1, keep=True, rng=None):
    """A bulb: energy and radius at school scale (x the place's scale squared, and x it)."""
    energy = energy * place_scale() ** 2
    li = bpy.data.lights.new(name, "POINT")
    li.energy = energy
    li.color = color
    li.shadow_soft_size = radius * place_scale()
    ob = bpy.data.objects.new(name, li)
    ob.location = loc
    coll("LIGHT").objects.link(ob)
    ob["light_r"] = 1.0 if keep else rng.random()
    ob["energy0"] = energy
    return ob


def camera(name, loc, yaw_deg, pitch_deg=0.0):
    """Rider's-eye camera: Godot's vertical 90 degree FOV (player.tscn), eye at 1.6 m."""
    cam = bpy.data.cameras.new(name)
    cam.sensor_fit = "VERTICAL"
    cam.sensor_height = 24.0
    cam.lens = 12.0  # (24/2) / tan(45 deg): 90 degrees vertical
    cam.clip_start = 0.05
    cam.clip_end = 500 * place_scale()   # the rider's near clip stays; the far one spans the room
    ob = bpy.data.objects.new(name, cam)
    ob.location = loc
    # yaw 0 looks down -y (the course direction); positive yaw turns toward +x
    ob.rotation_euler = (math.radians(90 + pitch_deg), 0, math.radians(180 + yaw_deg))
    coll("CAM").objects.link(ob)
    return ob


# ---------------------------------------------------------------- loops

def eroded_box(center, size, erode, scale):
    """erosion_logic.gd, mirrored: eroded_size lerps one axis toward min by the world scale (a
    min at or above the size means no erosion), and anchored_origin holds the pinned edge."""
    if not erode:
        return list(center), list(size)
    axis, mn, anchor = erode
    base = size[axis]
    new = base if mn >= base else base + (mn - base) * min(max(scale, 0.0), 1.0)
    c, s = list(center), list(size)
    s[axis] = new
    c[axis] = center[axis] + anchor * (base - new) * 0.5
    return c, s


def _erode(ob, scale):
    recs = json.loads(ob["wid_boxes"])
    if not any(r.get("erode") for r in recs):
        return
    origin = ob["wid_origin"]
    verts = ob.data.vertices
    for i, r in enumerate(recs):
        if r.get("erode"):
            c, s = eroded_box(r["center"], r["size"], r["erode"], scale)
            for k, p in enumerate(_corners(c, s, origin)):
                verts[8 * i + k].co = p
    ob.data.update()


def apply_loop(n):
    """Put the place in its loop-n state (0..5): the fade, and the erosion Godot plays."""
    sc = bpy.context.scene
    world_scale = min(max(n / PLATEAU_LOOP, 0.0), 1.0)
    for ob in bpy.data.objects:
        if "wid_boxes" in ob and not ob.get("wid_explicit"):
            _erode(ob, world_scale)
    sc["wid_loop"] = n
    sc["wid_desat"] = DESAT[n]
    sc["wid_mem_desat"] = MEM_DESAT[n]
    S = place_scale()
    sc["wid_edge"] = fade_lengths()["edge_m"][n]   # metres the void bites in from the core's ends
    sc["wid_holes"] = HOLES[n]
    haze = sc.get("wid_haze", 1.0)  # places that never call set_haze keep the tables as tuned
    sc.world.node_tree.nodes["Fog"].inputs["Density"].default_value = SCATTER[n] * haze / S
    sc.world.node_tree.nodes["Absorb"].inputs["Density"].default_value = ABSORB[n] * haze / S
    sc.view_settings.exposure = sc["wid_exposure0"] + EXPOSURE_LIFT[n]
    for ob in bpy.data.objects:
        if "gone_at" in ob:
            ob.hide_render = n >= ob["gone_at"]
        if "light_r" in ob:
            dead = ob["light_r"] < DEAD[n]
            gain = DOMINANT_GAIN[n] if ob.get("dominant") else 1.0
            if ob.type == "LIGHT":
                ob.hide_render = dead
                ob.data.energy = ob["energy0"] * (1 - LAMP_DIM * DESAT[n]) * gain
            else:
                ob["dead"] = 1.0 if dead else 0.0
                ob["gain"] = gain - 1.0
    for m in bpy.data.materials:
        if "wid_emission0" in m:
            g = next(nd for nd in m.node_tree.nodes if nd.type == "GROUP")
            g.inputs["Emission"].default_value = m["wid_emission0"] * (1 - DEAD[n])
    # custom props feed shaders through Attribute nodes; tag for a fresh depsgraph
    for ob in bpy.data.objects:
        ob.update_tag()


def render(path, cam_name, n):
    apply_loop(n)
    sc = bpy.context.scene
    sc.camera = bpy.data.objects[cam_name]
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
