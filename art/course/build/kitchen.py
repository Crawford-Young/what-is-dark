"""Place 2, Busyness: the kitchen at night (docs/places.md section 2), at ant scale (#26).

Greybox stretch 1 (#26 step 3): ~730 m of plain boxes at 100x (reset_scene scale=100: counter 90 m,
chair seat 45 m, table 75 m), ridden for scale feel before the full ~2.8 km route is built. No
dressing: the dressed 10x kitchen is kitchen_look.py, for the dressing step to mine.

Run in background Blender against art/course/02-kitchen.blend (run.py). Blender frame, metres: the
route starts at the school door seam and runs down -y; export.py turns it into Godot's
(-bx, bz - top, by), top = the rug the spawn stands on.

The route is three straight legs joined by two 90 degree turns:
1. -y on the floor. A rug runs from the school door (the spawn); a crack opens across it (3 m at
   loop 0, 7.5 m at plateau). Beside the counter the rug ends at a 36 m gap in the floor tiles: a
   barrier, wider than the 26.77 m top-speed reach flat, and wider than that reach off the rug's
   4 m drop (34.9 m at 35.45 m/s). The only way over is a wall ride on the cupboard doors. The
   floor beyond sits 4 m lower (the rug's thickness), which the ride's sink needs: 36 m at 11 m/s
   sinks to 0.8 m over it. Turn left on that floor, round the pedal bin.
2. +x on the floor: a second crack, then a stair of stacked slabs (books, at dressing) up to the
   chair seat, 22 steps of 45/22 m, under the 2.51 m jump. Turn right on the seat, round
   the cereal box.
3. -y from the seat: a second stair, 15 steps of 2 m on a block standing against the chair, up to
   the table top; the door is near the table's far end.
The floor is fragments in the void (places.md): nothing but the route stands under you, so no leg
can be skipped across open floor. The bin and the box fill the inside of each turn from 7 m off the
line: windowed progress (+-10 m) can't see the next leg from further in, so a rider cutting wide
across an open corner would hold one progress value while the void reads a stall. Walls, ceiling, wall cupboards and fridge are visual context.
"""
import os

BUILD = globals().get("BUILD") or os.path.dirname(os.path.abspath(__file__))
exec(open(os.path.join(BUILD, "wid_common.py")).read(), globals())

SCALE = 100.0             # the place's scale against the school
FLOOR, RUG = 0.0, 4.0     # floor tile top; the rug on it (4 cm)
SLAB = 12.0               # a floor fragment's depth under its top: it reads as a cliff into the void
HW = 20.0                 # half the width of the floor path, either side of the line
BEVEL = 0.004             # school metres (x S = 0.4 m): edges read, flush seams stay flat
CRACK, CRACK_GROWTH = 3.0, 4.5    # a crack at loop 0, and what it grows by to plateau (7.5 m)

# leg 1: down -y at x = 0
RUG_END = -150.0          # the rug ends: the barrier's near lip
BARRIER = 36.0            # the gap in the floor tiles beside the counter
LANE = 8.0                # the ride lane: the strip of the lip beside the doors
CORNER1_Y = -250.0
# the counter on the rider's right (-x): its doors' faces stand flush with the path's edge
COUNTER_Y = (-122.0, -212.0)
DOOR_FACE, DOOR_T = -HW, 2.0
DOORS = [(-122.0, -141.5), (-142.5, -167.5), (-168.5, -193.5), (-194.5, -212.0)]  # <= 25 m, 1 m recesses
# leg 2: up +x at y = -250
STAIR_A = 110.0           # its first riser
SEAT_X = (248.0, 293.0)   # the chair seat, 45 m square, 45 m up
SEAT_Y = (-272.5, -227.5)
SEAT_TOP = 45.0
# leg 3: down -y at x = 270.5, the seat's middle
LEG3_X = 270.5
TABLE_EDGE = -374.5
TABLE_TOP = 75.0
LINE_END = -445.0
TREAD, LANDING, STAIR_W = 6.0, 12.0, 24.0
TURN_IN = 7.0             # the inside of a turn is floor this far off both lines, and no further
BIN, CEREAL = 24.0, 16.0  # the sides of the two blocks standing there: too wide to jump round


