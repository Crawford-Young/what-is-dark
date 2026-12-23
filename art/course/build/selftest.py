"""Self-test for the course pipeline: box records, Blender-side erosion, export validation, frame.

Run headless (export_all.sh runs it first, and fails on it):
    blender -b --factory-startup --python-exit-code 1 --python art/course/build/selftest.py
Builds throwaway scenes in memory. What it saves and exports goes to a temporary directory, removed
again: nothing lands in the repo.
"""
import json
import math
import os
import re
import shutil
import struct
import tempfile

import bmesh
import bpy
from mathutils import Matrix, Quaternion, Vector

BUILD = os.path.dirname(os.path.abspath(__file__))
exec(open(os.path.join(BUILD, "wid_common.py")).read(), globals())
exec(open(os.path.join(BUILD, "export.py")).read(), globals())

FAILS = []


def check(cond, what):
    if not cond:
        FAILS.append(what)


def near(a, b, eps=1e-6):
    return all(abs(x - y) <= eps for x, y in zip(a, b)) and len(a) == len(b)


def errors_of(objs):
    return validate_play(objs, ROLES_TEST, "floor")


ROLES_TEST = {"floor", "ride_wall", "prop", "marker_floor"}
reset_scene("SelfTest")
mat = material("T", (0.5, 0.5, 0.5))

# ---- records: world-frame loop-0 centre/size, one per box, role and erode carried
slab = boxes_object("Slab", [((3.0, -5.0, 8.8), (6.0, 10.0, 0.4), 0),
                             ((-3.0, -5.0, 8.8), (6.0, 10.0, 0.4), 0, {"role": "marker_floor", "erode": None})],
                    [mat], "PLAY", role="floor", erode=(0, 2.0, 1))
recs = json.loads(slab["wid_boxes"])
check(len(recs) == 2, "two records for two boxes")
check(recs[0]["role"] == "floor" and recs[0]["erode"] == [0, 2.0, 1], "object-level role/erode on box 0")
check(recs[1]["role"] == "marker_floor" and recs[1].get("erode") is None, "per-box override on box 1")
check(near(recs[0]["center"], (3.0, -5.0, 8.8)) and near(recs[0]["size"], (6.0, 10.0, 0.4)), "box 0 record")
single = box("Single", (0.0, -20.0, 5.0), (1.0, 2.0, 3.0), mat, "PLAY", role="prop")
check(near(json.loads(single["wid_boxes"])[0]["center"], (0.0, -20.0, 5.0)), "box() records the world centre")
check(tuple(single.location) == (0.0, -20.0, 5.0), "box() keeps its origin at its centre")

# ---- apply_loop: loop 0 is the shipped geometry exactly; plateau = min, high edge pinned
v0 = [tuple(v.co) for v in slab.data.vertices]
apply_loop(5)
xs = [slab.data.vertices[i].co.x for i in range(8)]
check(abs(min(xs) - 4.0) < 1e-5 and abs(max(xs) - 6.0) < 1e-5, f"plateau box 0 spans x 4..6, got {min(xs)}..{max(xs)}")
xs1 = [slab.data.vertices[i].co.x for i in range(8, 16)]
check(abs(min(xs1) + 6.0) < 1e-6 and abs(max(xs1)) < 1e-6, "un-eroded box 1 untouched at plateau")
apply_loop(2)
xs = [slab.data.vertices[i].co.x for i in range(8)]
check(abs(min(xs) - 1.6) < 1e-5, f"loop 2 shrinks 6 -> 4.4 (low edge 1.6), got {min(xs)}")
apply_loop(0)
check([tuple(v.co) for v in slab.data.vertices] == v0, "loop 0 restores the shipped vertices bit for bit")

# ---- validation
bpy.context.view_layer.update()
check(errors_of([slab, single]) == [], f"valid objects pass: {errors_of([slab, single])}")
untagged = boxes_object("Untagged", [((0, 0, 0), (1, 1, 1), 0)], [mat], "PLAY")
check(any("Untagged" in e and "no wid_boxes" in e for e in errors_of([untagged])), "untagged PLAY mesh fails")
ghost = boxes_object("Ghost", [((0, 0, 0), (1, 1, 1), 0)], [mat], "PLAY", role="none")
check(errors_of([ghost]) == [], "role none is visual-only and passes")
moved = box("Moved", (0, 0, 0), (1, 1, 1), mat, "PLAY", role="prop")
moved.location = (0.5, 0, 0)
bpy.context.view_layer.update()
check(any("Moved_0" in e and "mesh island" in e for e in errors_of([moved])), "record off its island fails")
odd = box("Odd", (0, 0, 0), (1, 1, 1), mat, "PLAY", role="bench")
check(any("unknown role" in e for e in errors_of([odd])), "unknown role fails")
wall = box("Wall", (0, 0, 0), (1, 1, 1), mat, "PLAY", role="ride_wall", erode=(0, 0.5, 0))
check(any("may erode" in e for e in errors_of([wall])), "erode on a ride wall fails")
up = box("Up", (0, 0, 0), (1, 1, 1), mat, "PLAY", role="floor", erode=(2, 0.5, 0))
check(any("axis" in e for e in errors_of([up])), "erode on the vertical axis fails")
pin = box("Pin", (0, 0, 0), (1, 1, 1), mat, "PLAY", role="floor", erode=(0, 0.5, 2))
check(any("Pin_0" in e and "anchor 2" in e for e in errors_of([pin])), "an erode anchor off -1/0/+1 fails")
sign = text("Sign", "x", (0, 0, 0), (0, 0, 0), 1.0, mat, "PLAY")
check(any("Sign" in e and "FONT" in e for e in errors_of([sign])), "a non-mesh object in PLAY fails")
rot = box("Rot", (0, 0, 0), (1, 1, 1), mat, "PLAY", role="prop")
rot.rotation_euler = (0, 0, 0.5)
bpy.context.view_layer.update()
check(any("Rot" in e for e in errors_of([rot])), "a rotated box is not an axis-aligned box and fails")
extra = box("Extra", (0, 0, 0), (1, 1, 1), mat, "PLAY", role="prop")
extra["wid_boxes"] = "[]"
check(any("Extra" in e and "island" in e for e in errors_of([extra])), "an island with no record fails")

arr = box("Arr", (0, 0, 0), (1, 1, 1), mat, "PLAY", role="prop")
arr.modifiers.new("Array", "ARRAY")
check(any("Arr" in e and "modifier" in e for e in errors_of([arr])), "a non-Bevel modifier on a PLAY box fails")
bev = box("Bev", (0, 0, 0), (1, 1, 1), mat, "PLAY", 0.05, role="prop")
check(errors_of([bev]) == [], "a Bevel modifier is allowed")
open_ = box("Open", (0, 0, 0), (1, 1, 1), mat, "PLAY", role="prop")
bm_ = bmesh.new()
bm_.from_mesh(open_.data)
bm_.faces.ensure_lookup_table()
bmesh.ops.delete(bm_, geom=[bm_.faces[0]], context="FACES_ONLY")
bm_.to_mesh(open_.data)
bm_.free()
check(any("Open_0" in e and "not an axis-aligned box" in e for e in errors_of([open_])), "a box missing a face fails")

# Godot culls back faces: a face turned inward would leave its collider standing where nothing is drawn
def turned(name, **kwargs):
    """A box whose faces from `which` on look inward."""
    which = kwargs.pop("which", 0)
    ob = boxes_object(name, [((0, 0, 0), (1, 1, 1), 0), ((3, 0, 0), (1, 1, 1), 0)], [mat], "PLAY", role="prop")
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bm.faces.ensure_lookup_table()
    bmesh.ops.reverse_faces(bm, faces=bm.faces[6 + which:12])   # the second box's
    bm.to_mesh(ob.data)
    bm.free()
    return ob


for which, what in ((0, "a box turned inside out"), (5, "a box with one face turned inward")):
    got = errors_of([turned("Turned", which=which)])
    check(len(got) == 1 and "_1" in got[0] and "inward" in got[0], f"{what} fails, naming it alone, got {got}")
mirror = box("Mirror", (2, 0, 0), (1, 1, 1), mat, "PLAY", role="prop")
mirror.scale = (-1, 1, 1)   # Godot turns the culling round with the object, so it still faces outward
bpy.context.view_layer.update()
check(errors_of([mirror]) == [], f"a mirrored box still faces outward, got {errors_of([mirror])}")

# explicit colliders: records that approximate a non-box mesh, checked against its bounds instead
leaf = boxes_object("Leaf", [((0, 0, 0), (2.0, 0.2, 2.0), 0)], [mat], "PLAY")
leaf.rotation_euler = (0, 0, 0.6)
bpy.context.view_layer.update()
explicit_colliders(leaf, [((-0.4, -0.25, 0.0), (0.8, 0.7, 2.0)), ((0.4, 0.25, 0.0), (0.8, 0.7, 2.0))], "prop")
check(errors_of([leaf]) == [], f"explicit colliders inside their mesh pass: {errors_of([leaf])}")
stray = boxes_object("Stray", [((0, 0, 0), (2.0, 0.2, 2.0), 0)], [mat], "PLAY")
explicit_colliders(stray, [((3.0, 0.0, 0.0), (0.5, 0.5, 0.5))], "prop")
check(any("Stray_0" in e and "outside" in e for e in errors_of([stray])), "an explicit collider off its mesh fails")
melt = boxes_object("Melt", [((0, 0, 0), (2.0, 0.2, 2.0), 0)], [mat], "PLAY")
explicit_colliders(melt, [((0.0, 0.0, 0.0), (0.5, 0.2, 0.5))], "floor")
recs_ = json.loads(melt["wid_boxes"])
recs_[0]["erode"] = [0, 0.1, 0]
melt["wid_boxes"] = json.dumps(recs_)
check(any("Melt_0" in e and "explicit" in e for e in errors_of([melt])), "an explicit collider may not erode")

# a marker stands on its slab: a point floating more than 0.1 m above it is not on it
slab_recs = [("S_0", {"role": "marker_floor", "center": [0, 0, -0.2], "size": [4, 4, 0.4]})]
check(_box_under((0, 0, 0.05), slab_recs, {"marker_floor"}, 0.1) is not None, "a point on the slab finds it")
check(_box_under((0, 0, 0.5), slab_recs, {"marker_floor"}, 0.1) is None, "a point 0.5 m up does not")

# ---- frame and progress
check(to_godot((1.0, 2.0, 9.5), 9.0) == [-1.0, 0.5, 2.0], "Godot frame = (-bx, bz - top, by)")
check(size_to_godot((1.0, 2.0, 3.0)) == [1.0, 3.0, 2.0], "size swaps y and z")
check(erode_to_godot([0, 5.85, 1]) == {"axis": 0, "min": 5.85, "anchor": -1}, "x erode anchor negates")
check(erode_to_godot([1, 2.0, -1]) == {"axis": 2, "min": 2.0, "anchor": -1}, "y erode maps to z, anchor kept")
line = [(0, 0, 0), (0, -10, 0), (5, -10, 0)]
check(abs(polyline_offset(line, (5, -10, 0)) - 15.0) < 1e-9, "progress at the end = arc length")
check(abs(polyline_offset(line, (1, -4, 0)) - 4.0) < 1e-9, "progress projects onto the nearest segment")

def section(name, fn):
    """Run one block of checks; an exception in it is a failure of that block, not a crash."""
    try:
        fn()
    except Exception as exc:  # noqa: BLE001 - the self-test reports, it never stops halfway
        FAILS.append(f"{name}: raised {exc!r}")


# ---- no_ride lips (#26): ride=False on a box (or per box) is recorded; rideable boxes say nothing
def _ride_records():
    lip = box("Lip", (0.0, -30.0, 0.0), (2.0, 2.0, 0.4), mat, "PLAY", role="floor", ride=False)
    check(json.loads(lip["wid_boxes"])[0].get("ride") is False, "box(ride=False) records ride: false")
    two = boxes_object("Two", [((0, -40, 0), (1, 1, 1), 0), ((3, -40, 0), (1, 1, 1), 0, {"ride": False})],
                       [mat], "PLAY", role="floor")
    recs2 = json.loads(two["wid_boxes"])
    check("ride" not in recs2[0], "a rideable box records no ride key (the school's records stay as they were)")
    check(recs2[1].get("ride") is False, "a per-box ride=False override is recorded")
    bpy.context.view_layer.update()
    check(errors_of([lip, two]) == [], f"lip boxes validate: {errors_of([lip, two])}")
    bad = box("BadRide", (0, -50, 0), (1, 1, 1), mat, "PLAY", role="ride_wall", ride=False)
    bpy.context.view_layer.update()
    check(any("BadRide_0" in e and "ride" in e for e in errors_of([bad])), "a ride_wall tagged ride=False fails")
    odd_ = box("OddRide", (0, -60, 0), (1, 1, 1), mat, "PLAY", role="floor")
    odd_["wid_boxes"] = json.dumps([dict(json.loads(odd_["wid_boxes"])[0], ride="no")])
    check(any("OddRide_0" in e and "ride" in e for e in errors_of([odd_])), "a non-bool ride fails")
    rec = sidecar_box("Lip_0", json.loads(lip["wid_boxes"])[0], False, 0.0)
    check(rec.get("ride") is False, "the sidecar box carries ride: false")
    check("ride" not in sidecar_box("Two_0", recs2[0], False, 0.0), "a rideable sidecar box has no ride key")


section("ride", _ride_records)


# ---- fall_y (#26, user ruling "6 m below line"): the lowest ridden top - FALL_DEPTH, Godot frame
def _fall_y():
    check(FALL_DEPTH == 6.0, "the fall depth is 6 m")
    recs_ = [("F_0", {"role": "floor", "center": [0, 0, 8.8], "size": [4, 4, 0.4]}),       # top 9
             ("M_0", {"role": "marker_floor", "center": [0, 9, 4.8], "size": [4, 4, 0.4]}),  # top 5
             ("P_0", {"role": "prop", "center": [0, 9, 0.5], "size": [1, 1, 1]}),            # top 1
             ("W_0", {"role": "ride_wall", "center": [0, 9, -2.0], "size": [1, 1, 1]})]      # top -1.5
    check(derive_fall_y(recs_, 9.0) == -10.0, f"lowest ridden top 5 - 9 - 6 = -10, got {derive_fall_y(recs_, 9.0)}")
    try:
        derive_fall_y([recs_[2], recs_[3]], 9.0)
        check(False, "no ridden box is an export error")
    except ExportError:
        pass


section("fall_y", _fall_y)


# ---- scale (#26): at the default scale every literal is today's; at S = 100 each scales
def _approx(a, b):
    return abs(a - b) <= 1e-6 * max(1.0, abs(b))   # Blender stores these as float32


