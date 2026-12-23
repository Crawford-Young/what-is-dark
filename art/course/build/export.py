"""Course exporter (#23): one place's .blend -> its glb plus its sidecar, both in the Godot frame.

Entry (run.py rebuilds the place from its builder, which saves the .blend, then calls export_main):
    blender -b art/course/0N-<place>.blend --python-exit-code 1 --python art/course/build/run.py -- <builder> export
export_all.sh does both places, after selftest.py. Writes:
    assets/course/0N-<place>.glb   PLAY, DRESS and MEMORY; modifiers applied, custom props as
                                   extras, collections as nodes, no lights or cameras
    data/course/0N-<place>.json    sidecar v1: boxes (role, centre, size, solid, erode, ride),
                                   path, spawn, markers, door_progress, fall_y, fall_depth; v2
                                   adds boxes[].material, pattern_frame, materials, lights,
                                   nodes and fade

Falls (#26, user ruling "6 m below line"). fall_depth = FALL_DEPTH: a zone resets a rider more than
that far under the line at their progress. fall_y = the lowest ridden PLAY top (every role but
NOT_RIDDEN) - FALL_DEPTH, in the Godot frame: the absolute backstop under every surface you can
land on, and the audit's ray depth. One margin for both, so they never drift apart. A box tagged
ride=False (a chasm or barrier lip) carries "ride": false; rideable boxes carry no ride key.

Sidecar version (#24). The scene prop wid_sidecar picks it: 2 for a place whose exported surfaces
all carry a material record (wid_common.material()), absent or 1 otherwise (the school, whose
patterns the schema cannot say yet). v2's materials holds the record of every material on a PLAY,
DRESS or MEMORY surface, and a surface without one fails the export; the Smoke volumetric alone is
exempt. boxes[].material is the material on the box's own mesh island, null for an explicit
collider (nothing draws it). The patterns keep the builder's literals in Blender's world frame, and
pattern_frame maps a Godot point back into it.

v2 also carries the per-loop fade: `lights` (every lamp in LIGHT, at its loop-0 energy0), `nodes`
(the fade's props of every exported object, by glb node name) and `fade` (wid_common's tables and
constants, its lengths and per-metre rates at the place's scale, like the lamps' watts and bulb
radii: the scene's real values, so Godot never needs the scale). It fails the export on a lamp the
schema cannot say (only rectangle area and point lamps, unscaled and of some size, with every
LAMP_SETTINGS, LAMP_CYCLES and LAMP_RAYS entry, light linking and the lamp's own nodes at Blender's
default), a lamp outside LIGHT or in an exported collection too, a lamp with no light_r or energy0, a
solid or dominant that is no true/false, two names Godot's import would make one, an energy0 that is negative
or not finite, a light_r outside 0..1, a gone_at that is no
loop number, or a scene with no core range or exposure0. light_r and the tables are written
unrounded, because a lamp dies on a strict light_r < dead.

Frame. Godot = (-bx, bz - top, by), with top = the top of the PLAY box the SPAWN stands on. That
is a turn of 180 degrees about the vertical plus a drop, not a mirror, so the glb gets the same
transform (top-level objects are moved before export; the .blend is not saved afterwards) and
the Zone root stays identity. Blender's -y travel becomes Godot's -z. On the x-flip an axis-0
erode anchor negates; erode axis 1 (Blender y) becomes Godot axis 2.

Validation fails the export loudly, and writes nothing, on: a PLAY mesh with no box records
and no role "none"; any PLAY modifier but Bevel (the glb applies them); a record that matches
no mesh island of its object, or an island with no record; an island that is not an
axis-aligned box (8 corners, 6 quads) or has a face that looks inward; an exported object that is
hidden, unselectable or excluded, which the glb would leave out, or that Blender's render does not
draw (_undrawn_errors); an unknown role (course_decl.gd ROLES); an erode on any
role but course_decl.gd's EROD_ROLE, or on the vertical axis; a marker whose respawn point does
not stand on a marker_floor box (at most MARKER_FOOTING above its top). A mesh that is no box
(wid_explicit, e.g. the fridge door ajar) carries hand-laid colliders instead: each must lie
inside the mesh's world bounds and none may erode, and the mesh is exported as drawn. On v2 also: a
box whose object has a gone_at, or is not solid unless it is a prop or ceiling with ride=False
(_open_errors), an object with boxes that wears glass (_see_through_errors), and a LIGHT collection that is not at the scene's top level.

A place with no racing line (the school, for now) says so with the scene prop wid_line = False:
its sidecar has an empty path and markers, and no door_progress key at all.
The glb is written before the sidecar, so a failed export never pairs a fresh sidecar with a
stale glb.
"""
import json
import math
import os
import re

import bpy
from mathutils import Matrix, Vector

REPO = os.path.normpath(os.path.join(BUILD, "..", "..", ".."))
EPS = 1e-4            # metres: a record matches its island to a tenth of a millimetre
MARKER_SNAP = 0.5     # metres: a MARKER_n empty sits on the LINE
FALL_DEPTH = 6.0      # metres: under the line (zone) or the lowest ridden top (fall_y) is a fall
NOT_RIDDEN = ("ride_wall", "prop", "ceiling")   # roles left out of fall_y: walls, ceilings, props
# Props are left out although the line may ride their tops: the 10x look kitchen has a floor prop at
# -8.2 m that is no route surface. A place whose lowest ridden surface is a prop revisits this.
SPAWN_UP = 1.0        # the SPAWN empty stands this far over its surface, as respawns do
MARKER_FOOTING = 0.1  # metres: a marker's respawn point sits on its slab, never above it
EXPORTED = ("PLAY", "DRESS", "MEMORY")
PATTERN_AXES = ["-x", "z", "y"]   # the signed Godot axis behind Blender x, y, z: to_godot, inverted
NO_RECORD = ("Smoke",)            # volumetric haze: not a surface, so it has no material record
# What a lamp can be set to that changes its light and that the sidecar has no key for: each must stay
# at Blender's default, as must its nodes and light linking. Not checked, because Cycles ignores them or
# they only cost noise: shadow_* and cutoff_distance (EEVEE's; use_custom_distance is refused), the other
# cycles.* settings (sampling, caustics, max_bounces), visible_camera and visible_shadow.
LAMP_SETTINGS = ("spread", "exposure", "use_temperature", "normalize", "use_shadow", "diffuse_factor",
                 "specular_factor", "transmission_factor", "volume_factor", "use_custom_distance", "use_soft_falloff")