reset_scene("02_Kitchen", scale=SCALE)
bpy.context.scene["wid_sidecar"] = 2  # sidecar v2: Godot draws the records, not the glb's materials
set_core(-560.0, 12.0)

M = {
    "rug": material("Rug", (0.42, 0.12, 0.10), rough=0.9),
    "rug_lip": material("RugLip", (0.55, 0.20, 0.14), rough=0.9),
    "tile": material("FloorTile", (0.46, 0.45, 0.42), rough=0.4),
    "tile_lip": material("FloorTileLip", (0.58, 0.56, 0.52), rough=0.4),
    "counter": material("Counter", (0.55, 0.51, 0.42), rough=0.6),
    "door": material("CupboardDoor", (0.72, 0.67, 0.55), rough=0.35),
    "book_a": material("StairA", (0.20, 0.32, 0.45), rough=0.6),
    "book_b": material("StairB", (0.62, 0.55, 0.38), rough=0.6),
    "landing": material("StairLanding", (0.80, 0.78, 0.70), rough=0.6),
    "wood": material("ChairWood", (0.46, 0.31, 0.17), rough=0.55),
    "table": material("TableWood", (0.56, 0.40, 0.24), rough=0.5),
    "wall": material("WallPaint", (0.44, 0.38, 0.28), rough=0.8),
    "ceil": material("Ceiling", (0.6, 0.6, 0.58), rough=0.9),
    "upper": material("UpperCupboard", (0.66, 0.61, 0.50), rough=0.4),
    "fridge": material("FridgeEnamel", (0.80, 0.82, 0.83), rough=0.18),
    "dark": material("DoorDark", (0.12, 0.11, 0.10), rough=0.6),
    "bin": material("PedalBin", (0.62, 0.64, 0.66), rough=0.3),
    "bin_lid": material("PedalBinLid", (0.16, 0.16, 0.17), rough=0.5),
    "cereal": material("CerealBox", (0.74, 0.46, 0.16), rough=0.7),
    "school": material("SchoolDoor", (0.30, 0.42, 0.36), rough=0.5),
}


def box_of(lo, hi):
    """(centre, size) of the axis-aligned box from corner lo to corner hi."""
    return tuple((a + b) / 2 for a, b in zip(lo, hi)), tuple(b - a for a, b in zip(lo, hi))


def play(name, pieces, mats, bevel=BEVEL):
    """One PLAY object, ridden (solid): pieces = [(lo, hi, opts)], opts carrying the box's role
    and any erode / ride / flush, plus "mat" (an index into mats, default 0)."""
    bx = []
    for lo, hi, opts in pieces:
        opts = dict(opts)
        mi = opts.pop("mat", 0)
        bx.append((*box_of(lo, hi), mi, opts))
    ob = boxes_object(name, bx, mats, "PLAY", bevel=bevel)
    ob["solid"] = 1.0
    return ob


def dress(name, lo, hi, mat):
    """Visual context, no collider: nothing on the route can reach it."""
    return box(name, *box_of(lo, hi), mat, "DRESS")


# ---------------------------------------------------------------- leg 1: the rug, the counter, the barrier

rug_z = (-SLAB, RUG)
play("Rug0", [((-HW, -45.0, rug_z[0]), (HW, 12.0, rug_z[1]), {"role": "marker_floor", "flush": ("-y",)})],
     [M["rug"]])
# the first crack: Rug1's far edge recedes toward Rug0 (anchor +1 pins its +y edge)
play("Rug1", [((-HW, -75.0, rug_z[0]), (HW, -45.0, rug_z[1]),
               {"role": "floor", "erode": (1, 30.0 - CRACK_GROWTH, 1), "ride": False, "flush": ("+y",)})],
     [M["rug_lip"]])
play("Rug2", [((-HW, -130.0, rug_z[0]), (HW, -75.0 - CRACK, rug_z[1]),
               {"role": "marker_floor", "ride": False, "flush": ("-y",)})], [M["rug_lip"]])