def _scale(s, sc_):
    cam = camera(f"Cam{s}", (0, 0, 0), 0.0)
    check(_approx(cam.data.clip_end, 500 * s), f"S={s}: clip_end {cam.data.clip_end}")
    check(_approx(cam.data.clip_start, 0.05), f"S={s}: clip_start stays rider-relative")
    lamp = area_lamp(f"Area{s}", (0, 0, 0), (1.0, 1.0), 2.0)
    check(_approx(lamp.data.energy, 2.0 * s * s), f"S={s}: area energy x S^2, got {lamp.data.energy}")
    pt = point_lamp(f"Pt{s}", (0, 0, 0), 3.0, (1, 1, 1), radius=0.1)
    check(_approx(pt.data.energy, 3.0 * s * s), f"S={s}: point energy x S^2, got {pt.data.energy}")
    check(_approx(pt.data.shadow_soft_size, 0.1 * s), f"S={s}: point radius x S")
    bev = box(f"Bev{s}", (0, -70, 0), (1, 1, 1), material(f"B{s}", (0.5, 0.5, 0.5)), "DRESS", 0.01)
    check(_approx(bev.modifiers["Bevel"].width, 0.01 * s), f"S={s}: bevel {bev.modifiers['Bevel'].width}")
    m = material(f"Tex{s}", (0.5, 0.5, 0.5))
    v = world_tex_coord(m.node_tree.nodes, m.node_tree.links, 2.0)
    check(all(_approx(x, 2.0 / s) for x in v.node.inputs["Scale"].default_value), f"S={s}: texture scale")
    check(doors(10.0, 5.0 / s) == (2, 5.0), f"S={s}: door pitch x S, got {doors(10.0, 5.0 / s)}")
    noise = sorted(n.inputs["Scale"].default_value for n in bpy.data.node_groups["WID_Fade"].nodes
                   if n.type == "TEX_NOISE")
    check([round(x * s, 6) for x in noise] == [0.45, 0.55], f"S={s}: fade noise scales {noise}")
    apply_loop(3)
    nodes = sc_.world.node_tree.nodes
    check(_approx(nodes["Absorb"].inputs["Density"].default_value, ABSORB[3] / s), f"S={s}: absorb per metre / S")
    check(_approx(nodes["Fog"].inputs["Density"].default_value, SCATTER[3] / s), f"S={s}: scatter per metre / S")
    check(_approx(sc_["wid_edge"], EDGE[3] * s), f"S={s}: void bite x S")
    apply_loop(0)


section("scale 1", lambda: (_scale(1, bpy.context.scene),
                            check("wid_scale" not in bpy.context.scene, "scale 1 writes no wid_scale prop")))
section("scale 100", lambda: (_scale(100, reset_scene("SelfTestS", scale=100)),
                              check(bpy.context.scene["wid_scale"] == 100.0, "S=100 is a scene prop")))
section("scale reset", lambda: check("wid_scale" not in reset_scene("SelfTestBack"),
                                     "a later reset at scale 1 drops the prop"))


# ---- sidecar v2 materials (#24): pattern tags, material() records, build_sidecar v2
def same(a, b):
    """Equal JSON values, numbers to float32 precision (node sockets store floats): six digits of b,
    so a small number is held as tightly as a large one."""
    if isinstance(b, dict):
        return isinstance(a, dict) and set(a) == set(b) and all(same(a[k], b[k]) for k in b)
    if isinstance(b, (list, tuple)):
        return isinstance(a, (list, tuple)) and len(a) == len(b) and all(map(same, a, b))
    if isinstance(b, bool) or b is None or isinstance(b, str):
        return type(a) is type(b) and a == b
    return type(a) in (int, float) and abs(a - b) <= 1e-6 * max(abs(b), 1e-3)


def rec_of(m):
    return json.loads(m["wid_material"]) if "wid_material" in m else None


def part(rec, key):
    return (rec or {}).get(key)


def tag_of(cb):
    """The callback's wid_pattern as JSON, without `noise` (checked on the record, against the node)."""
    tag = getattr(cb, "wid_pattern", None)
    if tag is None:
        return None
    return {k: v for k, v in json.loads(json.dumps(tag)).items() if k != "noise"}


def node_noise(m, scale):
    for n in m.node_tree.nodes:
        if n.bl_idname == "ShaderNodeTexNoise" and abs(n.inputs["Scale"].default_value - scale) < 1e-6:
            return {k: n.inputs[k.title()].default_value
                    for k in ("scale", "detail", "roughness", "lacunarity", "distortion")}
    return "no noise node at scale %s" % scale


def node_input(m, idname, socket):
    return next(n for n in m.node_tree.nodes if n.bl_idname == idname).inputs[socket].default_value


def source(name):
    with open(os.path.join(BUILD, name), encoding="utf-8") as f:
        return f.read()


def between(src, start, end):
    return src[src.index(start):src.index(end)]


# the look kitchen's own materials section (helpers, M, MAGNET_M), without building the kitchen
reset_scene("SelfTestMaterials")
kitchen_src = source("kitchen_look.py")
kit = dict(globals())
exec(next(ln for ln in kitchen_src.splitlines() if ln.startswith("AMBER = ")), kit)
exec(between(kitchen_src, "# " + "-" * 64 + " materials", "# " + "-" * 64 + " local geometry helpers"), kit)

# the look kitchen's base units: no two faces of one run lie on one plane facing the same way (they
# flicker in Godot). A stand-in for the room: the counter's own constants and one 24 m run.
exec(between(kitchen_src, "WT = ", "SINK_RUNS = "), kit)
exec(between(kitchen_src, "def base_units(", "for i, (ya, yb) in enumerate(SINK_RUNS)"), kit)


def flush_pairs(ob):
    """Same-facing face pairs of `ob`'s axis-aligned boxes that share a plane and overlap on it."""
    faces = []
    for p in ob.data.polygons:
        axis = max(range(3), key=lambda i: abs(p.normal[i]))
        vs = [ob.data.vertices[i].co for i in p.vertices]
        lo, hi = ([f(v[i] for v in vs) for i in range(3)] for f in (min, max))
        faces.append((axis, p.normal[axis] > 0, lo, hi))
    return sum(1 for i, (ax, up, lo, hi) in enumerate(faces) for ax2, up2, lo2, hi2 in faces[i + 1:]
               if (ax, up) == (ax2, up2) and abs(lo[ax] - lo2[ax]) < 1e-3
               and all(min(hi[k], hi2[k]) - max(lo[k], lo2[k]) > 1e-3 for k in range(3) if k != ax))


units = kit["base_units"]("SelfTestBase", 1, 8.0, -16.0)
check(flush_pairs(units) == 0, f"base_units: {flush_pairs(units)} same-facing coincident face pairs in one run")

# every helper tags what it returns with the builder's literals (distinct args: nothing hardcoded)
C1, C2, C3 = (0.11, 0.12, 0.13), (0.21, 0.22, 0.23), (0.31, 0.32, 0.33)
t_col, t_height = kit["tiles"]("XZ", 2.0, C1, C2, C3, mortar=0.05)
tags = {
    "tiles": (t_col, {"kind": "tiles", "plane": ["X", "Z"], "size_m": 2.0, "mortar_m": 0.1,
                      "mortar_smooth": 0.1, "color_a": C1, "color_b": C2, "grout": C3}),
    "speckle": (kit["speckle"](C1, C2, scale=7.0), {"kind": "speckle", "threshold": 0.36, "base": C1, "fleck": C2}),
    "mottled": (kit["mottled"](C1, C2, scale=0.5), {"kind": "mottled", "base": C1, "dark": C2}),
    "checker": (kit["checker"](2.5, C1, C2), {"kind": "checker", "size_m": 2.5, "color_a": C1, "color_b": C2}),
    "stripes": (kit["stripes"](C1, C2, "Y", period=3.0, width=0.4),
                {"kind": "stripes", "axis": "Y", "period_m": 3.0, "width_m": 0.4, "base": C1, "stripe": C2}),
    "pan_base": (kit["pan_base"], {"kind": "pan_base", "rings_scale": 4.0, "rings_distortion": 0.4,
                                   "heat_from": 0.35, "heat_to": 0.95, "steel_a": (0.66, 0.66, 0.64),
                                   "steel_b": (0.52, 0.52, 0.50), "scorch": (0.40, 0.25, 0.12)}),
    "wiped": (kit["wiped"], {"kind": "wiped", "stretch": [0.35, 0.12, 1.0], "from": [0.35, 0.7],
                             "to": [0.03, 0.22]}),
}
for kind, (cb, want) in tags.items():
    check(same(tag_of(cb), want), f"{kind}: wid_pattern tag, got {tag_of(cb)}")


def built(kind, cb):
    """The literals on the nodes the callback builds, keyed like its tag (noise and mortar smooth aside:
    material() reads those off the node)."""
    mat_ = bpy.data.materials.new("Built_" + kind)
    mat_.use_nodes = True
    nt = mat_.node_tree
    cb(nt.nodes, nt.links)

    def node(idname):
        return next(n for n in nt.nodes if n.bl_idname == idname)

    def val(n, socket):
        v = n.inputs[socket].default_value
        return v if isinstance(v, float) else list(v)

    def rgb(n, socket):
        return val(n, socket)[:3]

    def mix_ab(linked_a=False):
        for n in nt.nodes:
            if n.bl_idname == "ShaderNodeMix":
                a, b = [s for s in n.inputs if s.type == "RGBA"]
                if a.is_linked == linked_a:
                    return [list(s.default_value)[:3] for s in (a, b)]

    def axis(socket):
        return socket.links[0].from_socket.name

    if kind in ("speckle", "mottled"):
        got = val(node("ShaderNodeMapping"), "Scale")
        check(same(got, [1.0, 1.0, 1.0]), f"{kind}: the noise samples world metres, got scale {got}")
    if kind == "tiles":
        br, uv = node("ShaderNodeTexBrick"), node("ShaderNodeCombineXYZ")
        scale = val(br, "Scale")
        check(same([val(br, "Brick Width"), val(br, "Row Height")], [1.0, 1.0]), "tiles: the brick is square")
        check(br.offset == 0.0, f"tiles: rows line up, got offset {br.offset}")
        return {"plane": [axis(uv.inputs[0]), axis(uv.inputs[1])], "size_m": 1 / scale,
                "mortar_m": val(br, "Mortar Size") / scale, "color_a": rgb(br, "Color1"),
                "color_b": rgb(br, "Color2"), "grout": rgb(br, "Mortar")}
    if kind == "speckle":
        ramp = node("ShaderNodeValToRGB").color_ramp
        check(ramp.interpolation == "CONSTANT", f"speckle: flecks have hard edges, got {ramp.interpolation}")
        fleck, base_ = ramp.elements
        return {"threshold": base_.position, "base": list(base_.color)[:3], "fleck": list(fleck.color)[:3]}
    if kind == "mottled":
        return dict(zip(("base", "dark"), mix_ab()))
    if kind == "checker":
        ch = node("ShaderNodeTexChecker")
        return {"size_m": 1 / (val(node("ShaderNodeMapping"), "Scale")[0] * val(ch, "Scale")),
                "color_a": rgb(ch, "Color1"), "color_b": rgb(ch, "Color2")}
    if kind == "stripes":
        maths = {n.operation: n for n in nt.nodes if n.bl_idname == "ShaderNodeMath"}
        return dict(zip(("base", "stripe"), mix_ab()), axis=axis(maths["PINGPONG"].inputs[0]),
                    period_m=2 * maths["PINGPONG"].inputs[1].default_value,
                    width_m=maths["LESS_THAN"].inputs[1].default_value)
    mr = node("ShaderNodeMapRange")
    span = [val(mr, "From Min"), val(mr, "From Max")]
    if kind == "wiped":
        return {"stretch": val(node("ShaderNodeMapping"), "Scale"), "from": span,
                "to": [val(mr, "To Min"), val(mr, "To Max")]}
    wv = node("ShaderNodeTexWave")
    bell = next(n for n in nt.nodes if n.bl_idname == "ShaderNodeMath" and n.operation == "PINGPONG")
    # no key in the record says these: course_pattern.gdshader's pan_base hardcodes them for the kind
    got = [wv.wave_type, wv.rings_direction, wv.wave_profile, val(mr, "To Min"), val(mr, "To Max"),
           bell.inputs[1].default_value]
    check(got == ["RINGS", "X", "SIN", 0.0, 1.0, 0.5], f"pan_base: the shader's rings, heat ramp and bell, got {got}")
    return dict(zip(("steel_a", "steel_b"), mix_ab()), scorch=mix_ab(linked_a=True)[1],
                rings_scale=val(wv, "Scale"), rings_distortion=val(wv, "Distortion"),
                heat_from=span[0], heat_to=span[1])


for kind, (cb, _) in tags.items():
    nodes = built(kind, cb)
    said = {k: v for k, v in (tag_of(cb) or {}).items() if k not in ("kind", "mortar_smooth")}
    check(same(nodes, said), f"{kind}: nodes {nodes} differ from the wid_pattern tag {said}")

# the tiles' height is 1 - the brick's mortar mask: the grout sits low
h_mat = bpy.data.materials.new("Built_height")
h_mat.use_nodes = True
inv = t_height(h_mat.node_tree.nodes, h_mat.node_tree.links).node
got = [inv.type, getattr(inv, "operation", None), inv.inputs[0].default_value,
       [(k.from_node.type, k.from_socket.identifier) for k in inv.inputs[1].links]]
check(got == ["MATH", "SUBTRACT", 1.0, [("TEX_BRICK", "Fac")]], f"tiles: height is 1 - brick Fac, got {got}")

# material() stores the complete record
RECORD_KEYS = {"pattern", "roughness", "roughness_pattern", "bump", "metallic", "coat", "coat_roughness",
               "transmission", "emission", "emission_color", "memory", "practical", "detail"}
flat = material("P_plain", (0.1, 0.2, 0.3), rough=0.25, metal=0.6, coat=0.4, transmission=0.7)
r = rec_of(flat)
want = {"pattern": {"kind": "plain", "color": [0.1, 0.2, 0.3]}, "roughness": 0.25, "roughness_pattern": None,
        "bump": None, "metallic": 0.6, "coat": 0.4,
        "coat_roughness": flat.node_tree.nodes["Principled BSDF"].inputs["Coat Roughness"].default_value,
        "transmission": 0.7, "emission": 0.0, "emission_color": [0.1, 0.2, 0.3], "memory": False,
        "practical": False, "detail": None}
check(same(r, want), f"material() with no texture records a complete plain record, got {r}")
on_node = [node_input(flat, "ShaderNodeBsdfPrincipled", k) for k in
           ("Roughness", "Metallic", "Transmission Weight", "Coat Weight")]
check(same(on_node, [0.25, 0.6, 0.7, 0.4]), f"rough, metal, transmission, coat reach the Principled, got {on_node}")


def fade_in(m):
    """What material() feeds the WID_Fade group: colour, emission, memory."""
    return [list(node_input(m, "ShaderNodeGroup", "Color"))] + [
        node_input(m, "ShaderNodeGroup", k) for k in ("Emission", "Memory")]


