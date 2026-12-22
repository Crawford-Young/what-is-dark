"""Writes tests/fixtures/zone/fade_reference.json: what Blender itself does with the per-loop fade
(#24), the expected values of tests/unit/test_loop_fade.gd and scripts/dev/shader_check.gd.

  blender -b --factory-startup --python-exit-code 1 --python art/course/build/fade_fixture.py

Run it again after any change to wid_common's fade numbers, _fade_group or apply_loop. It builds a small
place with wid_common's own functions, exports its lights, nodes and fade records with export.py, then
at every loop records what apply_loop() left on each object, and has Cycles evaluate the WID_Fade group
itself (noise, clamps, HSV and all) at fixed points: a surface emits the group's outputs, one sample a
pixel, and a second render of the same pixels emits their positions."""
import json
import os

import bpy

BUILD = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(BUILD, "..", "..", "..", "tests", "fixtures", "zone", "fade_reference.json")
for part in ("wid_common.py", "export.py"):
    exec(open(os.path.join(BUILD, part)).read(), globals())

COLOR = (0.42, 0.2, 0.07)
EMISSION = 2.0
GRID = 8           # surface samples a side, per case and loop
COVER_GRID = 256   # noise samples a side for the share of a wall the holes take
SPAN = 80.0        # metres a side of the sampled plane; the core ends inside it
EXR = os.path.join(bpy.app.tempdir, "fade_fixture.exr")

reset_scene("FadeFixture")
sc = bpy.context.scene
set_core(-30.0, 25.0)
sc["wid_exposure0"] = -0.6
sc.render.engine = "CYCLES"
sc.cycles.device, sc.cycles.samples, sc.cycles.seed = "CPU", 1, 7
sc.cycles.use_denoising = sc.cycles.use_adaptive_sampling = sc.render.use_compositing = False
sc.cycles.pixel_filter_type = "BOX"
sc.render.resolution_percentage = 100
sc.render.image_settings.file_format = "OPEN_EXR"
sc.render.image_settings.color_depth = "32"
sc.render.filepath = EXR


def tagged(name, **props):
    """An exported object that carries the fade's props."""
    ob = bpy.data.objects.new(name, bpy.data.meshes.new(name))
    coll("DRESS").objects.link(ob)
    for key, v in props.items():
        ob[key] = v
    return ob


tagged("Plain")
tagged("Gone0", gone_at=0)
tagged("Gone3", gone_at=3)
tagged("Gone5", gone_at=5)
tagged("Solid", solid=1.0)
tagged("PanelKept", light_r=1.0, dominant=True)
tagged("PanelHalf", light_r=0.5)
tagged("Unlit", dominant=True)   # dominant with no light_r: apply_loop gives it no gain
area_lamp("Kept", (0, 0, 20), (4.0, 2.0), 900.0, (0.5, 0.7, 1.0), keep=True)
point_lamp("Bulb", (0, 0, 10), 45.0, (1.0, 0.5, 0.15), radius=0.35)["light_r"] = 0.4
point_lamp("OnTheLine", (0, 0, 10), 45.0, (1, 1, 1))["light_r"] = DEAD[3]   # light_r < dead is strict
practical = material("Practical", COLOR, emission=EMISSION, practical=True)
glow = material("Glow", COLOR, emission=EMISSION)

# the sampled plane: the WID_Fade group's outputs as light
half = SPAN / 2
me = bpy.data.meshes.new("Sampled")
me.from_pydata([(-half, -half, 0), (half, -half, 7), (half, half, 7), (-half, half, 0)], [], [(0, 1, 2, 3)])
plane = bpy.data.objects.new("Sampled", me)
sc.collection.objects.link(plane)
cam = bpy.data.objects.new("Above", bpy.data.cameras.new("Above"))
cam.data.type, cam.data.ortho_scale, cam.location = "ORTHO", SPAN * 0.98, (0, 0, 50)
sc.collection.objects.link(cam)
sc.camera = cam
for link in [k for k in sc.world.node_tree.links if k.to_socket.name == "Volume"]:
    sc.world.node_tree.links.remove(link)   # no haze between the camera and the numbers