# the barrier's near lip, split at the ride lane: RugEnd_0 by the doors launches the wall ride,
# RugEnd_1 is the rest of the lip, declared the barrier (one successor per box, one verb per span)
play("RugEnd", [((-HW, RUG_END, rug_z[0]), (-HW + LANE, -130.0, rug_z[1]),
                 {"role": "floor", "ride": False, "flush": ("+x", "+y")}),
                ((-HW + LANE, RUG_END, rug_z[0]), (HW, -130.0, rug_z[1]),
                 {"role": "floor", "ride": False, "flush": ("-x", "+y")})], [M["rug_lip"]])
# the far lip, 4 m down on the bare floor; the first turn stands on it
play("FloorB", [((-HW, -270.0, FLOOR - SLAB), (HW, RUG_END - BARRIER, FLOOR),
                 {"role": "marker_floor", "ride": False, "flush": ("+x",)})], [M["tile_lip"]])
# the inside of the first turn: a pedal bin, sunk into the floor so none of its faces lies on another
play("PedalBin", [((TURN_IN, CORNER1_Y + TURN_IN, FLOOR - 6.0),
                   (TURN_IN + BIN, CORNER1_Y + TURN_IN + BIN, 60.0), {"role": "prop", "ride": False})],
     [M["bin"]])
dress("PedalBinLid", (TURN_IN - 0.5, CORNER1_Y + TURN_IN - 0.5, 58.0),
      (TURN_IN + BIN + 0.5, CORNER1_Y + TURN_IN + BIN + 0.5, 66.0), M["bin_lid"])

# the counter: its body is a floor (its top is the worktop, ridden in later stretches), so its
# height never reads as wall; its doors are the ride walls, each <= 25 m, broken by 1 m recesses
# (the face steps back DOOR_T, past the 0.7 m ride rays) so the chain carries across them
play("Counter", [((-82.0, COUNTER_Y[1], -40.0), (DOOR_FACE - DOOR_T, COUNTER_Y[0], 90.0), {"role": "floor"})],
     [M["counter"]])
play("Doors", [((DOOR_FACE - DOOR_T, yb, -40.0), (DOOR_FACE, ya, 86.0), {"role": "ride_wall"}) for ya, yb in DOORS],
     [M["door"]])
# the wall behind the spawn, with the school's door in it at school scale. Solid only behind the
# rug, so the start has a back: the whole 420 m wall would join leg 2 by its far corners, where
# the leg's frame reads its width as one unbroken shell run. The rest stands over void, out of reach.
play("NearWall", [((-HW, 12.0, -40.0), (HW, 12.4, 240.0), {"role": "ride_wall"})], [M["wall"]], bevel=0.0)
dress("WallNearL", (-84.0, 12.0, -40.0), (-HW, 12.4, 240.0), M["wall"])
dress("WallNearR", (HW, 12.0, -40.0), (336.0, 12.4, 240.0), M["wall"])
dress("SchoolDoor", (-0.7, 11.85, RUG), (0.7, 12.0, RUG + 2.2), M["school"])

# ---------------------------------------------------------------- leg 2: the floor, the stair to the chair

leg2_y = (CORNER1_Y - HW, CORNER1_Y + HW)
play("FloorC", [((HW, leg2_y[0], FLOOR - SLAB), (60.0, leg2_y[1], FLOOR),
                 {"role": "marker_floor", "flush": ("-x", "+x")})], [M["tile"]])
# the second crack: FloorD's far edge recedes toward FloorC (anchor -1 pins its -x edge)
play("FloorD", [((60.0, leg2_y[0], FLOOR - SLAB), (90.0, leg2_y[1], FLOOR),
                 {"role": "floor", "erode": (0, 30.0 - CRACK_GROWTH, -1), "ride": False, "flush": ("-x",)})],
     [M["tile_lip"]])
play("FloorE", [((90.0 + CRACK, leg2_y[0], FLOOR - SLAB), (STAIR_A, leg2_y[1], FLOOR),
                 {"role": "marker_floor", "ride": False, "flush": ("+x",)})], [M["tile_lip"]])