LAMP_CYCLES = ("is_portal",)
LAMP_RAYS = ("visible_diffuse", "visible_glossy", "visible_transmission", "visible_volume_scatter")


class ExportError(Exception):
    pass


def read_roles(path):
    """The legal roles and the one role that may erode, read from course_decl.gd itself."""
    src = open(path, encoding="utf-8").read()
    block = re.search(r"const ROLES: Array\[String\] = \[(.*?)\]", src, re.S)
    erod = re.search(r'const EROD_ROLE := "(\w+)"', src)
    if not block or not erod:
        raise ExportError(f"{path}: cannot find ROLES / EROD_ROLE")
    return set(re.findall(r'"(\w+)"', block.group(1))), erod.group(1)


# ---------------------------------------------------------------- validation

def _islands(ob):
    """The object's own mesh (no modifiers) split by edge connectivity: per island its world-space
    vertices, the corner count of each of its faces, the material slots its faces use, and each
    face's middle and normal."""
    me = ob.data
    parent = list(range(len(me.vertices)))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i
    for e in me.edges:
        a, b = find(e.vertices[0]), find(e.vertices[1])
        if a != b:
            parent[a] = b
    groups, faces, slots, sides = {}, {}, {}, {}
    for i in range(len(me.vertices)):
        groups.setdefault(find(i), []).append(i)
    for p in me.polygons:
        faces.setdefault(find(p.vertices[0]), []).append(len(p.vertices))
        slots.setdefault(find(p.vertices[0]), set()).add(p.material_index)
        sides.setdefault(find(p.vertices[0]), []).append((p.center, p.normal))
    mw = ob.matrix_world
    turn = mw.to_3x3().inverted_safe().transposed()   # a mirrored object's normals still point outward
    return [([tuple(mw @ me.vertices[i].co) for i in g], faces.get(k, []), slots.get(k, set()),
             [(mw @ c, turn @ n) for c, n in sides.get(k, [])])
            for k, g in groups.items()]


def _aabb(pts):
    return [min(p[k] for p in pts) for k in range(3)], [max(p[k] for p in pts) for k in range(3)]


def _same(a, b):
    return all(abs(x - y) <= EPS for x, y in zip(a[0] + a[1], b[0] + b[1]))


def _is_box(pts, faces):
    """8 vertices on the 8 corners of their own bounds, closed by 6 quads: an axis-aligned box."""
    if len(faces) != 6 or any(n != 4 for n in faces):
        return False
    lo, hi = _aabb(pts)
    corners = {(i, j, k) for i in (0, 1) for j in (0, 1) for k in (0, 1)}
    hit = set()
    for p in pts:
        key = []
        for ax in range(3):
            if abs(p[ax] - lo[ax]) <= EPS:
                key.append(0)
            elif abs(p[ax] - hi[ax]) <= EPS:
                key.append(1)
            else:
                return False
        hit.add(tuple(key))
    return len(pts) == 8 and hit == corners


def _looks_inward(island):
    """Whether any face of a box looks at its middle: Godot culls back faces, so it would not be drawn."""
    lo, hi = _aabb(island[0])
    middle = (Vector(lo) + Vector(hi)) / 2
    return any(normal.dot(centre - middle) <= 0.0 for centre, normal in island[3])


def _record_aabb(r):
    c, s = r["center"], r["size"]
    return [c[k] - s[k] / 2 for k in range(3)], [c[k] + s[k] / 2 for k in range(3)]


def _match_islands(recs, islands):
    """Per record, the index of the mesh island with its bounds (None if there is none), and the
    islands left over. Each island answers one record."""
    bounds = [_aabb(i[0]) for i in islands]
    free = list(range(len(islands)))
    hits = []
    for r in recs:
        want = _record_aabb(r)
        k = next((k for k in free if _same(bounds[k], want)), None)
        if k is not None:
            free.remove(k)
        hits.append(k)
    return hits, free


def validate_play(objs, roles, erod_role):
    """Every error in the PLAY objects' box records, as a list; empty means exportable."""
    errors = []
    for ob in objs:
        if ob.get("wid_role") == "none" or ob.type == "EMPTY":
            continue
        if ob.type != "MESH":
            errors.append(f"{ob.name}: a {ob.type} object in PLAY (only boxes, or role='none')")
            continue
        if "wid_boxes" not in ob:
            errors.append(f"{ob.name}: PLAY mesh with no wid_boxes (tag its boxes with role=, or role='none')")
            continue
        for m in ob.modifiers:   # the glb applies modifiers; only a bevel leaves the boxes where they were
            if m.type != "BEVEL":
                errors.append(f"{ob.name}: modifier {m.name} ({m.type}) on a PLAY box; only Bevel is allowed")
        recs = [(f"{ob.name}_{i}", r) for i, r in enumerate(json.loads(ob["wid_boxes"]))]
        for name, r in recs:
            errors += _record_errors(name, r, roles, erod_role)
        islands = _islands(ob)
        if ob.get("wid_explicit"):
            errors += _explicit_errors(ob, recs, islands)
            continue
        hits, free = _match_islands([r for _, r in recs], islands)
        for (name, r), k in zip(recs, hits):
            if k is None:
                errors.append(f"{name}: record (centre {r['center']}, size {r['size']}) matches no mesh island")
            elif not _is_box(*islands[k][:2]):
                errors.append(f"{name}: its mesh island is not an axis-aligned box")
            elif _looks_inward(islands[k]):
                errors.append(f"{name}: a face of its box looks inward, and Godot would not draw it")
        for k in free:
            errors.append(f"{ob.name}: mesh island {k} (bounds {_aabb(islands[k][0])}) has no box record")
    return errors