check(same(fade_in(flat), [[0.1, 0.2, 0.3, 1.0], 0.0, 0.0]), f"a flat colour reaches the fade, got {fade_in(flat)}")


def smoother(N, L):
    out = t_col(N, L)
    next(n for n in N if n.bl_idname == "ShaderNodeTexBrick").inputs["Mortar Smooth"].default_value = 0.3
    return out


smoother.wid_pattern = t_col.wid_pattern


def retuned(cb, idname, values):
    """cb, with sockets moved off their defaults on the first such node: the record must follow the node."""
    def tex(N, L):
        out = cb(N, L)
        node = next(n for n in N if n.bl_idname == idname)
        for k, v in values.items():
            node.inputs[k].default_value = v
        return out
    tex.wid_pattern = cb.wid_pattern
    return tex


r = rec_of(material("P_retuned", C1, base_tex=retuned(t_col, "ShaderNodeBsdfPrincipled", {"Coat Roughness": 0.11}),
                    bump=retuned(t_height, "ShaderNodeBump", {"Strength": 0.4, "Distance": 0.02})))
got = [part(r, "coat_roughness"), part(r, "bump")]
check(same(got, [0.11, {"strength": 0.4, "distance_m": 0.02}]),
      f"coat_roughness and bump are read off their nodes, got {got}")
want = {"Scale": 3.0, "Detail": 5.0, "Roughness": 0.6, "Lacunarity": 2.7, "Distortion": 1.5}
r = rec_of(material("P_noise", C1, base_tex=retuned(tags["speckle"][0], "ShaderNodeTexNoise", want)))
got = part(part(r, "pattern"), "noise")
check(same(got, {k.lower(): v for k, v in want.items()}), f"every noise value is read off the node, got {got}")
got = part(part(rec_of(material("P_smooth", C1, base_tex=smoother)), "pattern"), "mortar_smooth")
check(same(got, 0.3), f"mortar_smooth is read off the node, not the tag's default, got {got}")
glow = material("P_glow", C1, emission=3.0, emit_color=C2, memory=True, practical=True)
check(same(fade_in(glow)[1:], [3.0, 1.0]), f"emission and memory reach the fade, got {fade_in(glow)}")
for m, want in ((glow, C2), (material("P_self_lit", C1, emission=2.0), C1)):
    got = list(node_input(m, "ShaderNodeBsdfPrincipled", "Emission Color"))
    check(same(got, [*want, 1.0]), f"{m.name}: emit_color, else the base colour, reaches the Principled, got {got}")
r = rec_of(glow)
check([part(r, k) for k in ("emission", "emission_color", "memory", "practical")] == [3.0, list(C2), True, True],
      f"emission, emit_color, memory and practical are recorded, got {r}")
r = rec_of(material("P_dark_emitter", C1, emit_color=C2))
check(same(part(r, "emission_color"), C2), f"emission_color = emit_color even at emission 0, got {r}")

for kind, scale in (("speckle", 7.0), ("mottled", 0.5), ("pan_base", 3.0)):
    cb, tag = tags[kind]
    m = material("P_" + kind, C3, base_tex=cb)
    want = dict(tag, noise=node_noise(m, scale))
    got = part(rec_of(m), "pattern")
    check(same(got, json.loads(json.dumps(want))), f"{kind}: recorded pattern with the node's noise, got {got}")
for kind in ("checker", "stripes"):
    got = part(rec_of(material("P_" + kind, C3, base_tex=tags[kind][0])), "pattern")
    check(same(got, json.loads(json.dumps(tags[kind][1]))), f"{kind}: recorded pattern, got {got}")
m = material("P_wiped", C3, rough_tex=kit["wiped"])
got = part(rec_of(m), "roughness_pattern")
check(same(got, dict(tags["wiped"][1], noise=node_noise(m, 2.0))),
      f"wiped: recorded roughness pattern with the node's noise, got {got}")
m = material("P_tiles", C3, base_tex=t_col, bump=t_height)
r = rec_of(m)
want = dict(tags["tiles"][1], mortar_smooth=node_input(m, "ShaderNodeTexBrick", "Mortar Smooth"))
check(same(part(r, "pattern"), json.loads(json.dumps(want))), f"tiles: recorded pattern, got {r}")
want = {"strength": node_input(m, "ShaderNodeBump", "Strength"),
        "distance_m": node_input(m, "ShaderNodeBump", "Distance")}
check(same(part(r, "bump"), want), f"tiles: recorded bump from the Bump node, got {part(r, 'bump')}")


def bare_tex(N, L):
    return N.new("ShaderNodeTexNoise").outputs["Fac"]


# what the schema cannot say leaves no record (export then fails; the school must still build)
for what, kwargs in (("untagged base_tex", {"base_tex": bare_tex}), ("untagged rough_tex", {"rough_tex": bare_tex}),
                     ("untagged bump over tiles", {"base_tex": t_col, "bump": bare_tex}),
                     ("bump on a plain colour", {"bump": t_height}),
                     ("bump on speckle", {"base_tex": tags["speckle"][0], "bump": t_height})):
    m = material("N_" + what, C1, **kwargs)
    check("wid_material" not in m, f"{what}: must leave no record, got {rec_of(m)}")

# the look kitchen's real materials: all recorded, and the schema comment's three examples
kit_mats = [m for v in kit["M"].values() for m in (v if isinstance(v, list) else [v])] + kit["MAGNET_M"]
missing = [m.name for m in kit_mats if set(rec_of(m) or {}) != RECORD_KEYS]
check(missing == [], f"kitchen materials without a complete record: {missing}")
wt = kit["M"]["worktop"]
base = {"roughness_pattern": None, "bump": None, "metallic": 0.0, "coat": 0.0, "coat_roughness": 0.03,
        "transmission": 0.0, "emission": 0.0, "memory": False, "practical": False, "detail": None}
examples = {
    "worktop": dict(base, roughness=0.5, coat=0.5, emission_color=[0.6, 0.58, 0.54],
                    pattern={"kind": "speckle", "threshold": 0.36, "noise": node_noise(wt, 9.0),
                             "base": [0.60, 0.58, 0.54], "fleck": [0.36, 0.35, 0.33]},
                    roughness_pattern=dict(tags["wiped"][1], noise=node_noise(wt, 2.0))),
    "tile": dict(base, roughness=0.12, bump={"strength": 0.25,
                       "distance_m": node_input(kit["M"]["tile"], "ShaderNodeBump", "Distance")},
                 emission_color=[0.8, 0.8, 0.77],
                 pattern={"kind": "tiles", "plane": ["Y", "Z"], "size_m": 1.0, "mortar_m": 0.04,
                          "mortar_smooth": 0.1, "color_a": [0.80, 0.80, 0.77], "color_b": [0.78, 0.79, 0.76],
                          "grout": [0.42, 0.41, 0.38]}),
    "bulb": dict(base, roughness=0.5, emission=40.0, emission_color=[1.0, 0.5, 0.15], practical=True,
                 pattern={"kind": "plain", "color": [1.0, 0.8, 0.5]}),
}
for key, want in examples.items():
    got = rec_of(kit["M"][key])
    check(same(got, want), f"kitchen {key}: schema example record, got {got}")

# which place writes v2: the scene prop wid_sidecar (absent = 1)
SETS_V2 = re.compile(r"""^[^#\n]*\[["']wid_sidecar["']\]\s*=\s*2\b""", re.M)   # not a commented-out line
check(SETS_V2.search(kitchen_src) is not None, 'kitchen_look.py sets the scene prop wid_sidecar = 2')
check(SETS_V2.search(source("kitchen.py")) is not None, "kitchen.py sets the scene prop wid_sidecar = 2")
check(SETS_V2.search(source("school.py")) is None, "school.py stays on sidecar v1")


def place_scene(version, scale=1):
    """Floor (two materials), the same with records listed against mesh order, an explicit collider,
    DRESS and MEMORY surfaces (mesh and text), the hand-built Smoke, and record-less bystanders. The core grows with the
    scale, the boxes keep their metres."""
    sc = reset_scene("SelfTestPlace", scale=scale)
    sc["wid_line"] = False
    set_core(-40.0 * scale, 12.0 * scale)
    if "wid_sidecar" in sc:
        del sc["wid_sidecar"]
    if version is not None:
        sc["wid_sidecar"] = version
    m = {n: material(n, C1) for n in ("A", "B", "LeafM", "DressM", "TextM", "MemM", "NoneM")}
    spawn = bpy.data.objects.new("SPAWN", None)
    spawn.location = (0.0, 0.0, 10.0)
    coll("COURSE").objects.link(spawn)
    boxes_object("Floor", [((0, 0, 8.8), (4, 4, 0.4), 1), ((0, -6, 8.8), (4, 4, 0.4), 0)],
                 [m["A"], m["B"]], "PLAY", role="floor")
    swap = boxes_object("Swap", [((8, 0, 8.8), (4, 4, 0.4), 0), ((8, -6, 8.8), (4, 4, 0.4), 1)],
                        [m["A"], m["B"]], "PLAY", role="floor", erode=(0, 2.0, 0))
    swap["wid_boxes"] = json.dumps(json.loads(swap["wid_boxes"])[::-1])
    leaf = boxes_object("Leaf", [((-8, 0, 9), (2, 2, 2), 0)], [m["LeafM"]], "PLAY")
    explicit_colliders(leaf, [((-8, 0, 9), (1, 1, 1))], "prop")
    box("Veil", (0, 0, 20), (1, 1, 1), m["NoneM"], "PLAY", role="none")
    box("Deco", (0, 0, 15), (1, 1, 1), m["DressM"], "DRESS", 0.05)   # bevelled: the glb reads its evaluated copy
    box("Keep", (0, 0, 16), (1, 1, 1), m["MemM"], "MEMORY")
    text("Note", "x", (0, 0, 17), (0, 0, 0), 1.0, m["TextM"], "DRESS")
    smoke = bpy.data.materials.new("Smoke")
    box("Smoke", (0, 0, 22), (2, 2, 2), smoke, "DRESS")
    bpy.data.materials.new("Unused")
    box("Lamp", (0, 0, 30), (1, 1, 1), bpy.data.materials.new("LightM"), "LIGHT")
    for name in ("Floor", "Swap", "Leaf"):   # a rider can use them, so on v2 they must be solid
        bpy.data.objects[name]["solid"] = 1.0
    bpy.context.view_layer.update()
    return m


def sidecar_of():
    """(top, sidecar, None), or (None, None, message) when the export refuses (ExportError); a crash propagates."""
    play = {o.name: o for o in bpy.data.collections["PLAY"].all_objects}
    records = [(f"{o.name}_{i}", r) for o in play.values() if "wid_boxes" in o
               for i, r in enumerate(json.loads(o["wid_boxes"]))]
    try:
        top, side = build_sidecar("selftest", play, records)
        return top, json.loads(json.dumps(side)), None
    except ExportError as exc:
        return None, None, str(exc)
    except Exception as exc:  # noqa: BLE001 - a crash is a failed refusal, and must not hide the rest
        return None, None, f"CRASHED: {type(exc).__name__}"


# v1 (the school): the shape it has today, and no record is required
for version in (None, 1):
    place_scene(version)
    box("Old", (0, 0, 25), (1, 1, 1), bpy.data.materials.new("NoRecord"), "DRESS")
    _, side, err = sidecar_of()
    check(err is None and list(side) == ["version", "place", "frame", "boxes", "path", "spawn", "markers", "fall_y",
                                         "fall_depth"]
          and side["version"] == 1 and all("material" not in b for b in side["boxes"]),
          f"wid_sidecar {version}: v1 shape, got {err or side}")

# v2
mats = place_scene(2)
top, side, err = sidecar_of()
side = side or {}
check(err is None, f"v2 export of a fully recorded place succeeds (Smoke excluded): {err}")
check(side.get("version") == 2, f"wid_sidecar 2 writes version 2, got {side.get('version')}")
frame = side.get("pattern_frame") or {}
check(top is not None and frame == {"origin": to_godot((0, 0, 0), top), "axes": ["-x", "z", "y"]},
      f"pattern_frame at top {top}, got {frame}")
if frame:
    P = (3.0, -7.0, 11.0)
    d = [a - b for a, b in zip(to_godot(P, top), frame["origin"])]
    back = [(-1 if a[0] == "-" else 1) * d["xyz".index(a[-1])] for a in frame["axes"]]
else:
    back = None
check(back is not None and near(back, (3.0, -7.0, 11.0)), f"pattern_frame maps Godot back to Blender, got {back}")
got = {b["name"]: b.get("material", "<absent>") for b in side.get("boxes", [])}
check([got.get("Floor_0"), got.get("Floor_1")] == ["B", "A"], f"box material from its material_index, got {got}")
# Swap's records run against its mesh: Swap_0 is the y=-6 island (slot 1), Swap_1 the y=0 one (slot 0)
check([got.get("Swap_0"), got.get("Swap_1")] == ["B", "A"], f"box material from its own mesh island, got {got}")
check(got.get("Leaf_0", "<absent>") is None, f"an explicit collider has material null, got {got}")
written = side.get("materials") or {}
for name, m in mats.items():
    check(name in written and written[name] == rec_of(m), f"materials holds {name}'s record, got {written.get(name)}")
check("materials" in side and "Smoke" not in written, "materials has no Smoke record")
check(NO_RECORD == ("Smoke",), f"the Smoke alone needs no record, got {NO_RECORD}")
check(list(written) == ["A", "B", "DressM", "LeafM", "MemM", "NoneM", "TextM"],
      f"materials are sorted by name, got {list(written)}")

# an exported surface without a record fails the export, naming material and object
for where in ("PLAY", "DRESS", "MEMORY", "text", "explicit"):
    place_scene(2)
    bad = bpy.data.materials.new("Bad_" + where)
    name = "Culprit_" + where
    if where == "text":
        text(name, "x", (0, 0, 25), (0, 0, 0), 1.0, bad, "DRESS")
    elif where == "explicit":
        ob = boxes_object(name, [((0, 0, 25), (2, 2, 2), 0)], [bad], "PLAY")
        explicit_colliders(ob, [((0, 0, 25), (1, 1, 1))], "prop")
    else:
        box(name, (0, 0, 25), (1, 1, 1), bad, where, role="prop" if where == "PLAY" else None)
    bpy.context.view_layer.update()
    _, _, err = sidecar_of()
    check(err is not None and bad.name in err and name in err,
          f"record-less material on a {where} surface fails naming it and the object, got {err}")