def stair(rise, steps, landing_step, nose_of, slab_box):
    """Stacked slabs, each running from its nose to the stair's top end, so every step stands on
    the one below and none is a span (the audit reads a stacked slab as stacked geometry). The
    landing step (a 12 m tread) is a marker floor. No ride on the slabs' sides: stacked, they are a
    wall as long as the stair."""
    pieces = []
    for k in range(1, steps + 1):
        lo, hi = slab_box(nose_of(k), (k - 1) * rise, k * rise)
        role = "marker_floor" if k == landing_step else "floor"
        pieces.append((lo, hi, {"role": role, "ride": False, "mat": 2 if k == landing_step else k % 2}))
    return pieces


RISE_A = SEAT_TOP / 22


def nose_a(k):
    return STAIR_A + TREAD * (k - 1) if k <= 11 else STAIR_A + TREAD * 10 + LANDING + TREAD * (k - 12)


stair_y = (CORNER1_Y - STAIR_W / 2, CORNER1_Y + STAIR_W / 2)
BOOKS = [M["book_a"], M["book_b"], M["landing"]]


def slab_a(nose, z0, z1):   # +x stair: from its nose to the seat
    return (nose, stair_y[0], FLOOR + z0), (SEAT_X[0], stair_y[1], FLOOR + z1)


# what the stair stands on, no wider than the stair: a fall off its side is a fall, with no floor
# beside the climb to run along at an earlier progress
play("StairABase", [((STAIR_A, stair_y[0], FLOOR - SLAB), (SEAT_X[0], stair_y[1], FLOOR),
                     {"role": "floor", "ride": False, "flush": ("-x",)})], [M["book_b"]])
play("StairA", stair(RISE_A, 22, 11, nose_a, slab_a), BOOKS)

# the chair: seat, four legs, a spindle back on the far side (each spindle its own short wall,
# so the back never reads as one 45 m shell)
play("ChairSeat", [((SEAT_X[0], SEAT_Y[0], SEAT_TOP - 4.0), (SEAT_X[1], SEAT_Y[1], SEAT_TOP),
                    {"role": "marker_floor"})], [M["wood"]])
legs = [((x0, y0, -SLAB), (x0 + 4.0, y0 + 4.0, SEAT_TOP - 4.0), {"role": "prop"})
        for x0 in (SEAT_X[0], SEAT_X[1] - 4.0) for y0 in (SEAT_Y[0], SEAT_Y[1] - 4.0)]
play("ChairLegs", legs, [M["wood"]])
spindles = []
for j in range(5):
    cy = SEAT_Y[0] + 2.0 + j * (SEAT_Y[1] - SEAT_Y[0] - 4.0) / 4
    spindles.append(((SEAT_X[1] - 4.0, cy - 2.0, SEAT_TOP), (SEAT_X[1], cy + 2.0, 110.0), {"role": "prop"}))
play("ChairBack", spindles, [M["wood"]])

# the inside of the second turn: a cereal box, sunk into the seat and half a metre past its edges, so
# no ledge is left to stand on behind it
play("CerealBox", [((LEG3_X - TURN_IN - CEREAL, CORNER1_Y - TURN_IN - CEREAL, SEAT_TOP - 2.0),
                    (LEG3_X - TURN_IN, CORNER1_Y - TURN_IN, 82.0), {"role": "prop", "ride": False})],
     [M["cereal"]])

# ---------------------------------------------------------------- leg 3: the stair to the table


def nose_b(k):
    first = SEAT_Y[0] - TREAD   # a tread of run-up on the block before the first riser
    return first - TREAD * (k - 1) if k <= 8 else first - TREAD * 7 - LANDING - TREAD * (k - 9)


stair_x = (LEG3_X - STAIR_W / 2, LEG3_X + STAIR_W / 2)
# the block it stands on: level with the seat, so the seat hands straight on to it
play("StairBBase", [((stair_x[0], TABLE_EDGE, -SLAB), (stair_x[1], SEAT_Y[0], SEAT_TOP),
                      {"role": "floor", "ride": False})], [M["book_b"]])


def slab_b(nose, z0, z1):   # -y stair: from its nose to the table's edge
    return (stair_x[0], TABLE_EDGE, SEAT_TOP + z0), (stair_x[1], nose, SEAT_TOP + z1)