def _record_errors(name, r, roles, erod_role):
    errors = []
    role = r.get("role")
    if role not in roles:
        errors.append(f'{name}: unknown role "{role}" (course_decl.gd ROLES)')
    if "ride" in r and not isinstance(r["ride"], bool):
        errors.append(f"{name}: ride {r['ride']!r} is not true or false")
    elif r.get("ride") is False and role == "ride_wall":
        errors.append(f"{name}: a ride_wall tagged ride=False; a ride wall exists to be ridden")
    e = r.get("erode")
    if e:
        if role != erod_role:
            errors.append(f'{name}: role "{role}" erodes, and only "{erod_role}" may erode')
        if e[0] not in (0, 1):
            errors.append(f"{name}: erode axis {e[0]}, and only 0 (x) or 1 (y) may erode")
        if e[2] not in (-1, 0, 1):
            errors.append(f"{name}: erode anchor {e[2]} is not -1, 0 or +1")
    return errors


def _explicit_errors(ob, recs, islands):
    """Hand-laid colliders on a non-box mesh (wid_explicit): exempt from island matching, so each
    must lie inside the mesh's world bounds, and none may erode (nothing redraws the mesh)."""
    errors = []
    lo, hi = _aabb([p for i in islands for p in i[0]])
    for name, r in recs:
        if r.get("erode"):
            errors.append(f"{name}: an explicit collider erodes; explicit colliders never erode")
        a, b = _record_aabb(r)
        if any(a[k] < lo[k] - EPS or b[k] > hi[k] + EPS for k in range(3)):
            errors.append(f"{name}: explicit collider lies outside {ob.name}'s mesh bounds")
    return errors


# ---------------------------------------------------------------- frame and progress

def _r(v):
    v = round(float(v), 6)
    return 0.0 if v == 0 else v


def to_godot(p, top):
    return [_r(-p[0]), _r(p[2] - top), _r(p[1])]


def size_to_godot(s):
    return [_r(s[0]), _r(s[2]), _r(s[1])]


def erode_to_godot(e):
    axis, mn, anchor = e
    return {"axis": {0: 0, 1: 2}[axis], "min": _r(mn), "anchor": -anchor if axis == 0 else anchor}


def polyline_offset(points, p):
    """Arc length along the polyline to the point on it nearest p (Godot's get_closest_offset)."""
    p = Vector(p)
    best, run = None, 0.0
    for a, b in zip(points, points[1:]):
        a, b = Vector(a), Vector(b)
        seg = b - a
        t = 0.0 if seg.length == 0 else max(0.0, min(1.0, (p - a).dot(seg) / seg.length_squared))
        d = (a + seg * t - p).length
        if best is None or d < best[0] - 1e-12:
            best = (d, run + seg.length * t)
        run += seg.length
    return best[1]


def _point_at(points, offset):
    run = 0.0
    for a, b in zip(points, points[1:]):
        a, b = Vector(a), Vector(b)
        if run + (b - a).length >= offset:
            return a + (b - a) * ((offset - run) / max((b - a).length, 1e-12))
        run += (b - a).length
    return Vector(points[-1])


def _box_under(p, records, roles=None, max_above=None):
    """The highest record whose footprint holds p and whose top is at or below it, by no more
    than max_above metres when given (a marker stands on its slab; it never floats over it)."""
    best = None
    for name, r in records:
        if roles and r["role"] not in roles:
            continue
        c, s = r["center"], r["size"]
        top = c[2] + s[2] / 2
        if max_above is not None and p[2] - top > max_above:
            continue
        if abs(p[0] - c[0]) <= s[0] / 2 and abs(p[1] - c[1]) <= s[1] / 2 and top <= p[2] + EPS:
            if best is None or top > best[0]:
                best = (top, name, r)
    return best


def derive_fall_y(records, top):
    """The fall plane in the Godot frame: the lowest top of any ridden record, FALL_DEPTH under."""
    tops = [r["center"][2] + r["size"][2] / 2 for _, r in records if r["role"] not in NOT_RIDDEN]
    if not tops:
        raise ExportError(f"no ridden PLAY box (every role is one of {NOT_RIDDEN}): no fall plane")
    return _r(min(tops) - top - FALL_DEPTH)


def sidecar_box(name, r, solid, top):
    """One box record in the sidecar's Godot frame."""
    rec = {"name": name, "object": name.rsplit("_", 1)[0], "role": r["role"],
           "center": to_godot(r["center"], top), "size": size_to_godot(r["size"]), "solid": solid}
    if r.get("erode"):
        rec["erode"] = erode_to_godot(r["erode"])
    if r.get("ride") is False:
        rec["ride"] = False
    return rec


# ---------------------------------------------------------------- materials (sidecar v2)

def material_records():
    """(material name -> its wid_material record, errors), for every material on an exported surface."""
    found, errors = {}, []
    for ob in {o: None for c in EXPORTED for o in bpy.data.collections[c].all_objects}:
        if ob.type in ("EMPTY", "LIGHT"):   # no surface; light_records() refuses a lamp in here
            continue
        for m in [s.material for s in ob.material_slots] or [None]:
            if m is None:
                errors.append(f"{ob.name}: an exported surface with no material")
            elif m.name in NO_RECORD:
                continue
            elif "wid_material" not in m:
                errors.append(f"{ob.name}: material {m.name} has no wid_material record (its textures"
                              " are untagged, or it was not made by material())")
            else:
                found[m.name] = json.loads(m["wid_material"])
    for name, record in found.items():
        errors += _glass_errors(bpy.data.materials[name], record)
    return dict(sorted(found.items())), errors