# ---- pattern records at scale S (#24 x #26): the record says what the nodes draw, in room metres
def _pattern_scale(s):
    reset_scene(f"SelfTestPattern{s}", scale=s)

    def pattern(cb):
        m = material("P_scaled", C3, base_tex=cb)
        return m, rec_of(m)["pattern"]

    for cb in (kit["speckle"](C1, C2, 9.0), kit["mottled"](C1, C2, 0.25)):
        m, p = pattern(cb)
        drawn = (node_input(m, "ShaderNodeTexNoise", "Scale")
                 * node_input(m, "ShaderNodeMapping", "Scale")[0])
        check(_approx(p["noise"]["scale"], drawn), f"S={s}: {p['kind']} noise {p['noise']['scale']}, drawn {drawn}")
    m, p = pattern(kit["checker"](3.0, C1, C2))
    drawn = 1.0 / (node_input(m, "ShaderNodeTexChecker", "Scale")
                   * node_input(m, "ShaderNodeMapping", "Scale")[0])
    check(_approx(p["size_m"], drawn) and _approx(drawn, 3.0 * s), f"S={s}: checker {p['size_m']} m, drawn {drawn} m")
    # built on the raw position: their literals are room metres already, whatever the scale
    m, p = pattern(kit["tiles"]("XZ", 2.0, C1, C2, C3)[0])
    check(_approx(p["size_m"], 1.0 / node_input(m, "ShaderNodeTexBrick", "Scale")), f"S={s}: tiles {p['size_m']} m")
    m, p = pattern(kit["stripes"](C1, C2, "Z", period=6.0, width=1.4))
    check(p["period_m"] == 6.0 and p["width_m"] == 1.4, f"S={s}: stripes {p['period_m']} {p['width_m']}")
    m, p = pattern(kit["wiped"])
    check(_approx(p["noise"]["scale"], node_input(m, "ShaderNodeTexNoise", "Scale")), f"S={s}: wiped {p['noise']}")


section("patterns at scale 1", lambda: _pattern_scale(1))
section("patterns at scale 100", lambda: _pattern_scale(100))

# so does a surface with no material at all, and a box wearing two
for what, slots, where in (("no slot", [], "DRESS"), ("an empty slot", [None], "DRESS"),
                           ("no slot", [], "PLAY"), ("an empty slot", [None], "PLAY")):
    place_scene(2)
    boxes_object("Bare", [((0, 0, 25), (1, 1, 1), 0)], slots, where, role="prop" if where == "PLAY" else None)
    _, _, err = sidecar_of()
    check(err is not None and "Bare" in err and "no material" in err, f"a {where} surface with {what} fails, got {err}")
mats = place_scene(2)
two = boxes_object("TwoTone", [((0, 0, 25), (1, 1, 1), 0)], [mats["A"], mats["B"]], "PLAY", role="prop")
two.data.polygons[0].material_index = 1
_, _, err = sidecar_of()
check(err is not None and "TwoTone_0" in err and "single material" in err,
      f"a box with two materials fails, got {err}")


# a place on a racing line: its path, markers and door, and every refusal of a misplaced COURSE point
def line_course(moved_points):
    """place_scene plus two marker_floor slabs, then a plain floor, under a straight LINE; moved_points
    overrides where a COURSE object stands (None: it is missing)."""
    place_scene(None)
    bpy.context.scene["wid_line"] = True
    boxes_object("Pads", [((20, 0, 8.8), (4, 4, 0.4), 0), ((20, -10, 8.8), (4, 4, 0.4), 0),
                          ((20, -20, 8.8), (4, 4, 0.4), 0, {"role": "floor"})],
                 [material("PadM", C1)], "PLAY", role="marker_floor")
    cu = bpy.data.curves.new("LINE", "CURVE")
    cu.dimensions = "3D"
    sp = cu.splines.new("POLY")
    sp.points.add(2)
    for p, c in zip(sp.points, ((20, 0, 9, 1), (20, -10, 9, 1), (20, -30, 9, 1))):
        p.co = c
    points = {"SPAWN": (0, 0, 10), "LINE": (0, 0, 0), "MARKER_0": (20, -1, 9), "MARKER_1": (20.3, -11, 9),
              "DOOR": (20, -25, 9), **moved_points}
    bpy.data.objects.remove(bpy.data.objects["SPAWN"])
    for name, loc in points.items():
        if loc is not None:
            ob = bpy.data.objects.new(name, cu if name == "LINE" else None)
            ob.location = loc
            coll("COURSE").objects.link(ob)
    bpy.context.view_layer.update()
    return sidecar_of()


_, side, err = line_course({})
got = err or [side.get(k) for k in ("path", "markers", "door_progress")]
check(got == [[[-20.0, 0.0, 0.0], [-20.0, 0.0, -10.0], [-20.0, 0.0, -30.0]], [1.0, 11.0], 25.0],
      f"a line course exports its path, markers and door, got {got}")
for moved_points, says in (
        ({"SPAWN": None}, "no SPAWN"), ({"SPAWN": (50, 0, 10)}, "stands over no PLAY box"),
        ({"LINE": None}, "no single-spline LINE"),
        ({"MARKER_1": (20.8, -11, 9)}, "MARKER_1 sits 0.80 m off the LINE"),
        ({"MARKER_1": (20, -20, 9)}, "MARKER_1: its respawn point (20.0, -20.0, 9.0) stands on no marker_floor"),
        ({"MARKER_0": (20, -11, 9), "MARKER_1": (20, -1, 9)}, "MARKER_1 at progress 1.00 does not come after"),
        ({"MARKER_1": (20, -1, 9)}, "MARKER_1 at progress 1.00 does not come after"),
        ({"MARKER_0": None, "MARKER_1": None}, "no MARKER_0"), ({"DOOR": None}, "no DOOR")):
    _, _, err = line_course(moved_points)
    check(err is not None and says in err and "\n" not in err, f"{moved_points} fails with '{says}' alone, got {err}")

for version in (0, 3):
    place_scene(version)
    _, _, err = sidecar_of()
    check(err is not None and "wid_sidecar" in err, f"wid_sidecar {version} is refused, got {err}")

# ---- sidecar v2 lamps, nodes and fade (#24)
def by_name(records):
    return {r["name"]: r for r in records or []}


def fixed_place(scale=1):
    """place_scene without Swap: apply_loop re-erodes it by record order, which its shuffled records break."""
    place_scene(2, scale)
    bpy.data.objects.remove(bpy.data.objects["Swap"])


def nest(ob, parent):
    """Move ob into a new collection inside `parent`, where a builder may group its objects."""
    sub_ = bpy.data.collections.new("Nest" + parent)
    coll(parent).children.link(sub_)
    coll(parent).objects.unlink(ob)
    sub_.objects.link(ob)


# lamps in the Godot frame: top is 9.0 here, so (bx, by, bz) lands on (-bx, bz - 9, by)
fixed_place()
pivot_ = bpy.data.objects.new("LampPivot", None)
pivot_.location = (1.0, 0.0, 0.0)
pivot_.rotation_euler = (math.radians(90), 0, 0)   # its children's z runs along -y, their y along z
coll("LIGHT").objects.link(pivot_)
front = area_lamp("Front", (3.0, -7.0, 12.0), (2.0, 5.0), 900.0, (0.56, 0.77, 1.0), keep=True)
front.rotation_euler = (math.radians(90), 0, 0)
area_lamp("Down", (0.0, 1.0, 20.0), (1.0, 1.5), 50.0).parent = pivot_
area_lamp("Askew", (0.0, 0.0, 9.0), (1.0, 1.0), 50.0).rotation_euler = (math.radians(60), 0, math.radians(30))
ROLL = 0.12345678901234   # apply_loop's strict light_r < dead sees every digit, so none may be rounded off
bulb_ = point_lamp("Bulb", (5.0, -2.0, 10.0), 40.0, (1.0, 0.5, 0.15), radius=0.6)
bulb_["light_r"] = ROLL
nest(bulb_, "LIGHT")
apply_loop(5)   # it dims, hides and brightens the live lamps; the sidecar still ships loop 0's
bpy.context.view_layer.update()
_, side, err = sidecar_of()
side = side or {}
check(err is None, f"a place with area and point lamps exports, got {err}")
want = [
    {"name": "Askew", "kind": "area", "position": [0.0, 0.0, 0.0], "energy0_w": 50.0, "color": [1.0, 1.0, 1.0],
     "light_r": 1.0, "dominant": False, "size_m": [1.0, 1.0], "direction": [0.433013, -0.5, 0.75],
     "up": [0.25, 0.866025, 0.433013]},
    {"name": "Bulb", "kind": "point", "position": [-5.0, 1.0, -2.0], "energy0_w": 40.0, "color": [1.0, 0.5, 0.15],
     "light_r": ROLL, "dominant": False, "radius_m": 0.6},
    {"name": "Down", "kind": "area", "position": [-1.0, -8.0, -20.0], "energy0_w": 50.0, "color": [1.0, 1.0, 1.0],
     "light_r": 1.0, "dominant": False, "size_m": [1.0, 1.5], "direction": [0.0, 0.0, 1.0], "up": [0.0, 1.0, 0.0]},
    {"name": "Front", "kind": "area", "position": [-3.0, 3.0, -7.0], "energy0_w": 900.0, "color": [0.56, 0.77, 1.0],
     "light_r": 1.0, "dominant": True, "size_m": [2.0, 5.0], "direction": [0.0, 0.0, 1.0], "up": [0.0, 1.0, 0.0]},
]
check(same(side.get("lights"), want), f"lights in the Godot frame at loop-0 energy, got {side.get('lights')}")
got = by_name(side.get("lights")).get("Bulb", {}).get("light_r")
check(got == ROLL, f"a lamp's light_r is exported unrounded, got {got}")


def lamp_error(change):
    """The export's refusal of a place whose one lamp `change` spoiled."""
    place_scene(2)
    lamp = area_lamp("BadLamp", (0, 0, 20), (1, 1), 10.0)
    change(lamp)
    bpy.context.view_layer.update()
    return sidecar_of()[2]


def drop(key):
    return lambda ob: ob.__delitem__(key)


def put(key, value):
    return lambda ob: ob.__setitem__(key, value)


def put_nodes(key, value):
    return lambda ob: setattr(ob.data.node_tree.nodes["Emission"].inputs[key], "default_value", value)


def mute_glow(ob):
    ob.data.node_tree.nodes["Emission"].mute = True


def nowhere(ob):
    """Light-link the lamp to an empty collection: it lights nothing else."""
    ob.light_linking.receiver_collection = bpy.data.collections.new("Linked")


def rehome(where):
    """Take the lamp out of LIGHT, into another collection (None: the scene's own root)."""
    def change(ob):
        coll("LIGHT").objects.unlink(ob)
        (coll(where) if where else bpy.context.scene.collection).objects.link(ob)
    return change


def light_layer():
    """LIGHT as the view layer sees it: excluded, a holdout and indirect-only are set here."""
    return bpy.context.view_layer.layer_collection.children["LIGHT"]


def nest_light(_ob):
    """Hang LIGHT under a collection of its own, as a tidied-up outliner would."""
    root, rig = bpy.context.scene.collection, bpy.data.collections.new("Rig")
    root.children.link(rig)
    rig.children.link(coll("LIGHT"))
    root.children.unlink(coll("LIGHT"))


def hung(change):
    """Parent the lamp to a mesh of nothing, then change that."""
    def hang(ob):
        ob.parent = bpy.data.objects.new("Bracket", bpy.data.meshes.new("Bracket"))
        coll("LIGHT").objects.link(ob.parent)
        change(ob.parent)
    return hang


for what, change, says in (
        ("a lamp hidden by hand", lambda ob: setattr(ob, "hide_render", True), "hide_render"),
        ("a lamp with a gone_at", put("gone_at", 3), "gone_at"),
        ("a hidden LIGHT", lambda ob: setattr(coll("LIGHT"), "hide_render", True), "hide_render"),
        ("an excluded LIGHT", lambda ob: setattr(light_layer(), "exclude", True), "exclude"),
        ("a holdout LIGHT", lambda ob: setattr(light_layer(), "holdout", True), "holdout"),
        ("an indirect LIGHT", lambda ob: setattr(light_layer(), "indirect_only", True), "indirect_only"),
        ("an energy driver", lambda ob: ob.data.driver_add("energy"), "animat"),
        ("an energy key", lambda ob: ob.data.keyframe_insert("energy", frame=1), "animat"),
        ("a colour key", lambda ob: ob.data.keyframe_insert("color", frame=1), "animat"),
        ("a location key", lambda ob: ob.keyframe_insert("location", frame=1), "animat"),
        ("an animated parent", hung(lambda up: up.keyframe_insert("location", frame=1)), "animat"),
        ("a constraint", lambda ob: ob.constraints.new("TRACK_TO"), "constraint"),
        ("a constrained parent", hung(lambda up: up.constraints.new("TRACK_TO")), "constraint"),
        ("an instancing parent", hung(lambda up: setattr(up, "instance_type", "VERTS")), "instance"),
        ("a colour of 1.5", lambda ob: setattr(ob.data, "color", (1.5, 1.0, 1.0)), "color"),
        ("a sun", lambda ob: setattr(ob, "data", bpy.data.lights.new("S", "SUN")), "SUN"),
        ("a spot", lambda ob: setattr(ob, "data", bpy.data.lights.new("S", "SPOT")), "SPOT"),
        ("a disk area lamp", lambda ob: setattr(ob.data, "shape", "DISK"), "DISK"),
        ("a scaled lamp", lambda ob: setattr(ob, "scale", (2.0, 1.0, 1.0)), "scale"),
        ("no light_r", drop("light_r"), "light_r"), ("no energy0", drop("energy0"), "energy0"),
        ("light_r 1.5", put("light_r", 1.5), "light_r"), ("light_r -0.1", put("light_r", -0.1), "light_r"),
        ("light_r nan", put("light_r", math.nan), "light_r"),
        ("energy0 nan", put("energy0", math.nan), "energy0"), ("energy0 inf", put("energy0", math.inf), "energy0"),
        ("energy0 -5", put("energy0", -5.0), "energy0"), ("energy0 text", put("energy0", "5"), "energy0"),
        ("a lamp's own node strength", put_nodes("Strength", 2.0), "nodes"),
        ("a lamp's own node colour", put_nodes("Color", (1.0, 0.0, 0.0, 1.0)), "nodes"),
        ("a muted lamp node", mute_glow, "nodes"),
        ("a lamp node wired to nothing", lambda ob: ob.data.node_tree.links.clear(), "nodes"),
        ("a lamp lit for EEVEE alone", lambda ob: setattr(ob.data.node_tree.nodes["Light Output"], "target", "EEVEE"),
         "nodes"),
        ("a portal", lambda ob: setattr(ob.data.cycles, "is_portal", True), "is_portal"),
        ("a lamp hidden from reflections", lambda ob: setattr(ob, "visible_glossy", False), "visible_glossy"),
        ("a lamp hidden from surfaces", lambda ob: setattr(ob, "visible_diffuse", False), "visible_diffuse"),
        ("a lamp hidden from glass", lambda ob: setattr(ob, "visible_transmission", False), "visible_transmission"),
        ("a lamp hidden from haze", lambda ob: setattr(ob, "visible_volume_scatter", False), "visible_volume_scatter"),
        ("a light-linked lamp", nowhere, "light linking"),
        ("dominant text", put("dominant", "false"), "dominant"), ("dominant 0.5", put("dominant", 0.5), "dominant"),
        ("a lamp of no width", lambda ob: setattr(ob.data, "size", 0.0), "size"),
        ("a lamp of no height", lambda ob: setattr(ob.data, "size_y", 0.0), "size"),
        ("a lamp also in DRESS", lambda ob: coll("DRESS").objects.link(ob), "LIGHT collection alone"),
        ("an extra lamp node", lambda ob: ob.data.node_tree.nodes.new("ShaderNodeBlackbody"), "nodes"),
        ("a lamp in DRESS", rehome("DRESS"), "LIGHT collection"),
        ("a LIGHT inside another collection", nest_light, "top level"),
        ("a lamp at the scene root", rehome(None), "LIGHT collection")):
    err = lamp_error(change)
    check(err is not None and "BadLamp" in err and says in err, f"{what} fails naming it and {says}, got {err}")