probe = bpy.data.materials.new("Probe")
probe.use_nodes = True
N, L = probe.node_tree.nodes, probe.node_tree.links
N.clear()
surface = N.new("ShaderNodeEmission")
L.new(surface.outputs[0], N.new("ShaderNodeOutputMaterial").inputs["Surface"])
fade = N.new("ShaderNodeGroup")
fade.node_tree = bpy.data.node_groups["WID_Fade"]
fade.inputs["Color"].default_value = (*COLOR, 1)
fade.inputs["Emission"].default_value = EMISSION
geo = N.new("ShaderNodeNewGeometry")
hole = N.new("ShaderNodeTexNoise")
edge = N.new("ShaderNodeTexNoise")
for node, settings in ((hole, fade_lengths()["hole_noise"]), (edge, fade_lengths()["edge_noise"])):
    for key, v in settings.items():
        node.inputs[key.title()].default_value = v
    L.new(geo.outputs["Position"], node.inputs["Vector"])
pair = N.new("ShaderNodeCombineColor")
me.materials.append(probe)


def shot(size, *sockets):
    """The pixels of one render: an RGB socket, or up to three float sockets packed in one."""
    if len(sockets) == 1:
        L.new(sockets[0], surface.inputs["Color"])
    else:
        for link in [k for s in pair.inputs for k in s.links]:
            L.remove(link)
        for i, socket in enumerate(sockets):
            L.new(socket, pair.inputs[i])
        L.new(pair.outputs[0], surface.inputs["Color"])
    sc.render.resolution_x = sc.render.resolution_y = size
    bpy.ops.render.render(write_still=True)
    im = bpy.data.images.load(EXR)
    im.colorspace_settings.name = "Non-Color"
    px = im.pixels[:]
    bpy.data.images.remove(im)
    return [[round(v, 6) for v in px[i:i + 3]] for i in range(0, len(px), 4)]


bpy.context.view_layer.update()
records = {}
for key, (found, errors) in (("lights", light_records(0.0)), ("nodes", node_records()), ("fade", fade_record())):
    if errors:
        raise ExportError("\n".join(errors))
    records[key] = found
points = shot(GRID, geo.outputs["Position"])
noises = shot(GRID, hole.outputs["Fac"], edge.outputs["Fac"], edge.outputs["Fac"])
CASES = {"plain": {}, "memory": {"memory": 1.0}, "solid": {"solid": 1.0}, "dead": {"dead": 1.0}, "gain": {"gain": 1.8}}
loops = []
for n in range(PLATEAU_LOOP + 1):
    apply_loop(n)
    state = {
        "exposure_stops": sc.view_settings.exposure,
        "lamps": {o.name: {"hidden": o.hide_render, "watts": o.data.energy} for o in bpy.data.objects if o.type == "LIGHT"},
        "nodes": {r["name"]: {"hidden": bpy.data.objects[r["name"]].hide_render,
                              "dead": bpy.data.objects[r["name"]].get("dead", 0.0),
                              "gain": bpy.data.objects[r["name"]].get("gain", 0.0)} for r in records["nodes"]},
        "emission": {m.name: next(k for k in m.node_tree.nodes if k.type == "GROUP").inputs["Emission"].default_value
                     for m in (practical, glow)},
        "surface": {},
    }
    for case, props in CASES.items():
        fade.inputs["Memory"].default_value = props.get("memory", 0.0)
        for key in ("solid", "dead", "gain"):
            plane[key] = props.get(key, 0.0)
        plane.update_tag()
        color = shot(GRID, fade.outputs["Color"])
        rest = shot(GRID, fade.outputs["Alpha"], fade.outputs["Emission"], fade.outputs["Emission"])
        state["surface"][case] = [[*c, a, e] for c, (a, e, _) in zip(color, rest)]
    loops.append(state)
cover = [v[0] for v in shot(COVER_GRID, hole.outputs["Fac"], hole.outputs["Fac"], hole.outputs["Fac"])]
json.dump({
    "about": "written by art/course/build/fade_fixture.py; do not edit",
    "blender": bpy.app.version_string, **records, "color": COLOR, "emission": EMISSION, "cases": CASES,
    "points": points, "noise": [v[:2] for v in noises], "loops": loops,
    "cover": {"grid": COVER_GRID, "corner": [-half * 0.98, -half * 0.98], "span": SPAN * 0.98,
              "z": [0.0, 7.0], "half": half, "share_under": [sum(v < h for v in cover) / len(cover) for h in HOLES],
              "mean": sum(cover) / len(cover)},
}, open(OUT, "w"), separators=(",", ":"))
print("WROTE", os.path.normpath(OUT))