# What material() sets or wires on the Principled node; the record speaks for each.
RECORDED_INPUTS = {"Base Color", "Metallic", "Roughness", "Alpha", "Normal", "Transmission Weight", "Coat Weight",
                   "Coat Roughness", "Emission Color", "Emission Strength"}


def _glass_errors(m, record):
    """What Blender would let through or bend otherwise than the record says: Godot draws glass from its
    transmission and roughness alone, at a fresh Principled node's IOR."""
    tree = m.node_tree
    out = tree.get_output_node("CYCLES")
    node = out.inputs["Surface"].links[0].from_node if out and out.inputs["Surface"].is_linked else None
    if node is None or node.bl_idname != "ShaderNodeBsdfPrincipled":
        return [f"material {m.name}: glass whose Surface is no Principled node"] if record["transmission"] else []
    weight = node.inputs["Transmission Weight"]
    if not record["transmission"] and not weight.is_linked and weight.default_value == 0.0:
        return []
    errors = [f"material {m.name}: glass with a {name}, which the sidecar cannot say"
              for name in ("Volume", "Displacement") if out.inputs[name].is_linked]
    if tree.animation_data:
        errors.append(f"material {m.name}: glass that is animated, and the sidecar holds one moment")
    fresh_tree = bpy.data.node_groups.new("FreshPrincipled", "ShaderNodeTree")
    fresh = fresh_tree.nodes.new(node.bl_idname)
    want = {s.identifier: _socket_value(s) for s in fresh.inputs
            if hasattr(s, "default_value") and s.name not in RECORDED_INPUTS}
    bpy.data.node_groups.remove(fresh_tree)
    want[weight.identifier] = record["transmission"]
    if record["roughness_pattern"] is None:
        want[node.inputs["Roughness"].identifier] = record["roughness"]
    for s in node.inputs:
        if s.identifier not in want:
            continue
        if s.is_linked:
            errors.append(f"material {m.name}: glass whose {s.name} is fed by a node")
        elif not _same_value(_socket_value(s), want[s.identifier]):
            errors.append(f"material {m.name}: glass with {s.name} {_socket_value(s)}, and the sidecar says"
                          f" {want[s.identifier]}")
    return errors


def _same_value(a, b):
    """Blender holds a dial in 32 bits, and a record what the builder wrote."""
    pairs = zip(a, b) if isinstance(a, tuple) else [(a, b)]
    return all(x == y or not isinstance(x, str) and abs(x - y) < 1e-6 for x, y in pairs)


def box_materials(play):
    """(box name -> the material on its mesh island's faces, None for an explicit collider; errors)."""
    names, errors = {}, []
    for ob in play.values():
        if "wid_boxes" not in ob:
            continue
        recs = json.loads(ob["wid_boxes"])
        if ob.get("wid_explicit"):
            names.update({f"{ob.name}_{i}": None for i in range(len(recs))})
            continue
        islands = _islands(ob)
        for i, k in enumerate(_match_islands(recs, islands)[0]):
            slots = islands[k][2] if k is not None else set()
            if len(slots) != 1:
                errors.append(f"{ob.name}_{i}: no single material on its mesh island (slots {sorted(slots)})")
                continue
            worn = ob.material_slots[min(slots)].material if ob.material_slots else None
            if worn is not None:   # material_records() refuses the bare ones
                names[f"{ob.name}_{i}"] = worn.name
    return names, errors


# ---------------------------------------------------------------- lamps and fade (sidecar v2)

def _is_number(v):
    """A custom prop can hold anything: only a finite number survives JSON and the fade's arithmetic."""
    return type(v) in (int, float) and math.isfinite(v)


def _roll_errors(ob):
    """A light_r is a roll in 0..1: apply_loop compares it with the loop's dead fraction."""
    roll = ob.get("light_r")
    if not _is_number(roll) or not 0 <= roll <= 1:
        return [f"{ob.name}: light_r {roll!r} is not a number in 0..1"]
    return []


def _flag_errors(ob, *keys):
    """A flag is true, false, 0 or 1: bool() would turn 0.5, nan or "no" into true."""
    return [f"{ob.name}: {key} {ob[key]!r} is not true or false" for key in keys
            if key in ob and not (type(ob[key]) in (bool, int, float) and ob[key] in (0, 1))]


def _import_name_errors(names):
    """Godot's import replaces these characters in a node name (String.validate_node_name)."""
    seen, errors = {}, []
    for name in names:
        other = seen.setdefault(re.sub(r'[.:@/"%]', "_", name), name)
        if other != name:
            errors.append(f"{name}: Godot's import gives it the same name as {other}")
    return errors


def _setting_errors(ob):
    """What the lamp is set to beyond its record: a setting off its default, or nodes of its own."""
    lamp, errors = ob.data, []
    for owner, keys in ((lamp, LAMP_SETTINGS), (lamp.cycles, LAMP_CYCLES)):
        for key in keys:   # not every lamp type has every setting
            prop = owner.bl_rna.properties.get(key)
            if prop is not None and getattr(owner, key) != prop.default:
                errors.append(f"{ob.name}: {key} {getattr(owner, key)}, and the sidecar can only say {prop.default}")
    errors += [f"{ob.name}: {key} False, and the sidecar can only say True"
               for key in LAMP_RAYS if not getattr(ob, key)]
    if ob.light_linking.receiver_collection or ob.light_linking.blocker_collection:
        errors.append(f"{ob.name}: light linking, and the sidecar's lamps light everything")
    nodes = sorted(lamp.node_tree.nodes, key=lambda n: n.bl_idname)
    links = lamp.node_tree.links
    glow = nodes[0] if nodes else None
    if ([n.bl_idname for n in nodes] != ["ShaderNodeEmission", "ShaderNodeOutputLight"]
            or lamp.node_tree.get_output_node("CYCLES") is None or any(n.mute for n in nodes) or len(links) != 1 or links[0].is_muted
            or [*glow.inputs["Color"].default_value, glow.inputs["Strength"].default_value] != [1.0] * 5):
        errors.append(f"{ob.name}: the lamp's nodes are edited; colour and energy belong on the lamp")
    return errors