# apply_loop hides a dead lamp itself: at the plateau the scene still exports, and a hand on it still shows
place_scene(2)
dies, lives = (area_lamp(n, (0, 0, 20), (1, 1), 10.0) for n in ("Dies", "Lives"))
dies["light_r"], lives["light_r"] = 0.0, 1.0
bpy.data.objects.remove(bpy.data.objects["Swap"])   # it erodes, and an eroded mesh exports at loop 0 only
apply_loop(PLATEAU_LOOP)
bpy.context.view_layer.update()
check(dies.hide_render and sidecar_of()[2] is None, f"a lamp dead at the plateau exports, got {sidecar_of()[2]}")
lives.hide_render = True
err = sidecar_of()[2]
check("Lives: hide_render" in (err or "") and "Dies" not in err, f"only the hand-hidden lamp fails, got {err}")
# the ends of what is legal: a dead lamp may burn 0 W, and energy0 0 is a number, not a missing one
place_scene(2)
area_lamp("Off", (0, 0, 20), (1, 1), 0.0)
_, side, err = sidecar_of()
check(((side or {}).get("lights") or [{}])[0].get("energy0_w") == 0.0, f"a lamp of 0 W exports, got {err}")
# Godot's import turns "." into "_": two names it would make one fail here, not in the game
place_scene(2)
for name in ("Twin.b", "Twin_b"):
    area_lamp(name, (0, 0, 20), (1, 1), 10.0)
_, _, err = sidecar_of()
check(err is not None and "Twin.b" in err and "Twin_b" in err, f"two lamps that import alike fail, got {err}")

# a lamp setting the schema has no key for fails the export by name, instead of vanishing from it
for key, bad in (("spread", 0.5), ("exposure", 2.0), ("use_temperature", True), ("normalize", False),
                 ("use_shadow", False), ("diffuse_factor", 0.5), ("specular_factor", 0.5),
                 ("transmission_factor", 0.5), ("volume_factor", 0.5), ("use_custom_distance", True)):
    err = lamp_error(lambda ob: setattr(ob.data, key, bad))
    check(err is not None and "BadLamp" in err and key in err, f"a lamp's {key} {bad} fails the export, got {err}")
place_scene(2)
point_lamp("BadBulb", (0, 0, 20), 10.0, (1, 1, 1)).data.use_soft_falloff = False
_, _, err = sidecar_of()
check(err is not None and "BadBulb" in err and "use_soft_falloff" in err, f"a hard falloff fails, got {err}")

# one node record per exported object, whatever its type: the fade's per-object props
place_scene(2)
deco, keep_, veil = (bpy.data.objects[n] for n in ("Deco", "Keep", "Veil"))
deco["gone_at"] = 4
bpy.data.objects["Note"].parent = deco   # gone_at hides one object: the child says nothing of it
bpy.data.objects["Smoke"]["gone_at"] = 0
nest(bpy.data.objects["Note"], "DRESS")
keep_["solid"] = 1.0
keep_["light_r"] = ROLL
veil["light_r"] = 1.0
veil["dominant"] = True
hinge = bpy.data.objects.new("Hinge", None)
coll("DRESS").objects.link(hinge)
bpy.context.view_layer.update()
top, side, err = sidecar_of()
side = side or {}
nodes = by_name(side.get("nodes"))
NODE_NAMES = ["Deco", "Floor", "Hinge", "Keep", "Leaf", "Note", "Smoke", "Swap", "Veil"]
check([r["name"] for r in side.get("nodes", [])] == NODE_NAMES,
      f"a node record per exported object, and none for LIGHT or COURSE, got {err or sorted(nodes)}")
blank = {"gone_at": None, "solid": False, "light_r": None, "dominant": False}
for name, change in (("Floor", {"solid": True}), ("Hinge", {}), ("Note", {}), ("Deco", {"gone_at": 4}),
                     ("Smoke", {"gone_at": 0}), ("Keep", {"solid": True, "light_r": ROLL}),
                     ("Veil", {"light_r": 1.0, "dominant": True})):
    want = dict(blank, name=name, **change)
    check(nodes.get(name) == want, f"{name}'s node record, light_r unrounded, got {nodes.get(name)}")

place_scene(2)
bpy.data.objects["Deco"]["gone_at"] = PLATEAU_LOOP
bpy.data.objects["Keep"]["solid"] = 0
bpy.data.objects["Veil"]["solid"] = True
bpy.data.objects["Veil"]["dominant"] = 1.0
_, side, err = sidecar_of()
nodes = by_name((side or {}).get("nodes") or [])
got = [nodes.get("Deco", {}).get("gone_at"), nodes.get("Keep", {}).get("solid"), nodes.get("Veil", {}).get("solid"),
       nodes.get("Veil", {}).get("dominant")]
check(got == [PLATEAU_LOOP, False, True, True], f"the last loop and 0 / 1 / true flags export, got {err or got}")

place_scene(2)
for name in ("Twin.b", "Twin_b"):
    coll("DRESS").objects.link(bpy.data.objects.new(name, None))
_, _, err = sidecar_of()
check(err is not None and "Twin.b" in err and "Twin_b" in err, f"two nodes that import alike fail, got {err}")

for key, bad in (("solid", 0.5), ("solid", "no"), ("solid", math.nan), ("solid", 2), ("dominant", "false"),
                 ("dominant", math.nan), ("gone_at", 2.5), ("gone_at", -1), ("gone_at", PLATEAU_LOOP + 1), ("gone_at", True),
                 ("gone_at", "4"), ("light_r", 1.5), ("light_r", "x")):
    place_scene(2)
    bpy.data.objects["Deco"][key] = bad
    _, _, err = sidecar_of()
    check(err is not None and "Deco" in err and key in err, f"{key} {bad!r} fails naming the object, got {err}")

# the fade: every number _fade_group and apply_loop use, typed here from their pre-#24 literals
place_scene(2)
_, side, err = sidecar_of()
WANT_FADE = {
    "desat": [0.0, 0.20, 0.45, 0.65, 0.80, 0.90], "mem_desat": [0.0, 0.0, 0.0, 0.15, 0.30, 0.35],
    "edge_m": [0.0, 1.0, 3.0, 6.0, 10.0, 15.0], "dead": [0.0, 1 / 6, 1 / 3, 0.5, 0.8, 0.9],
    "holes": [0.0, 0.0, 0.30, 0.37, 0.42, 0.46], "dominant_gain": [1.0, 1.1, 1.3, 1.7, 2.2, 2.8],
    "exposure_lift": [0.0, 0.05, 0.15, 0.3, 0.45, 0.6], "exposure0": -0.6, "core_y_m": [-40.0, 12.0],
    "lamp_dim": 0.3, "value_dim": 0.35, "emission_dim": 0.4,
    "edge_noise": {"scale": 0.45, "detail": 6.0, "roughness": 0.65, "lacunarity": 2.0, "distortion": 0.0},
    "edge_noise_depth_m": 4.0, "edge_slope": 3.0, "edge_dark_m": 4.0, "edge_dark": 0.85,
    "hole_noise": {"scale": 0.55, "detail": 8.0, "roughness": 0.6, "lacunarity": 2.0, "distortion": 0.0},
    "hole_slope": 25.0, "rim_slope": 6.0, "rim_floor": 0.25,
}
fade = (side or {}).get("fade")
check(same(fade, WANT_FADE), f"the fade record, got {err or fade}")
# the same at 100 times the school (#26): room metres x 100, per metre / 100, ratios and stops as they were
FADE_AT_100 = {
    "edge_m": [0.0, 100.0, 300.0, 600.0, 1000.0, 1500.0], "core_y_m": [-4000.0, 1200.0],
    "edge_noise": dict(WANT_FADE["edge_noise"], scale=0.0045), "hole_noise": dict(WANT_FADE["hole_noise"], scale=0.0055),
    "edge_noise_depth_m": 400.0, "edge_slope": 0.03, "edge_dark_m": 400.0,
}
place_scene(2, 100)
_, side, err = sidecar_of()
got = (side or {}).get("fade") or {}
for key, want in {**WANT_FADE, **FADE_AT_100}.items():
    check(same(got.get(key), want), f"S=100: the fade's {key} is {want}, got {err or got.get(key)}")
place_scene(2)
check((fade or {}).get("dead") == WANT_FADE["dead"], "dead is exported unrounded: light_r < dead is strict")
bpy.context.scene["wid_exposure0"] = -1.25
got = ((sidecar_of()[1] or {}).get("fade") or {}).get("exposure0")
check(got == -1.25, f"exposure0 is the scene's, got {got}")


# glass: Godot draws it from the record's transmission and roughness, at Blender's default IOR
def glass_error(change, **kwargs):
    """The export's refusal of a place whose Deco wears a material `change` touched."""
    place_scene(2)
    m = material("Pane", C1, **{"transmission": 0.8, "rough": 0.1, **kwargs})
    change(m, m.node_tree.nodes, m.node_tree.links)
    bpy.data.objects["Deco"].data.materials[0] = m
    return sidecar_of()[2]


def pane_dial(name, value):
    return lambda m, N, L: setattr(N["Principled BSDF"].inputs[name], "default_value", value)


def pane_fed(name):
    return lambda m, N, L: L.new(N.new("ShaderNodeValue").outputs[0], N["Principled BSDF"].inputs[name])


def pane_end(name, idname):
    return lambda m, N, L: L.new(N.new(idname).outputs[0], N["Material Output"].inputs[name])


def pane_keyed(m, N, L):
    N["Principled BSDF"].inputs["Transmission Weight"].keyframe_insert("default_value", frame=1)


for what, change, kwargs in (("as material() makes it", lambda m, N, L: None, {}),
                             ("glowing, coated metal", lambda m, N, L: None, {"emission": 2.0, "coat": 0.5, "metal": 0.1}),
                             ("opaque, at another IOR", pane_dial("IOR", 1.33), {"transmission": 0.0})):
    err = glass_error(change, **kwargs)
    check(err is None, f"glass {what} exports, got {err}")
for what, change, says in (
        ("another IOR", pane_dial("IOR", 1.33), "IOR"), ("a thin film", pane_dial("Thin Film Thickness", 300.0), "Thin Film"),
        ("a specular tint", pane_dial("Specular Tint", (1.0, 0.2, 0.2, 1.0)), "Specular Tint"),
        ("less transmission than its record", pane_dial("Transmission Weight", 0.2), "Transmission Weight"),
        ("another roughness than its record", pane_dial("Roughness", 0.6), "Roughness"),
        ("transmission fed by a node", pane_fed("Transmission Weight"), "Transmission Weight"),
        ("an IOR fed by a node", pane_fed("IOR"), "IOR"),
        ("a volume", pane_end("Volume", "ShaderNodeVolumeAbsorption"), "Volume"),
        ("displacement", pane_end("Displacement", "ShaderNodeDisplacement"), "Displacement"),
        ("another surface", pane_end("Surface", "ShaderNodeBsdfGlass"), "Surface"),
        ("a keyframe", pane_keyed, "animated")):
    err = glass_error(change)
    check(err is not None and "Pane" in err and says in err and "CRASHED" not in err,
          f"glass with {what}: refused by its {says}, got {err}")
err = glass_error(pane_dial("Transmission Weight", 0.5), transmission=0.0)
check(err is not None and "Transmission Weight" in err, f"glass the record calls opaque: refused, got {err}")


# the glare: the bloom the scene's compositor puts round what is bright
def glare_of(change=lambda sc, node, tree: None):
    """(the glare block or "none", refusal) of a place whose compositor `change` touched."""
    place_scene(2)
    sc = bpy.context.scene
    tree = sc.compositing_node_group
    change(sc, tree.nodes["Glare"], tree)
    _, side, err = sidecar_of()
    return (side or {}).get("glare", "none"), err


def dial(name, value):
    return lambda sc, node, tree: setattr(node.inputs[name], "default_value", value)


def undo_bloom(sc, node, tree):
    sc.compositing_node_group = None


got, err = glare_of()
check(got == {"threshold": 1.0, "strength": 0.35, "size": 0.6}, f"the builder's bloom, got {err or got}")
for name, key in (("Threshold", "threshold"), ("Strength", "strength"), ("Size", "size")):
    got, err = glare_of(dial(name, 0.25))
    want = {**{"threshold": 1.0, "strength": 0.35, "size": 0.6}, key: 0.25}
    check(got == want, f"the glare's {key} is the node's own, got {err or got}")
for what, change in (("no compositor", undo_bloom),
                     ("compositing switched off", lambda sc, node, tree: setattr(sc.render, "use_compositing", False)),
                     ("a muted glare", lambda sc, node, tree: setattr(node, "mute", True))):
    got, err = glare_of(change)
    check(err is None and got is None, f"{what} draws no glare, and the sidecar says so, got {err or got}")


def animate(sc, node, tree):
    node.inputs["Strength"].keyframe_insert("default_value", frame=1)


def drive(sc, node, tree):
    node.inputs["Strength"].driver_add("default_value")


def tint_after(sc, node, tree):
    extra = tree.nodes.new("CompositorNodeExposure")
    last = tree.nodes["Group Output"]
    tree.links.new(node.outputs["Image"], extra.inputs[0])
    tree.links.new(extra.outputs[0], last.inputs[0])


def glare_alone(sc, node, tree):
    tree.links.new(node.outputs["Glare"], tree.nodes["Group Output"].inputs[0])


def feed_strength(sc, node, tree):
    value = tree.nodes.new("ShaderNodeValue")
    tree.links.new(value.outputs[0], node.inputs["Strength"])


def another_scene(sc, node, tree):
    tree.nodes["Render Layers"].scene = bpy.data.scenes.new("Elsewhere")


def cut_off(sc, node, tree):
    tree.links.remove(node.inputs["Image"].links[0])