play("StairB", stair(2.0, 15, 8, nose_b, slab_b), BOOKS)
TABLE_X = (LEG3_X - 45.0, LEG3_X + 45.0)
TABLE_Y = (TABLE_EDGE - 160.0, TABLE_EDGE)
play("Table", [((TABLE_X[0], TABLE_Y[0], TABLE_TOP - 3.0), (TABLE_X[1], TABLE_Y[1], TABLE_TOP),
                {"role": "marker_floor"})], [M["table"]])
tlegs = [((x0, y0, -SLAB), (x0 + 6.0, y0 + 6.0, TABLE_TOP - 3.0), {"role": "prop"})
         for x0 in (TABLE_X[0], TABLE_X[1] - 6.0) for y0 in (TABLE_Y[0], TABLE_Y[1] - 6.0)]
play("TableLegs", tlegs, [M["table"]])

# ---------------------------------------------------------------- the room: visual context only

dress("WallFar", (-84.0, -560.4, -40.0), (336.0, -560.0, 240.0), M["wall"])
dress("WallLeft", (-84.4, -560.0, -40.0), (-84.0, 12.0, 240.0), M["wall"])
dress("WallRight", (336.0, -560.0, -40.0), (336.4, 12.0, 240.0), M["wall"])
dress("Ceiling", (-84.0, -560.0, 240.0), (336.0, 12.0, 244.0), M["ceil"])
dress("Uppers", (-84.0, COUNTER_Y[1], 145.0), (-49.0, COUNTER_Y[0], 215.0), M["upper"])
dress("Fridge", (-84.0, -540.0, FLOOR), (-14.0, -470.0, 180.0), M["fridge"])
dress("BackDoor", (130.0, -560.0, FLOOR), (220.0, -559.6, 210.0), M["dark"])

# ---------------------------------------------------------------- the course (exporter: spawn, line, markers, door)


def course_point(name, loc):
    e = bpy.data.objects.new(name, None)
    e.location = loc
    coll("COURSE").objects.link(e)
    return e


LINE = [(0.0, 0.0, RUG), (0.0, RUG_END, RUG), (0.0, RUG_END - BARRIER, FLOOR), (0.0, CORNER1_Y, FLOOR),
        (STAIR_A, CORNER1_Y, FLOOR), (nose_a(11), CORNER1_Y, 11 * RISE_A), (nose_a(12), CORNER1_Y, 11 * RISE_A),
        (SEAT_X[0], CORNER1_Y, SEAT_TOP), (LEG3_X, CORNER1_Y, SEAT_TOP),
        (LEG3_X, nose_b(1), SEAT_TOP), (LEG3_X, nose_b(8), SEAT_TOP + 16.0), (LEG3_X, nose_b(9), SEAT_TOP + 16.0),
        (LEG3_X, TABLE_EDGE, TABLE_TOP), (LEG3_X, LINE_END, TABLE_TOP)]
cu = bpy.data.curves.new("LINE", "CURVE")
cu.dimensions = "3D"
sp = cu.splines.new("POLY")
sp.points.add(len(LINE) - 1)
for p, c in zip(sp.points, LINE):
    p.co = (*c, 1)
coll("COURSE").objects.link(bpy.data.objects.new("LINE", cu))
course_point("SPAWN", (0.0, 0.0, RUG + 1.0))   # the player stands 1 m up, as respawns do
# about 75 m apart, each on a wide marker_floor that never erodes, never within a metre of its edge
MARKERS = [(0.0, 0.0, RUG), (0.0, -95.0, RUG), (0.0, -205.0, FLOOR), (35.0, CORNER1_Y, FLOOR),
           (100.0, CORNER1_Y, FLOOR), ((nose_a(11) + nose_a(12)) / 2, CORNER1_Y, 11 * RISE_A),
           (SEAT_X[0] + 10.0, CORNER1_Y, SEAT_TOP), (LEG3_X, (nose_b(8) + nose_b(9)) / 2, SEAT_TOP + 16.0),
           (LEG3_X, -400.0, TABLE_TOP)]
for k, m in enumerate(MARKERS):
    course_point(f"MARKER_{k}", m)
course_point("DOOR", (LEG3_X, LINE_END + 10.0, TABLE_TOP))

apply_loop(0)
bpy.ops.wm.save_mainfile()
result = {"objects": len(bpy.data.objects), "line_points": len(LINE), "markers": len(MARKERS)}