def _layers_of(ob, layer=None):
    """The view layer's collections on the way down to `ob`, LIGHT first; [] when it is not in there."""
    layer = layer or bpy.context.view_layer.layer_collection.children.get("LIGHT")
    if layer is None:   # not at the top level: light_records() says so
        return []
    below = [found for child in layer.children if (found := _layers_of(ob, child))]
    return [layer] + sum(below, []) if below or ob.name in layer.collection.objects else []


def _layers_off(layers):
    """(collection, switch) for every switch that takes what these layers hold out of the render."""
    return [(layer.name, k) for layer in layers for k in ("exclude", "holdout", "indirect_only", "hide_render")
            if getattr(layer.collection if k == "hide_render" else layer, k)]


def _unseen_errors(ob):
    """What makes the lamp dark or other in the render than its record says, outside its own settings."""
    errors = []
    loop, roll = bpy.context.scene.get("wid_loop"), ob.get("light_r")
    dead = loop is not None and isinstance(roll, (int, float)) and roll < DEAD[int(loop)]
    if ob.hide_render and not dead:   # apply_loop hides a dead lamp itself, and loop 0 shows it again
        errors.append(f"{ob.name}: hide_render, and the sidecar has every lamp lit")
    if ob.get("gone_at") is not None:
        errors.append(f"{ob.name}: gone_at, which a lamp's record has no key for")
    errors += [f"{ob.name}: its collection {name} has {k} on" for name, k in _layers_off(_layers_of(ob))]
    chain = [ob]
    while chain[-1].parent:
        chain.append(chain[-1].parent)
    for owner in (*chain, ob.data, ob.data.node_tree):
        data = owner and owner.animation_data
        if data and (data.action or data.drivers or data.nla_tracks):
            errors.append(f"{ob.name}: {owner.name} is animated, and the sidecar holds one moment")
    errors += [f"{ob.name}: {o.name} has a constraint, and the sidecar holds one moment"
               for o in chain if o.constraints]
    errors += [f"{ob.name}: its parent {o.name} instances it" for o in chain[1:] if o.instance_type in ("VERTS", "FACES")]
    if not all(0.0 <= c <= 1.0 for c in ob.data.color):
        errors.append(f"{ob.name}: color {tuple(ob.data.color)}, and a channel must be in 0..1")
    return errors


def light_records(top):
    """(records, errors) for the lamps in LIGHT, at loop 0 whatever loop the scene is in."""
    home = set(bpy.data.collections["LIGHT"].all_objects)
    shipped = {o for c in EXPORTED for o in bpy.data.collections[c].all_objects}
    found, errors = [], [f"{o.name}: a lamp outside the LIGHT collection never reaches the sidecar"
                         for o in bpy.context.scene.objects if o.type == "LIGHT" and o not in home]
    if home and "LIGHT" not in bpy.context.view_layer.layer_collection.children:
        errors.append(f"LIGHT must sit at the scene's top level, or what hides it goes unseen "
                      f"({', '.join(sorted(o.name for o in home))})")
    for ob in sorted((o for o in home if o.type == "LIGHT"), key=lambda o: o.name):
        lamp, bad = ob.data, _roll_errors(ob) + _flag_errors(ob, "dominant") + _setting_errors(ob) + _unseen_errors(ob)
        if ob in shipped:
            bad.append(f"{ob.name}: a lamp belongs to the LIGHT collection alone, not to an exported one too")
        kind = {"AREA": "area", "POINT": "point"}.get(lamp.type)
        if kind is None:
            bad.append(f"{ob.name}: a {lamp.type} lamp; only AREA and POINT export")
        elif kind == "area" and lamp.shape != "RECTANGLE":
            bad.append(f"{ob.name}: a {lamp.shape} area lamp; only RECTANGLE exports")
        elif kind == "area" and min(_r(lamp.size), _r(lamp.size_y)) <= 0:
            bad.append(f"{ob.name}: its size {lamp.size} x {lamp.size_y} m has no area")
        if "energy0" not in ob:
            bad.append(f"{ob.name}: no energy0 (make lamps with area_lamp() or point_lamp())")
        elif not _is_number(ob["energy0"]) or ob["energy0"] < 0:
            bad.append(f"{ob.name}: energy0 {ob['energy0']!r} is not a number of watts >= 0")
        if any(abs(s - 1) > EPS for s in ob.matrix_world.to_scale()):
            bad.append(f"{ob.name}: a lamp's scale must be 1; size the lamp itself")
        errors += bad
        if bad:
            continue
        rec = {"name": ob.name, "kind": kind, "position": to_godot(ob.matrix_world.translation, top),
               "energy0_w": ob["energy0"], "color": [_r(c) for c in lamp.color], "light_r": ob["light_r"],
               "dominant": bool(ob.get("dominant"))}
        if kind == "area":   # it shines along its local -Z, with size_y along its local Y
            turn = ob.matrix_world.to_3x3()
            rec.update(size_m=[_r(lamp.size), _r(lamp.size_y)], direction=to_godot(turn @ Vector((0, 0, -1)), 0.0),
                       up=to_godot(turn @ Vector((0, 1, 0)), 0.0))
        else:
            rec["radius_m"] = _r(lamp.shadow_soft_size)
        found.append(rec)
    return found, errors + _import_name_errors(r["name"] for r in found)