def failed(sc, node, tree):
    sc.compositing_node_group = None
    sc["wid_bloom"] = "KeyError('Glare')"


for what, change, says in (
        ("streaks", dial("Type", "Streaks"), "Type"), ("a fast glare", dial("Quality", "Low"), "Quality"),
        ("a tint", dial("Tint", (1.0, 0.5, 0.5, 1.0)), "Tint"), ("saturation", dial("Saturation", 0.5), "Saturation"),
        ("a clamp", dial("Clamp", True), "Clamp"), ("smoothness", dial("Smoothness", 0.5), "Smoothness"),
        ("a keyframe", animate, "animated"), ("a driver", drive, "animated"),
        ("a second effect", tint_after, "nodes"), ("the glare without its picture", glare_alone, "nodes"),
        ("a strength fed by a node", feed_strength, "nodes"), ("another scene's picture", another_scene, "nodes"),
        ("a glare of nothing", cut_off, "nodes"), ("a bloom the builder failed to build", failed, "wid_bloom")):
    got, err = glare_of(change)
    check(err is not None and "glare" in err and says in err and "CRASHED" not in err,
          f"{what}: refused by the glare's {says}, got {err or got}")


# wid_common's name for each number -> its sidecar key and a retuned value. No two values are alike and
# none is the shipped one, so a literal, a stale copy or two swapped names all show.
RETUNED = {
    "DESAT": ("desat", [0.05, 0.15, 0.3, 0.5, 0.6, 0.7]),
    "MEM_DESAT": ("mem_desat", [0.02, 0.04, 0.1, 0.2, 0.25, 0.4]),
    "EDGE": ("edge_m", [0.5, 1.5, 2.5, 4.5, 8.0, 12.0]), "DEAD": ("dead", [0.11, 0.21, 0.36, 0.56, 0.71, 0.96]),
    "HOLES": ("holes", [0.03, 0.12, 0.22, 0.33, 0.44, 0.55]),
    "DOMINANT_GAIN": ("dominant_gain", [1.05, 1.2, 1.4, 1.6, 2.1, 3.1]),
    "EXPOSURE_LIFT": ("exposure_lift", [0.01, 0.08, 0.23, 0.26, 0.51, 0.77]),
    "LAMP_DIM": ("lamp_dim", 0.45), "VALUE_DIM": ("value_dim", 0.65), "EMISSION_DIM": ("emission_dim", 0.8),
    "EDGE_NOISE": ("edge_noise", {"scale": 0.7, "detail": 3.0, "roughness": 0.2, "lacunarity": 2.5, "distortion": 0.9}),
    "EDGE_NOISE_DEPTH": ("edge_noise_depth_m", 3.0), "EDGE_SLOPE": ("edge_slope", 0.4),
    "EDGE_DARK_DEPTH": ("edge_dark_m", 9.0), "EDGE_DARK": ("edge_dark", 0.55),
    "HOLE_NOISE": ("hole_noise", {"scale": 1.7, "detail": 4.0, "roughness": 0.3, "lacunarity": 1.6, "distortion": 0.4}),
    "HOLE_SLOPE": ("hole_slope", 5.0), "RIM_SLOPE": ("rim_slope", 1.9), "RIM_FLOOR": ("rim_floor", 0.35),
}
# the retune at 100 times the school, worked out by hand; what is missing here is the same at any scale
RETUNED_AT_100 = {
    "edge_m": [50.0, 150.0, 250.0, 450.0, 800.0, 1200.0],
    "edge_noise": {"scale": 0.007, "detail": 3.0, "roughness": 0.2, "lacunarity": 2.5, "distortion": 0.9},
    "edge_noise_depth_m": 300.0, "edge_slope": 0.004, "edge_dark_m": 900.0,
    "hole_noise": {"scale": 0.017, "detail": 4.0, "roughness": 0.3, "lacunarity": 1.6, "distortion": 0.4},
}
NOISE_SOCKETS = ("Scale", "Detail", "Roughness", "Lacunarity", "Distortion")


def noise_key(values):
    return tuple(f"{v:.5g}" for v in values)   # digits, not decimals: a scale of 0.0045 keeps its own


def drawn(ob, y, noises, memory, emission):
    """[saturation, value, alpha, darkening, emission] of ob's surface at Blender y: WID_Fade worked out
    node by node, on the props apply_loop left. noises: a Noise Texture's settings -> its value here."""
    nodes = bpy.data.node_groups["WID_Fade"].nodes

    def node(idname):
        return next(n for n in nodes if n.bl_idname == idname)

    def value(socket):
        return out(socket.links[0].from_socket) if socket.is_linked else socket.default_value

    def out(socket):
        n = socket.node
        if n.bl_idname == "NodeGroupInput":
            return {"Memory": memory, "Emission": emission}[socket.name]
        if n.bl_idname == "ShaderNodeAttribute":
            owner = ob if n.attribute_type == "OBJECT" else bpy.context.scene
            return owner.get(n.attribute_name, 0.0)
        if n.bl_idname == "ShaderNodeSeparateXYZ":
            return {"Y": y}[socket.name]
        if n.bl_idname == "ShaderNodeTexNoise":
            return noises.get(noise_key(value(n.inputs[k]) for k in NOISE_SOCKETS), math.nan)
        if n.bl_idname == "ShaderNodeMix":
            share = value(n.inputs[0])
            return value(n.inputs[2]) * (1 - share) + value(n.inputs[3]) * share
        a, b = value(n.inputs[0]), value(n.inputs[1])
        v = {"ADD": lambda: a + b, "SUBTRACT": lambda: a - b, "MULTIPLY": lambda: a * b,
             "DIVIDE": lambda: a / b, "MAXIMUM": lambda: max(a, b)}[n.operation]()
        return unit(v) if n.use_clamp else v

    shown, hue = node("NodeGroupOutput"), node("ShaderNodeHueSaturation")
    return [value(k) for k in (hue.inputs["Saturation"], hue.inputs["Value"], shown.inputs["Alpha"],
                               node("ShaderNodeCombineColor").inputs[0], shown.inputs["Emission"])]


def unit(v):
    return min(max(v, 0.0), 1.0)


def said(f, rec, n, y, edge_noise, hole_noise, memory, emission):
    """The same five from the sidecar alone (its fade and one node record): what each key means."""
    desat = f["mem_desat" if memory else "desat"][n]
    past = max(f["core_y_m"][0] + f["edge_m"][n] - y, y - (f["core_y_m"][1] - f["edge_m"][n]), 0.0)
    bitten = unit((past - edge_noise * f["edge_noise_depth_m"]) * f["edge_slope"])
    over = hole_noise - f["holes"][n]
    rim = f["rim_floor"] + (1 - f["rim_floor"]) * unit(over * f["rim_slope"])
    dark = (1 - f["edge_dark"] * unit(past / f["edge_dark_m"])) * max(rim, memory, rec["solid"])
    dead = rec["light_r"] < f["dead"][n]
    gain = f["dominant_gain"][n] if rec["dominant"] else 1.0
    return [1 - desat, 1 - desat * f["value_dim"] * (not rec["solid"]),
            max((1 - bitten) * max(unit(over * f["hole_slope"]), memory), rec["solid"]), dark,
            (not dead) * emission * (1 - desat * f["emission_dim"]) * gain * dark]


def check_fade(what, scale=1, watts900=900.0, bulb_m=0.1):
    """Build a place on wid_common's current numbers, at `scale`: at every loop, what apply_loop and
    WID_Fade do in Blender is what the sidecar says. watts900 and bulb_m are a 900 W lamp and a 0.1 m
    bulb at that scale. Returns the sidecar's fade."""
    fixed_place(scale)
    sc = bpy.context.scene
    sc["wid_exposure0"] = -1.25
    glow_ = material("Practical", C1, emission=3.0, practical=True)
    for name, props in (("Deco", {"light_r": DEAD[3], "gone_at": 3}),   # a roll on the line outlives that loop
                        ("Keep", {"light_r": 1.0, "dominant": True}), ("Veil", {"light_r": 1.0, "solid": 1.0})):
        for key, v in props.items():
            bpy.data.objects[name][key] = v
    area_lamp("Kept", (0, 0, 20), (1, 1), 900.0, keep=True)
    point_lamp("Bright", (0, 0, 20), 900.0, (1, 1, 1))["light_r"] = 1.0   # outlives every loop, not dominant
    area_lamp("Wide", (0, 0, 20), (1, 1), 900.0, keep=False)["light_r"] = 1.0
    for i, line in enumerate(DEAD):   # a pair around each threshold: on it a lamp lives, just under it dies
        for name, roll in ((f"On{i}", line), (f"Under{i}", max(line - 0.001, 0.0))):
            point_lamp(name, (0, 0, 20), 50.0, (1, 1, 1))["light_r"] = roll
    bpy.context.view_layer.update()
    side, err = sidecar_of()[1:]
    if err is not None:
        check(False, f"{what}: the place exports, got {err}")
        return {}
    f, nodes, lights = side["fade"], by_name(side["nodes"]), by_name(side["lights"])
    # a lamp's object is scaled already, so the record is the object's; an area lamp's size is room metres
    got = {name: [lights[name].get(k) for k in ("energy0_w", "radius_m", "size_m")] for name in ("Kept", "Bright")}
    want = {"Kept": [watts900, None, [1.0, 1.0]], "Bright": [watts900, bulb_m, None]}
    check(same(got, want), f"{what}: [energy0_w, radius_m, size_m] of its lamps are {want}, got {got}")
    rng = random.Random(4)
    for n in range(PLATEAU_LOOP + 1):
        apply_loop(n)
        got = sc.view_settings.exposure
        check(near([got], [f["exposure0"] + f["exposure_lift"][n]]), f"{what}, loop {n}: exposure {got}")
        got = sc["wid_edge"]
        check(same(f["edge_m"][n], got), f"{what}, loop {n}: edge_m {f['edge_m'][n]}, the scene's {got}")
        for rec in side["lights"]:
            ob = bpy.data.objects[rec["name"]]
            watts = rec["energy0_w"] * (1 - f["lamp_dim"] * f["desat"][n]) * (
                f["dominant_gain"][n] if rec["dominant"] else 1.0)
            check(abs(ob.data.energy - watts) <= 1e-6 * watts,
                  f"{what}, loop {n}: {ob.name} at {ob.data.energy} W, not {watts}")
            check(ob.hide_render == (rec["light_r"] < f["dead"][n]),
                  f"{what}, loop {n}: {ob.name} hidden {ob.hide_render}")
        check(bpy.data.objects["Deco"].hide_render == (n >= nodes["Deco"]["gone_at"]), f"{what}, loop {n}: gone_at")
        got = node_input(glow_, "ShaderNodeGroup", "Emission")
        check(near([got], [3.0 * (1 - f["dead"][n])]), f"{what}, loop {n}: a practical glow emits {got}")
        for name in ("Deco", "Keep", "Veil"):
            for i in range(120):
                y = rng.uniform(sc["wid_core_min"] - 6.0 * scale, sc["wid_core_max"] + 6.0 * scale)
                edge_n, hole_n, memory, emission = rng.random(), rng.random(), i % 2, rng.uniform(0.5, 4.0)
                noises = {noise_key(f[k][s.lower()] for s in NOISE_SOCKETS): v
                          for k, v in (("edge_noise", edge_n), ("hole_noise", hole_n))}
                got = drawn(bpy.data.objects[name], y, noises, memory, emission)
                want = said(f, nodes[name], n, y, edge_n, hole_n, memory, emission)
                if not near(got, want, 1e-5):
                    check(False, f"{what}, loop {n}, {name} at y {y:.2f}: WID_Fade gives [saturation, value, alpha,"
                                 f" darkening, emission] {got}, the sidecar {want}")
                    break
    return f


# the sidecar says what Blender does, on the shipped numbers and on a full retune of them, at the school's
# scale and at 100 times it
AT_100 = {"scale": 100, "watts900": 9000000.0, "bulb_m": 10.0}   # watts x 100 squared
check_fade("shipped")
check_fade("shipped, S=100", **AT_100)
shipped = {name: globals().get(name) for name in RETUNED}
check(all(shipped[name] not in (None, v) for name, (_, v) in RETUNED.items()), f"every number moves, from {shipped}")
globals().update({name: v for name, (_, v) in RETUNED.items()})
fade, fade_100 = check_fade("retuned"), check_fade("retuned, S=100", **AT_100)
globals().update(shipped)
for name, (key, v) in RETUNED.items():
    check(fade.get(key) == v, f"{name} retuned to {v} reaches the sidecar's {key}, got {fade.get(key)}")
    v = RETUNED_AT_100.get(key, v)
    check(same(fade_100.get(key), v), f"{name} retuned, S=100: the sidecar's {key} is {v}, got {fade_100.get(key)}")

for what, ends in (("no core", {}), ("half a core", {"wid_core_min": -40.0}),
                   ("a backwards core", {"wid_core_min": 5.0, "wid_core_max": -5.0}),
                   ("a core of no length", {"wid_core_min": 5.0, "wid_core_max": 5.0})):
    place_scene(2)
    sc = bpy.context.scene
    for key in ("wid_core_min", "wid_core_max"):
        del sc[key]
        if key in ends:
            sc[key] = ends[key]
    _, _, err = sidecar_of()
    check(err is not None and "core" in err, f"{what} fails the export, got {err}")
for key, bad in (("wid_core_min", "x"), ("wid_core_max", "x"), ("wid_core_min", math.nan), ("wid_core_max", math.inf),
                 ("wid_exposure0", "x"), ("wid_exposure0", math.nan), ("wid_exposure0", None)):
    place_scene(2)
    del bpy.context.scene[key]
    if bad is not None:
        bpy.context.scene[key] = bad
    _, _, err = sidecar_of()
    check(err is not None and key in err, f"{key} {bad!r} fails the export by name, got {err}")

# the fade opens the sides of what is not solid, so only a prop or a ceiling with ride=False may be; and no box
# at all may lose its object, which would leave an invisible collider
def open_error(role, ride=None, version=2, explicit=False, **props):
    place_scene(version)
    kw = {} if ride is None else {"ride": ride}
    m = material("OpenM", C1)
    if explicit:
        ob = box("Culprit", (0, 0, 25), (1, 1, 1), m, "PLAY")
        explicit_colliders(ob, [((0, 0, 25), (1, 1, 1))], role)
    else:
        ob = box("Culprit", (0, 0, 25), (1, 1, 1), m, "PLAY", role=role, **kw)
    for key, v in props.items():
        ob[key] = v
    bpy.context.view_layer.update()
    return sidecar_of()[2]