def _open_errors(records, play):
    """No hole may open where a rider gets a foot or a ride. Godot keeps every upward face of an object with a
    box solid (Zone, course_pattern.gdshader), so what is left to refuse is a side: only a prop or a ceiling
    with ride=False may be non-solid. And no object with a box may go: its collider would stay, invisible.
    ZoneSpec holds the same rule; there a box and its node could also disagree, here both read one prop."""
    errors = []
    for name, r in records:
        ob = play[name.rsplit("_", 1)[0]]
        if not (ob.get("solid") or r.get("ride") is False and r.get("role") in NOT_RIDDEN):
            errors.append(f"{name}: must be solid: a rider can use a {r.get('role')}, and the fade would open "
                          f"holes in its sides (a prop or ceiling with ride=False may)")
        if ob.get("gone_at") is not None:
            errors.append(f"{name}: its object {ob.name} has a gone_at, and its collider would stay, invisible")
    return errors


def _see_through_errors(play, materials):
    """Glass draws see-through, and nothing a rider can stand on or ride may. Every box is a collider,
    whatever its role; ZoneSpec holds the same rule for the boxes whose material the sidecar names."""
    return [f"{ob.name}: wears {m.name}, which is glass, and a rider must see what stops them"
            for ob in play.values() if "wid_boxes" in ob
            for m in {s.material for s in ob.material_slots if s.material}
            if materials.get(m.name, {}).get("transmission")]


def _left_out_errors():
    """The glb holds what export_glb() can select. An object it cannot would lose its mesh and keep its
    collider and its node record, so it is tried here: however it was hidden or locked, it fails."""
    errors = []
    for ob in sorted({o for c in EXPORTED for o in bpy.data.collections[c].all_objects}, key=lambda o: o.name):
        picked = ob.name in bpy.context.view_layer.objects
        if picked:   # select_set() raises on an object the view layer has not got
            ob.select_set(True)
            picked = ob.select_get()
        if not picked:
            errors.append(f"{ob.name}: hidden, unselectable or excluded, so it would be left out of the glb")
    return errors


def _is_rendered(ob, home):
    """Whether `home`, a collection or the view layer's own, renders `ob`: one way down to it is enough,
    but a hide_render stops every way through it."""
    held = getattr(home, "collection", home)
    if held.hide_render:
        return False
    here = ob.name in held.objects and not getattr(home, "exclude", False)
    return here or any(_is_rendered(ob, child) for child in home.children)


def _own_layers(ob, layer):
    """The view layer's collections that hold `ob` themselves, excluded ones left out."""
    own = [layer] if ob.name in layer.collection.objects and not layer.exclude else []
    return own + sum((_own_layers(ob, child) for child in layer.children), [])


def _switched_off(ob):
    """What on the object itself keeps it out of the render, on the scene's objects and in a room alike."""
    off = [k for k in ("hide_render", "is_shadow_catcher") if getattr(ob, k)]
    off += [] if ob.visible_camera else ["visible_camera off"]
    if (ob.instance_type in ("VERTS", "FACES") or ob.particle_systems) and not ob.show_instancer_for_render:
        off.append("show_instancer_for_render off")
    if ob.parent and ob.parent.instance_type in ("VERTS", "FACES"):   # drawn as copies, never where it stands
        off.append(f"its parent {ob.parent.name} instances it")
    return off


def _undrawn(ob, root):
    """What keeps one of the scene's objects out of the render, but for being excluded everywhere: the
    glb leaves that one out too, and _left_out_errors() says so."""
    off = _switched_off(ob) + (["is_holdout"] if ob.is_holdout else [])
    off += [f"{own.name} has {k}" for own in _own_layers(ob, root) for k in ("holdout", "indirect_only")
            if getattr(own, k)]   # neither reaches the collections inside
    if ob.name in bpy.context.view_layer.objects and not _is_rendered(ob, root):
        off += [f"{name} has {k}" for name, k in _layers_off(_layers_of(ob, root)) if k == "hide_render"]
    return off


def _undrawn_inside(room):
    """[(object, what keeps it out of the render)] in the collection an EMPTY instances, rooms in it too.
    A holdout has no effect in there."""
    found = []
    for ob in room.instance_collection.all_objects if room.instance_collection else []:
        off = _switched_off(ob) if _is_rendered(ob, room.instance_collection) else ["its collection has hide_render"]
        if ob.type != "EMPTY" or ob.instance_type == "COLLECTION":
            found += [(ob, off)] if off else []
            found += _undrawn_inside(ob)
    return found


def _undrawn_errors():
    """The glb holds an object whatever its render switches say, and Godot draws it where it stands. So one
    that Blender's render leaves out fails, in the scene or in a collection an EMPTY instances (the
    school's classrooms). What leaves one out was read off Cycles renders: the functions above. A
    hide_render that apply_loop set, for a gone_at the scene's loop has reached, is no fault: Godot
    takes the object away at that loop too. An EMPTY that instances nothing has nothing to draw."""
    errors, loop = [], bpy.context.scene.get("wid_loop")
    for ob in sorted({o for c in EXPORTED for o in bpy.data.collections[c].all_objects}, key=lambda o: o.name):
        if ob.type == "EMPTY" and ob.instance_type != "COLLECTION":
            continue
        gone = ob.get("gone_at")
        away = isinstance(gone, (int, float)) and loop is not None and loop >= gone
        off = [k for k in _undrawn(ob, bpy.context.view_layer.layer_collection) if not (away and k == "hide_render")]
        for name, why in [(ob.name, off)] + [(f"{ob.name}, {o.name} in it", why) for o, why in _undrawn_inside(ob)]:
            if why:
                errors.append(f"{name}: not drawn in Blender's render ({', '.join(why)}), and Godot would draw it")
    return errors


def node_records():
    """(records, errors): what apply_loop reads off each exported object, by its glb node name."""
    found, errors = [], []
    for ob in sorted({o for c in EXPORTED for o in bpy.data.collections[c].all_objects}, key=lambda o: o.name):
        gone = ob.get("gone_at")
        if gone is not None and (type(gone) is not int or not 0 <= gone <= PLATEAU_LOOP):
            errors.append(f"{ob.name}: gone_at {gone!r} is not a loop number 0..{PLATEAU_LOOP}")
        if "light_r" in ob:
            errors += _roll_errors(ob)
        errors += _flag_errors(ob, "solid", "dominant")
        found.append({"name": ob.name, "gone_at": gone, "solid": bool(ob.get("solid")),
                      "light_r": ob.get("light_r"), "dominant": bool(ob.get("dominant"))})
    return found, errors + _import_name_errors(r["name"] for r in found)


def fade_record():
    """(record, errors): the numbers behind _fade_group and apply_loop, wid_common's own. Lengths and
    per-metre rates are the scene's at its scale (fade_lengths), so Godot never needs the scale."""
    sc = bpy.context.scene
    at = fade_lengths()
    core = [sc.get("wid_core_min"), sc.get("wid_core_max")]
    exposure0 = sc.get("wid_exposure0")
    errors = []
    if not all(map(_is_number, core)) or core[0] >= core[1]:
        errors.append(f"the scene's core range (wid_core_min, wid_core_max) is {core}: call set_core(y_min, y_max)")
    if not _is_number(exposure0):
        errors.append(f"the scene's wid_exposure0 is {exposure0!r}, not a number of stops (reset_scene() sets it)")
    return {"desat": DESAT, "mem_desat": MEM_DESAT, "edge_m": at["edge_m"], "dead": DEAD, "holes": HOLES,
            "dominant_gain": DOMINANT_GAIN, "exposure_lift": EXPOSURE_LIFT,
            "exposure0": exposure0, "core_y_m": core,
            "lamp_dim": LAMP_DIM, "value_dim": VALUE_DIM, "emission_dim": EMISSION_DIM,
            "edge_noise": at["edge_noise"], "edge_noise_depth_m": at["edge_noise_depth_m"],
            "edge_slope": at["edge_slope"],
            "edge_dark_m": at["edge_dark_m"], "edge_dark": EDGE_DARK,
            "hole_noise": at["hole_noise"], "hole_slope": HOLE_SLOPE,
            "rim_slope": RIM_SLOPE, "rim_floor": RIM_FLOOR}, errors


GLARE_KEYS = {"Threshold": "threshold", "Strength": "strength", "Size": "size"}


def _socket_value(socket):
    value = socket.default_value
    return value if isinstance(value, (bool, int, float, str)) else tuple(value)


def glare_record():
    """(record or None, errors): the bloom wid_common's _bloom hangs on the scene, by the node's own dials.
    None is a scene that draws none. The sidecar says a High bloom and its GLARE_KEYS: anything else the
    compositor does to the picture is refused."""
    sc = bpy.context.scene
    built = sc.get("wid_bloom", "ok")
    if built != "ok":
        return None, [f"the glare: wid_bloom is {built}: the builder's bloom was never made"]
    tree = sc.compositing_node_group
    if tree is None or not sc.render.use_compositing:
        return None, []
    if tree.animation_data:
        return None, ["the glare: the compositor is animated, and the sidecar holds one bloom for every frame"]
    by_type = {n.bl_idname: n for n in tree.nodes}
    source, node, end = (by_type.get(k) for k in ("CompositorNodeRLayers", "CompositorNodeGlare", "NodeGroupOutput"))
    wires = {(link.from_socket, link.to_socket) for link in tree.links if not link.is_muted}
    if (len(tree.nodes) != 3 or None in (source, node, end) or source.scene != sc or source.mute
            or len(tree.links) != 2
            or wires != {(source.outputs["Image"], node.inputs["Image"]), (node.outputs["Image"], end.inputs[0])}):
        return None, ["the glare: the compositor's nodes are not this scene's picture through one Glare node"]
    if node.mute:
        return None, []
    fresh_tree = bpy.data.node_groups.new("WID_Fresh", "CompositorNodeTree")
    fresh = fresh_tree.nodes.new("CompositorNodeGlare")
    want = {s.identifier: _socket_value(s) for s in fresh.inputs if s.name not in ("Image", *GLARE_KEYS)}
    want.update({fresh.inputs["Type"].identifier: "Bloom", fresh.inputs["Quality"].identifier: "High"})
    errors = [f"the glare: {s.name} {_socket_value(s)}, and the sidecar can only say {want[s.identifier]}"
              for s in node.inputs if s.identifier in want and _socket_value(s) != want[s.identifier]]
    bpy.data.node_groups.remove(fresh_tree)
    return {key: _r(node.inputs[name].default_value) for name, key in GLARE_KEYS.items()}, errors


# ---------------------------------------------------------------- the place

def _course(name):
    return bpy.data.objects.get(name)