GONE = "Culprit_0: its object Culprit has a gone_at"
for role in sorted(ROLES_TEST | {"ceiling"}):
    for ride in ((None,) if role == "ride_wall" else (None, False)):
        free = role in ("prop", "ceiling") and ride is False
        err = open_error(role, ride)
        check((err is None) if free else "Culprit_0: must be solid" in (err or ""), f"{role}, ride {ride}: got {err}")
        for solid in (0.0, 1.0):
            err = open_error(role, ride, solid=solid, gone_at=3)
            check(GONE in (err or ""), f"{role}, ride {ride}, solid {solid}, gone at 3: got {err}")
        check(open_error(role, ride, solid=1.0) is None, f"a solid {role}, ride {ride}, exports")
        check(open_error(role, ride, version=1) is None, f"v1 draws no fade: a non-solid {role} exports")
err = open_error("prop", explicit=True, solid=1.0, gone_at=0)
check(GONE in (err or ""), f"a hand-laid box is a box too, and loop 0 a loop: got {err}")



# glass draws see-through, and nothing a rider can stand on or ride may: any box, whatever its role, is a collider
def boxed_glass(explicit, version=2, transmission=0.01, role="prop"):
    place_scene(version)
    m = material("Pane", C1, transmission=transmission)
    kw = {} if explicit or role == "none" else {"ride": False}
    ob = box("Culprit", (0, 0, 25), (1, 1, 1), m, "PLAY", role=None if explicit else role, **kw)
    if explicit:
        explicit_colliders(ob, [((0, 0, 25), (1, 1, 1))], role)
    ob["solid"] = 1.0
    bpy.context.view_layer.update()
    return sidecar_of()[2]


for explicit in (False, True):
    err = boxed_glass(explicit)
    check("Culprit: wears Pane, which is glass" in (err or ""), f"glass on a box, explicit {explicit}: got {err}")
    check(boxed_glass(explicit, transmission=0.0) is None, f"an opaque box exports, explicit {explicit}")
check(boxed_glass(False, version=1) is None, "v1 carries no materials, so no glass")
check(boxed_glass(False, role="none") is None, "a PLAY mesh with no box is scenery, and may be glass")


# the glb holds what the exporter can select: anything else would lose its mesh and keep its collider
def layer_of(name):
    return bpy.context.view_layer.layer_collection.children[name]


UNSEEN = (("hidden in the viewport", lambda ob, c: ob.hide_set(True)),
          ("unselectable", lambda ob, c: setattr(ob, "hide_select", True)),
          ("disabled in the viewport", lambda ob, c: setattr(ob, "hide_viewport", True)),
          ("in an unselectable collection", lambda ob, c: setattr(coll(c), "hide_select", True)),
          ("in a disabled collection", lambda ob, c: setattr(coll(c), "hide_viewport", True)),
          ("in an excluded collection", lambda ob, c: setattr(layer_of(c), "exclude", True)))
for version in (1, 2):
    for name, home in (("Leaf", "PLAY"), ("Deco", "DRESS")):
        for what, change in UNSEEN:
            place_scene(version)
            change(bpy.data.objects[name], home)
            bpy.context.view_layer.update()
            err = sidecar_of()[2]
            check(f"{name}: " in (err or "") and "left out of the glb" in err, f"v{version}, {name} {what}: got {err}")
            layer_of(home).exclude = False
            coll(home).hide_select = coll(home).hide_viewport = False
place_scene(2)
layer_of("DRESS").hide_viewport = True   # the outliner's eye on a collection: its objects still reach the glb
bpy.context.view_layer.update()
check(sidecar_of()[2] is None, f"a collection closed to the eye alone exports, got {sidecar_of()[2]}")
layer_of("DRESS").hide_viewport = False

# Blender's picture and the glb must show the same objects: one the render leaves out would stand in Godot
def nest(ob, home, key):
    """A collection inside `home` that holds `ob` and has `key` on."""
    inner = bpy.data.collections.new("Inner")
    coll(home).children.link(inner)
    coll(home).objects.unlink(ob)
    inner.objects.link(ob)
    bpy.context.view_layer.update()
    layer = layer_of(home).children["Inner"]
    setattr(inner if key == "hide_render" else layer, key, True)


def instance(ob, kind, shown):
    ob.instance_type, ob.show_instancer_for_render = kind, shown


def host(ob, kind):
    """A parent for `ob` that instances its children by `kind`, and is itself never exported."""
    ob.parent = bpy.data.objects.new("Host", bpy.data.meshes.new("Host"))
    bpy.context.scene.collection.objects.link(ob.parent)
    ob.parent.instance_type = kind


def fresh_coll(name):
    """A new collection at the scene's top level, under exactly that name."""
    if old := bpy.data.collections.get(name):
        bpy.data.collections.remove(old)
    bpy.context.scene.collection.children.link(bpy.data.collections.new(name))
    return coll(name)


def beside(ob, *switches):
    """In a second collection too, one that isn't exported, with `switches` on."""
    side = fresh_coll("Side")
    side.objects.link(ob)
    bpy.context.view_layer.update()
    for switch in switches:
        setattr(side if switch == "hide_render" else layer_of("Side"), switch, True)


def only_hidden(ob, home):
    """Its own collection excluded, and the other one it is in not rendered."""
    beside(ob, "hide_render")
    layer_of(home).exclude = True


def emitter(ob, shown):
    ob.modifiers.new("Dust", "PARTICLE_SYSTEM")
    ob.show_instancer_for_render = shown


def grandchild(ob):
    """Under a parent that instances only its own children, with an EMPTY between."""
    host(ob, "VERTS")
    between = bpy.data.objects.new("Between", None)
    bpy.context.scene.collection.objects.link(between)
    between.parent, ob.parent = ob.parent, between


def wrap(ob):
    """DRESS inside a collection that is a holdout itself: it doesn't reach what is in DRESS."""
    root, outer = bpy.context.scene.collection, fresh_coll("Outer")
    outer.children.link(coll("DRESS"))
    root.children.unlink(coll("DRESS"))
    bpy.context.view_layer.update()
    layer_of("Outer").holdout, layer_of("Outer").children["DRESS"].holdout = True, False


def room(deep):
    """A Room in DRESS: an EMPTY that instances a collection with the mesh Desk, one more room down if deep."""
    held, desk = bpy.data.collections.new("Held"), box("Desk", (0, 0, 30), (1, 1, 1), bpy.data.materials["DressM"], "DRESS")
    coll("DRESS").objects.unlink(desk)
    held.objects.link(desk)
    for name in ("Alcove", "Room") if deep else ("Room",):
        ob = bpy.data.objects.new(name, None)
        ob.instance_type, ob.instance_collection = "COLLECTION", held
        if name == "Room":
            coll("DRESS").objects.link(ob)
        else:
            held = bpy.data.collections.new("Wing")
            held.objects.link(ob)
    return ob, desk


UNDRAWN = {"hide_render": lambda ob, c: setattr(ob, "hide_render", True),
           "is_holdout": lambda ob, c: setattr(ob, "is_holdout", True),
           "is_shadow_catcher": lambda ob, c: setattr(ob, "is_shadow_catcher", True),
           "visible_camera off": lambda ob, c: setattr(ob, "visible_camera", False),
           "show_instancer_for_render off": lambda ob, c: instance(ob, "FACES", False),
           "its parent Host instances it": lambda ob, c: host(ob, "VERTS"),
           "PLAY has hide_render": lambda ob, c: setattr(coll(c), "hide_render", True),
           "PLAY has holdout": lambda ob, c: setattr(layer_of(c), "holdout", True),
           "PLAY has indirect_only": lambda ob, c: setattr(layer_of(c), "indirect_only", True),
           "Inner has hide_render": lambda ob, c: nest(ob, c, "hide_render"),
           "Inner has holdout": lambda ob, c: nest(ob, c, "holdout"),
           "Side has holdout": lambda ob, c: beside(ob, "holdout"),
           "Side has indirect_only": lambda ob, c: beside(ob, "indirect_only"),
           "Side has hide_render": only_hidden}
for version in (1, 2):
    for name, home in (("Leaf", "PLAY"), ("Deco", "DRESS")):
        for what, change in UNDRAWN.items():
            what = what.replace("PLAY", home)
            place_scene(version)
            change(bpy.data.objects[name], home)
            bpy.context.view_layer.update()
            err = sidecar_of()[2]
            check(any(f"{name}: " in e and what in e and "not drawn" in e for e in (err or "").splitlines()),
                  f"v{version}, {name}, {what}: got {err}")
            coll(home).hide_render = layer_of(home).holdout = layer_of(home).indirect_only = False
for loop, gone, hidden, free in ((3, 2, True, True), (2, 2, True, True), (1, 2, True, False),
                                 (None, 2, True, False), (3, 2, False, True), (3, None, True, False)):
    place_scene(2)
    if loop is not None:
        bpy.context.scene["wid_loop"] = loop
    ob = bpy.data.objects["Deco"]
    if gone is not None:
        ob["gone_at"] = gone
    ob.hide_render = hidden   # apply_loop hides what is gone, and Godot does the same from gone_at
    err = sidecar_of()[2]
    check((err is None) if free else "Deco: not drawn" in (err or ""), f"loop {loop}, gone at {gone}, hidden {hidden}: got {err}")

DRAWN = {"in a second collection, not rendered": lambda ob: beside(ob, "hide_render"),
         "in a second collection, a holdout but excluded": lambda ob: beside(ob, "holdout", "exclude"),
         "in a holdout's inner collection": wrap,
         "an instancer that is drawn itself": lambda ob: instance(ob, "FACES", True),
         "an emitter that is drawn itself": lambda ob: emitter(ob, True),
         "no instancer, so its switch says nothing": lambda ob: setattr(ob, "show_instancer_for_render", False),
         "the child of a parent that instances nothing": lambda ob: host(ob, "NONE"),
         "the grandchild of an instancer": grandchild}
for what, change in DRAWN.items():
    place_scene(2)
    change(bpy.data.objects["Deco"])
    bpy.context.view_layer.update()
    check(_undrawn_errors() == [], f"Blender draws it: {what}, got {_undrawn_errors()}")
place_scene(2)
emitter(bpy.data.objects["Deco"], False)
bpy.context.view_layer.update()
check("Deco: not drawn" in "".join(_undrawn_errors()), "an emitter that isn't drawn itself is refused")
place_scene(2)
pivot = bpy.data.objects.new("Pivot", None)   # nothing to draw, so nothing is missing from the picture
coll("DRESS").objects.link(pivot)
pivot.hide_render = True
bpy.context.view_layer.update()
check(sidecar_of()[2] is None, f"a hidden EMPTY that instances nothing exports, got {sidecar_of()[2]}")

# an EMPTY that instances a collection draws it, and the glb holds what is inside, hidden or not
ROOM = {"Room: ": [("hide_render", lambda r, d: setattr(r, "hide_render", True)),
                   ("is_holdout", lambda r, d: setattr(r, "is_holdout", True)),
                   ("visible_camera off", lambda r, d: setattr(r, "visible_camera", False)),
                   ("its parent Host instances it", lambda r, d: host(r, "FACES")),
                   ("Inner has hide_render", lambda r, d: nest(r, "DRESS", "hide_render"))],
        "Room, Desk in it: ": [("hide_render", lambda r, d: setattr(d, "hide_render", True)),
                               ("is_shadow_catcher", lambda r, d: setattr(d, "is_shadow_catcher", True)),
                               ("its collection has hide_render",
                                lambda r, d: setattr(d.users_collection[0], "hide_render", True))],
        None: [("untouched", lambda r, d: None),
               ("no holdout inside a room", lambda r, d: setattr(d, "is_holdout", True)),
               ("a room's own instancer switch", lambda r, d: setattr(r, "show_instancer_for_render", False))]}
for deep in (False, True):
    for says, changes in ROOM.items():
        for what, change in changes:
            place_scene(2)
            change(*room(deep))
            bpy.context.view_layer.update()
            err = "".join(_undrawn_errors())
            check(err == "" if says is None else says in err and what in err, f"room, deep {deep}, {what}: got {err!r}")

# one refusal lists every defect, whichever block it is in
line_course({"DOOR": None})
sc = bpy.context.scene
sc["wid_sidecar"] = 2
box("BareDress", (0, 0, 25), (1, 1, 1), bpy.data.materials.new("Untagged"), "DRESS")
boxes_object("BarePlay", [((0, 0, 25), (1, 1, 1), 0)], [], "PLAY", role="prop")
two = boxes_object("TwoTone", [((0, 0, 25), (1, 1, 1), 0)], [bpy.data.materials[n] for n in "AB"], "PLAY", role="prop")
two.data.polygons[0].material_index = 1
lamp = area_lamp("ThreeWrongs", (0, 0, 20), (1, 1), 10.0)
del lamp["energy0"], lamp["light_r"]
lamp.data.spread = 0.5
rehome(None)(area_lamp("Stray", (0, 0, 20), (1, 1), 10.0))
bpy.data.objects["Deco"]["gone_at"] = 9
del sc["wid_core_max"], sc["wid_exposure0"]
_, _, err = sidecar_of()
missing = [w for w in ("no DOOR", "BareDress", "BarePlay", "TwoTone_0", "ThreeWrongs: no energy0",
                       "ThreeWrongs: light_r", "ThreeWrongs: spread", "Stray", "Deco", "wid_core_max", "wid_exposure0")
           if w not in (err or "")]
check(missing == [], f"every defect is listed; {missing} missing from {err}")

# the glb carries none of the record props: they are Blender-frame, and the sidecar has them
RECORD_PROPS = {"wid_boxes", "wid_origin", "wid_explicit", "wid_sidecar", "wid_material"}


def extras_keys(node):
    if isinstance(node, dict):
        return set(node.get("extras", {})).union(*map(extras_keys, node.values()))
    return set().union(*map(extras_keys, node)) if isinstance(node, list) else set()


def glb_chunks(raw):
    """A glb file's bytes -> (its JSON chunk, its binary chunk)."""
    end = 20 + int.from_bytes(raw[12:16], "little")
    return json.loads(raw[20:end]), raw[end + 8:]


place_scene(2)
top, side, err = sidecar_of()
if top is not None:
    with tempfile.TemporaryDirectory() as tmp:
        export_glb(os.path.join(tmp, "selftest.glb"), top)
        with open(os.path.join(tmp, "selftest.glb"), "rb") as f:
            raw = f.read()
    glb = glb_chunks(raw)[0]
    keys = extras_keys(glb)
    check("wid_memory" in keys, f"the glb writes custom props as extras, got {keys}")
    check(not keys & RECORD_PROPS, f"record props left in the glb: {sorted(keys & RECORD_PROPS)}")
    in_glb = {n["name"] for n in glb["nodes"]} - set(EXPORTED) - {"Scene Collection"}   # collections are nodes too
    check(in_glb == set(by_name(side.get("nodes"))), f"the node records name the glb's own nodes, got {in_glb}")
else:
    check(False, f"glb strip check needs a v2 sidecar: {err}")