def build_sidecar(place, play, records):
    sc = bpy.context.scene
    version = sc.get("wid_sidecar", 1)
    if version not in (1, 2):
        raise ExportError(f"scene prop wid_sidecar is {version}, and only sidecar 1 or 2 exists")
    spawn = _course("SPAWN")
    if spawn is None:
        raise ExportError("no SPAWN empty in COURSE")
    sp = tuple(spawn.matrix_world.translation)
    under = _box_under(sp, records, max_above=SPAWN_UP + MARKER_FOOTING)
    if under is None:
        raise ExportError(f"SPAWN {sp} stands over no PLAY box")
    top = under[0]
    errors = _left_out_errors() + _undrawn_errors()
    path, markers, door_progress = [], [], None
    if sc.get("wid_line", True):
        line = _course("LINE")
        if line is None or line.type != "CURVE" or len(line.data.splines) != 1:
            raise ExportError("no single-spline LINE curve in COURSE (or set the scene's wid_line = False)")
        pts = [tuple(line.matrix_world @ Vector(p.co[:3])) for p in line.data.splines[0].points]
        path = [to_godot(p, top) for p in pts]
        n = 0
        while _course(f"MARKER_{n}") is not None:
            m = tuple(_course(f"MARKER_{n}").matrix_world.translation)
            off = polyline_offset(pts, m)
            respawn = _point_at(pts, off)   # Course.respawn_position samples the path here (+ 1 m up)
            if (respawn - Vector(m)).length > MARKER_SNAP:
                errors.append(f"MARKER_{n} sits {(respawn - Vector(m)).length:.2f} m off the LINE")
            if _box_under(tuple(respawn), records, {"marker_floor"}, MARKER_FOOTING) is None:
                errors.append(f"MARKER_{n}: its respawn point {tuple(respawn)} stands on no marker_floor box")
            if markers and off <= markers[-1]:
                errors.append(f"MARKER_{n} at progress {off:.2f} does not come after MARKER_{n - 1}")
            markers.append(_r(off))
            n += 1
        if not markers:
            errors.append("no MARKER_0 empty in COURSE")
        door = _course("DOOR")
        if door is None:
            errors.append("no DOOR empty in COURSE")
        else:
            door_progress = _r(polyline_offset(pts, tuple(door.matrix_world.translation)))
    if version == 2:   # every block runs, so one refusal lists every defect
        materials, material_errors = material_records()
        box_material, box_errors = box_materials(play)
        lights, light_errors = light_records(top)
        nodes, node_errors = node_records()
        fade, fade_errors = fade_record()
        glare, glare_errors = glare_record()
        errors += material_errors + box_errors + light_errors + node_errors + fade_errors + glare_errors
        errors += _open_errors(records, play) + _see_through_errors(play, materials)
    if errors:
        raise ExportError("\n  ".join(errors))
    boxes = []
    for name, r in records:
        rec = sidecar_box(name, r, bool(play[name.rsplit("_", 1)[0]].get("solid", 0)), top)
        if version == 2:
            rec["material"] = box_material[name]
        boxes.append(rec)
    sidecar = {"version": version, "place": place, "frame": "godot", "boxes": boxes, "path": path,
               "spawn": to_godot(sp, top), "markers": markers}
    if door_progress is not None:   # absent, not null, for a place with no line
        sidecar["door_progress"] = door_progress
    sidecar["fall_y"] = derive_fall_y(records, top)
    sidecar["fall_depth"] = FALL_DEPTH
    if version == 2:
        sidecar["pattern_frame"] = {"origin": to_godot((0, 0, 0), top), "axes": PATTERN_AXES}
        sidecar["materials"] = materials
        sidecar.update(lights=lights, nodes=nodes, fade=fade, glare=glare)
    return top, sidecar


def export_glb(path, top):
    """Bake the Godot frame into the scene and write the glb. Leaves the scene moved: never save after."""
    turn = Matrix(((-1, 0, 0, 0), (0, -1, 0, 0), (0, 0, 1, -top), (0, 0, 0, 1)))
    keep = {o for c in EXPORTED for o in bpy.data.collections[c].all_objects}
    root = bpy.context.scene.collection
    for c in list(root.children):   # collections become glb nodes: only the exported ones stay linked
        if c.name not in EXPORTED:
            root.children.unlink(c)
    for o in bpy.context.scene.objects:
        o.select_set(o in keep)
        for key in ("wid_boxes", "wid_origin", "wid_explicit"):   # Blender-frame records: the sidecar has them
            if key in o:
                del o[key]
    for block in (bpy.context.scene, *bpy.data.materials):   # as are the material records
        for key in ("wid_sidecar", "wid_material"):
            if key in block:
                del block[key]
        block.update_tag()   # the glb reads evaluated copies, and dropping a prop does not refresh them
    for o in bpy.context.scene.objects:
        if o.parent is None:
            o.matrix_world = turn @ o.matrix_world
    bpy.context.view_layer.update()
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True,
                              export_extras=True, export_hierarchy_full_collections=True,
                              export_lights=False, export_cameras=False)


def export_main():
    place = os.path.splitext(os.path.basename(bpy.data.filepath))[0]
    try:
        bpy.context.view_layer.update()
        roles, erod_role = read_roles(os.path.join(REPO, "scripts", "logic", "course_decl.gd"))
        play = {o.name: o for o in bpy.data.collections["PLAY"].all_objects}
        errors = validate_play(play.values(), roles, erod_role)
        if errors:
            raise ExportError("\n  ".join(errors))
        records = [(f"{o.name}_{i}", r) for o in play.values() if "wid_boxes" in o
                   for i, r in enumerate(json.loads(o["wid_boxes"]))]
        top, sidecar = build_sidecar(place, play, records)
    except ExportError as exc:
        raise SystemExit(f"EXPORT FAILED {place}:\n  {exc}")
    glb = os.path.join(REPO, "assets", "course", place + ".glb")
    side = os.path.join(REPO, "data", "course", place + ".json")
    os.makedirs(os.path.dirname(glb), exist_ok=True)
    os.makedirs(os.path.dirname(side), exist_ok=True)
    export_glb(glb, top)   # the glb first: a failed glb never leaves a fresh sidecar by a stale one
    with open(side, "w", encoding="utf-8", newline="\n") as f:
        json.dump(sidecar, f, indent=1)
        f.write("\n")
    print("EXPORTED", place, "boxes", len(sidecar["boxes"]), "markers", len(sidecar["markers"]), "top", top)