# ---- export_main end to end, on a place with no symmetry to hide behind. Every expected number below is
# worked out by hand from the Blender one beside it: Godot = (-bx, bz - 2.5, by), the spawn's slab topping
# out at 2.5. Never compute one with the exporter's own helpers.
def lopsided_place(version=1, scale=1):
    sc = reset_scene("SelfTestLopsided", scale=scale)   # which keeps the scene props of the scenes before it
    sc["wid_line"], sc["wid_sidecar"] = True, version
    set_core(-30.0, 8.0)
    m = material("LopsidedM", C1)
    box("Pad", (2.0, -4.0, 2.25), (3.0, 5.0, 0.5), m, "PLAY", role="marker_floor")
    boxes_object("Ledge", [((-4.0, -9.0, 1.0), (2.0, 6.0, 1.0), 0, {"erode": (0, 0.75, 1)}),
                           ((6.0, -14.0, 0.5), (4.0, 3.0, 2.0), 0, {"erode": (1, 1.25, 1)})],
                 [m], "PLAY", role="floor")
    crate = box("Crate", (-7.0, -2.0, 4.0), (1.0, 3.0, 2.0), m, "PLAY", role="prop")
    crate.rotation_euler = (0, 0, math.pi / 2)   # a quarter turn: 1 x 3 on the mesh, 3 x 1 in the world
    crate["wid_boxes"] = json.dumps([{"role": "prop", "center": [-7.0, -2.0, 4.0], "size": [3.0, 1.0, 2.0]}])
    crate["solid"] = 1.0
    if version == 2:
        bpy.data.objects["Pad"]["solid"] = bpy.data.objects["Ledge"]["solid"] = 1.0
    board = box("Board", (5.0, 3.0, 6.0), (10.0, 5.0, 1.0), m, "DRESS")
    board.rotation_euler = (0, 0, math.atan2(4, 3))   # cos 0.6, sin 0.8
    board["gone_at"], board["light_r"], board["dominant"] = 3, 0.7, True
    panel = area_lamp("Panel", (3.0, -7.0, 9.0), (2.0, 5.0), 50.0, (0.75, 0.5, 0.25), keep=True)
    panel.rotation_euler = (math.pi / 2, 0, math.atan2(4, 3))   # stood up, facing Blender (-0.8, 0.6, 0)
    point_lamp("Bulb", (-6.0, 1.0, 3.0), 10.0, (1.0, 0.5, 0.25), radius=0.15)["light_r"] = 0.4
    cu = bpy.data.curves.new("LINE", "CURVE")
    cu.dimensions = "3D"
    sp = cu.splines.new("POLY")
    sp.points.add(3)
    for p, c in zip(sp.points, ((2, -2, 2.5, 1), (2, -6, 2.5, 1), (-4, -6, 2.5, 1), (-4, -12, 2.5, 1))):
        p.co = c
    for name, loc in (("SPAWN", (1.5, -3.0, 3.5)), ("LINE", (0, 0, 0)), ("MARKER_0", (2.0, -3.0, 2.5)),
                      ("MARKER_1", (2.25, -5.5, 2.5)), ("DOOR", (-4.0, -9.5, 2.5))):
        ob = bpy.data.objects.new(name, cu if name == "LINE" else None)
        ob.location = loc
        coll("COURSE").objects.link(ob)


LOPSIDED_SIDECAR = {
    "version": 1, "place": "09-lopsided", "frame": "godot",
    "boxes": [
        {"name": "Pad_0", "object": "Pad", "role": "marker_floor",
         "center": [-2.0, -0.25, -4.0], "size": [3.0, 0.5, 5.0], "solid": False},
        {"name": "Ledge_0", "object": "Ledge", "role": "floor", "center": [4.0, -1.5, -9.0], "size": [2.0, 1.0, 6.0],
         "solid": False, "erode": {"axis": 0, "min": 0.75, "anchor": -1}},   # x flips, so its anchor does
        {"name": "Ledge_1", "object": "Ledge", "role": "floor", "center": [-6.0, -2.0, -14.0], "size": [4.0, 2.0, 3.0],
         "solid": False, "erode": {"axis": 2, "min": 1.25, "anchor": 1}},    # Blender y is Godot z, unflipped
        {"name": "Crate_0", "object": "Crate", "role": "prop",
         "center": [7.0, 1.5, -2.0], "size": [3.0, 2.0, 1.0], "solid": True}],
    "path": [[-2.0, 0.0, -2.0], [-2.0, 0.0, -6.0], [4.0, 0.0, -6.0], [4.0, 0.0, -12.0]],
    "spawn": [-1.5, 1.0, -3.0],
    "markers": [1.0, 3.5],     # y -2 to -3, y -2 to -5.5
    "door_progress": 13.5,     # legs of 4 and 6, then y -6 to -9.5
    "fall_y": -7.0,            # the Ledge's top 1.5, less 2.5, less 6
    "fall_depth": 6.0}
# the same place as a v2 at twice the school's scale. Its boxes, line, core and lamp sizes are room metres and
# keep them; a lamp's watts go x 4 and its bulb x 2; the fade's lengths x 2, its rates per metre / 2
LOPSIDED_V2 = {
    "version": 2,
    "boxes": [dict(b, material="LopsidedM", solid=True) for b in LOPSIDED_SIDECAR["boxes"]],
    "pattern_frame": {"origin": [0.0, -2.5, 0.0], "axes": ["-x", "z", "y"]},
    "materials": {"LopsidedM": {   # material()'s defaults on C1
        "pattern": {"kind": "plain", "color": [0.11, 0.12, 0.13]}, "roughness": 0.5, "roughness_pattern": None,
        "bump": None, "metallic": 0.0, "coat": 0.0, "coat_roughness": 0.03, "transmission": 0.0, "emission": 0.0,
        "emission_color": [0.11, 0.12, 0.13], "memory": False, "practical": False, "detail": None}},
    "lights": [
        {"name": "Bulb", "kind": "point", "position": [6.0, 0.5, 1.0], "energy0_w": 40.0, "color": [1.0, 0.5, 0.25],
         "light_r": 0.4, "dominant": False, "radius_m": 0.3},
        {"name": "Panel", "kind": "area", "position": [-3.0, 6.5, -7.0], "energy0_w": 200.0,
         "color": [0.75, 0.5, 0.25], "light_r": 1.0, "dominant": True, "size_m": [2.0, 5.0],
         "direction": [0.8, 0.0, 0.6], "up": [0.0, 1.0, 0.0]}],
    "nodes": [
        {"name": "Board", "gone_at": 3, "solid": False, "light_r": 0.7, "dominant": True},
        {"name": "Crate", "gone_at": None, "solid": True, "light_r": None, "dominant": False},
        {"name": "Ledge", "gone_at": None, "solid": True, "light_r": None, "dominant": False},
        {"name": "Pad", "gone_at": None, "solid": True, "light_r": None, "dominant": False}],
    "fade": dict(WANT_FADE, core_y_m=[-30.0, 8.0], edge_m=[0.0, 2.0, 6.0, 12.0, 20.0, 30.0],
                 edge_noise=dict(WANT_FADE["edge_noise"], scale=0.225), edge_noise_depth_m=8.0, edge_slope=1.5,
                 edge_dark_m=8.0, hole_noise=dict(WANT_FADE["hole_noise"], scale=0.275)),
    "glare": {"threshold": 1.0, "strength": 0.35, "size": 0.6},   # shares and a level of light: no scale in them
}
# node name -> translation, rotation (x, y, z, w; the 180 degree turn plus the object's own), and vertices
LOPSIDED_GLB = {
    "Pad": ([-2.0, -0.25, -4.0], [0.0, 1.0, 0.0, 0.0],
            {(x, y, z) for x in (-3.5, -0.5) for y in (-0.5, 0.0) for z in (-6.5, -1.5)}),
    "Ledge": ([0.0, -2.5, 0.0], [0.0, 1.0, 0.0, 0.0],
              {(x, y, z) for x in (3.0, 5.0) for y in (-2.0, -1.0) for z in (-12.0, -6.0)}
              | {(x, y, z) for x in (-8.0, -4.0) for y in (-3.0, -1.0) for z in (-15.5, -12.5)}),
    "Crate": ([7.0, 1.5, -2.0], [0.0, 0.707107, 0.0, -0.707107],   # 270 degrees
              {(x, y, z) for x in (5.5, 8.5) for y in (0.5, 2.5) for z in (-2.5, -1.5)}),
    "Board": ([-5.0, 3.5, 3.0], [0.0, 0.894427, 0.0, -0.447214],   # 233.13 degrees: 2 and -1 over sqrt 5
              {(x, y, z) for x, z in ((-6.0, 8.5), (-10.0, 5.5), (-4.0, -2.5), (0.0, 0.5)) for y in (3.0, 4.0)}),
}


def glb_meshes(raw):
    """Mesh node name -> (translation, rotation, its vertices in world space), as an importer places them."""
    doc, blob = glb_chunks(raw)
    out = {}

    def positions(prim):
        acc = doc["accessors"][prim["attributes"]["POSITION"]]
        view = doc["bufferViews"][acc["bufferView"]]
        start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
        return [struct.unpack_from("<3f", blob, start + i * view.get("byteStride", 12)) for i in range(acc["count"])]

    def walk(i, parent):
        node = doc["nodes"][i]
        t, q, s = (node.get(k, d) for k, d in (("translation", [0, 0, 0]), ("rotation", [0, 0, 0, 1]),
                                               ("scale", [1, 1, 1])))
        world = parent @ Matrix.LocRotScale(Vector(t), Quaternion((q[3], *q[:3])), Vector(s))
        if "mesh" in node:
            verts = {tuple(round(c, 4) + 0.0 for c in world @ Vector(p))
                     for prim in doc["meshes"][node["mesh"]]["primitives"] for p in positions(prim)}
            out[node["name"]] = (t, q, verts)
        for k in node.get("children", []):
            walk(k, world)

    for i in doc["scenes"][doc.get("scene", 0)]["nodes"]:
        walk(i, Matrix.Identity(4))
    return out


def _export_main():
    glb, side = "assets/course/09-lopsided.glb", "data/course/09-lopsided.json"
    with tempfile.TemporaryDirectory() as tmp:
        # the exporter finds the repo from BUILD and the place from the .blend's name: point both at tmp
        exporter = {"BUILD": os.path.join(tmp, "art", "course", "build")}
        exec(source("wid_common.py"), exporter)   # one namespace, as run.py has it
        exec(source("export.py"), exporter)
        for d in ("art/course", "assets/course", "data/course", "scripts/logic"):
            os.makedirs(os.path.join(tmp, d))
        shutil.copy(os.path.join(REPO, "scripts", "logic", "course_decl.gd"), os.path.join(tmp, "scripts", "logic"))
        for name in (glb, side):   # what an earlier export left behind
            with open(os.path.join(tmp, name), "wb") as f:
                f.write(b"stale")

        def export():
            """(the refusal or None, every output file's bytes) of one export_main run."""
            bpy.ops.wm.save_as_mainfile(filepath=os.path.join(tmp, "art", "course", "09-lopsided.blend"))
            said = None
            try:
                exporter["export_main"]()
            except SystemExit as exc:
                said = str(exc)
            files = {}
            for root in ("assets", "data"):
                for d, _, names in os.walk(os.path.join(tmp, root)):
                    for name in names:
                        with open(os.path.join(d, name), "rb") as f:
                            files[os.path.relpath(os.path.join(d, name), tmp).replace(os.sep, "/")] = f.read()
            return said, files

        lopsided_place()
        box("Bench", (0, 20, 0), (1, 1, 1), bpy.data.materials["LopsidedM"], "PLAY", role="bench")
        said, files = export()
        check(said is not None and "EXPORT FAILED 09-lopsided" in said and "Bench_0: unknown role" in said,
              f"export_main refuses an invalid PLAY object by name, got {said}")
        check(files == {glb: b"stale", side: b"stale"},
              f"a refused export writes nothing, got {({k: len(v) for k, v in files.items()})} bytes")

        lopsided_place()
        v1 = export()
        for name in (glb, side):
            with open(os.path.join(tmp, name), "wb") as f:
                f.write(b"stale")
        lopsided_place(2, scale=2)
        v2 = export()
    _check_files(*v1, glb, side, LOPSIDED_SIDECAR)
    _check_files(*v2, glb, side, {**LOPSIDED_SIDECAR, **LOPSIDED_V2})


def _check_files(said, files, glb, side, want_side):
    """What one export_main run wrote: want_side, and the lopsided place's meshes."""
    v = f"v{want_side['version']}"
    check(said is None and set(files) == {glb, side}, f"a valid place exports its two files, got {said}, {set(files)}")
    check(files[side] != b"stale", "export_main writes a fresh sidecar")
    check(files[glb][:4] == b"glTF", f"export_main writes a fresh glb over a stale one, got {files[glb][:8]}")
    written = json.loads(files[side]) if files[side] != b"stale" else {}
    check(set(written) == set(want_side), f"the {v} sidecar's keys, got {sorted(written)}")
    for key, want in want_side.items():
        got = written.get(key)
        if key == "boxes":   # only the boxes that differ
            got = got or []
            want, got = [w for w in want if w not in got], [g for g in got if g not in want]
            check(want == got == [], f"{v} sidecar boxes: want {want}, got {got}")
        else:
            check(got == want, f"{v} sidecar {key}: want {want}, got {got}")
    if files[glb][:4] != b"glTF":
        return
    drawn = glb_meshes(files[glb])
    check(set(drawn) == set(LOPSIDED_GLB), f"the glb's meshes, got {sorted(drawn)}")
    check("nodes" not in written or set(by_name(written["nodes"])) == set(drawn), f"{v}: a node record per glb mesh")
    for name in set(drawn) & set(LOPSIDED_GLB):
        (t, q, verts), (want_t, want_q, want_verts) = drawn[name], LOPSIDED_GLB[name]
        check(near(t, want_t, 1e-5), f"glb {name}: node at {want_t}, got {t}")
        check(near(q, want_q, 1e-5) or near(q, [-c for c in want_q], 1e-5), f"glb {name}: turned {want_q}, got {q}")
        check(verts == want_verts, f"glb {name}: vertices {sorted(want_verts)}, got {sorted(verts)}")
    colliders = {}
    for b in written.get("boxes", []):
        colliders.setdefault(b["object"], set()).update(
            tuple(c + k * s / 2 for c, s, k in zip(b["center"], b["size"], corner))
            for corner in ((i, j, k) for i in (-1, 1) for j in (-1, 1) for k in (-1, 1)))
    check(len(colliders) == 3, f"three PLAY objects have colliders, got {sorted(colliders)}")
    for name, corners in colliders.items():
        got = drawn[name][2] if name in drawn else None
        check(got == corners, f"{name}: its colliders' corners {sorted(corners)} are not its drawn vertices {got}")


section("export_main", _export_main)

if FAILS:
    raise SystemExit("SELFTEST FAILED (%d):\n  " % len(FAILS) + "\n  ".join(FAILS))
print("SELFTEST OK")
