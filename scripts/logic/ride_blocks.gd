class_name RideBlocks
extends RefCounted
## What a recording of the first course with blocks (`SliceBlocks`) says about each spacing: every
## try at the gap, jump by jump (#17). The spacing is the `station` column of the row the rider
## left the near floor on. It can't tell what the rider saw.

const Course := preload("res://scripts/slice_blocks.gd")
const BACK := "went back"
const _ID := "first-course-blocks"


## {"tries": every try in order, "unnamed": the station of each one no spacing was named for}.
## A try starts where the rider goes over the near lip and ends when they stand past the gap or
## back on the near floor, or something puts them elsewhere.
static func tries(table: RideTable) -> Dictionary:
	var labs := {}
	var trails := {}
	for spacing: Array in Course.SPACINGS:
		labs[spacing[0]] = _lab(spacing)
		trails[spacing[0]] = RideTrail.new(table, labs[spacing[0]].place)
	var trail: RideTrail = trails.values()[0]
	var resets := {}
	for reset: Dictionary in trail.resets:
		resets[reset["row"]] = reset["kind"]
	var all: Array[Dictionary] = []
	var unnamed: Array[String] = []
	var behind := -1  ## the last row behind the lip, -1 when the rider has not just been there
	var floor_row := -1  ## and the last one stood on
	var open := {}
	for i in table.size:
		var at := trail.at(i)
		var progress := -at.z
		var on_floor := table.number("on_floor", i) > 0.0 and at.y > -0.1
		var station := table.text("station", i)
		var near := at.y > -0.1 and progress <= Course.NEAR_LIP + (RidePlace.FOOT if on_floor else 0.0)
		# A gap in the ticks is missing rows, whether or not the trail takes it for a reset.
		if i > 0 and not resets.has(i) \
				and table.number("tick", i) - table.number("tick", i - 1) > 1.0:
			resets[i] = RideTrail.UNCLEAR
		if resets.has(i):
			var kind: String = resets[i]
			# Rows went missing between the near floor and the far side of the lip.
			if open.is_empty() and kind == RideTrail.UNCLEAR and behind >= 0 and not near \
					and progress < Course.LANDING_TO:
				open = _start(table, i, behind, floor_row, labs, unnamed)
			if not open.is_empty():
				_finish(open, i - 1, _how_of(kind), labs, trails, all)
			open = {}
			behind = -1
			floor_row = -1
		if not open.is_empty():
			var far: float = -labs[open["spacing"]].lanes[0]["far"]
			var how := ""
			var last := i
			if station != open["spacing"]:
				how = RideLab.UNCLEAR if progress < far or at.y < -0.1 else RideGate.CROSSED
				last = i - 1
			elif on_floor and progress >= far - RidePlace.FOOT:
				how = RideGate.CROSSED
			elif on_floor and near:
				how = BACK
			if how:
				_finish(open, last, how, labs, trails, all)
				open = {}
		if not open.is_empty():
			continue
		if near:
			behind = i
			floor_row = i if on_floor else floor_row
		elif behind >= 0 and progress > Course.NEAR_LIP \
				and (progress > Course.NEAR_LIP + RidePlace.FOOT or at.y < -0.1):
			open = _start(table, i, behind, floor_row, labs, unnamed)
			behind = -1
			floor_row = -1
		elif on_floor or progress <= Course.NEAR_LIP:  # or off the near floor's side
			behind = -1
			floor_row = -1
	if not open.is_empty():
		_finish(open, table.size - 1, RideLab.UNFINISHED, labs, trails, all)
	return {"tries": all, "unnamed": unnamed}


static func lines(trail: RideTrail) -> Array[String]:
	var said: Array[String] = []
	if not trail.table.has("station"):
		said.append("This recording does not say which spacing stood (it has no station column), "
			+ "so the tries at the stepping blocks are not read.")
		said.append_array(RideLaps.lines(trail))
		return said
	var found := tries(trail.table)
	var all: Array = found["tries"]
	said.append(_headline(all))
	var untold := false
	for spacing: Array in Course.SPACINGS:
		var here := all.filter(
			func(one: Dictionary) -> bool: return one["spacing"] == spacing[0])
		if here.is_empty():
			continue
		said.append("%s: %s. %s. %s" % [
			spacing[0], RideGate.counts(here), RideGate.jumps(here), _paces(here)])
		for i in here.size():
			var one: Dictionary = here[i]
			said.append("  Try %d (loop %d) %s: %s." % [i + 1, one["loop"], one["how"],
				RideGate.path(one["trail"], one["lab"], one, true)])
			untold = untold or (one["how"] != RideGate.CROSSED and one["stops"].size() == 1)
	if untold:
		said.append(RideGate.UNTOLD)
	var unnamed: Array = found["unnamed"]
	if not unnamed.is_empty():
		said.append("The rider went over the lip %s on rows that name no spacing (station \"%s\"): "
			% ["once" if unnamed.size() == 1 else "%d times" % unnamed.size(), unnamed[0]]
			+ "counted in none.")
	said.append_array(RideLaps.lines(trail))
	return said


## The course as the gate lab's reader knows a lane: the floor before the gap, the blocks of one
## spacing, the floor after. How wide the two floors are is not asked.
static func _lab(spacing: Array) -> RideLab:
	var lab := RideLab.new()
	lab.place = RidePlace.for_ride(_ID)
	lab.radius = RidePlace.FOOT
	var thick: float = Course.GateLab.BLOCK_THICKNESS
	var seq := BlockSeq.new(
		spacing[2], spacing[1], 0.0, Vector3(Course.GateLab.BLOCK_WIDTH, thick, spacing[3]))
	var lip := -Course.NEAR_LIP
	var far := lip - seq.void_length()
	var blocks: Array[String] = []
	for centre: Vector3 in seq.centres():
		blocks.append("Block%d" % blocks.size())
		lab.place.boxes.append(
			{"name": blocks[-1], "center": Vector3(0, 0, lip) + centre, "size": seq.block_size})
	for floor_box: Array in [["Near", -Course.HANDOFF_FROM, lip], ["Far", far, -Course.LANDING_TO]]:
		lab.place.boxes.append({"name": floor_box[0],
			"center": Vector3(0, -thick / 2.0, (floor_box[1] + floor_box[2]) / 2.0),
			"size": Vector3(INF, thick, floor_box[1] - floor_box[2])})
	lab.lanes.append({"label": spacing[0], "kind": "blocks", "x": 0.0, "lip": lip, "far": far,
		"blocks": blocks, "start": "Near", "floor": "Far"})
	return lab


static func _start(
	table: RideTable, row: int, behind: int, floor_row: int, labs: Dictionary,
	unnamed: Array[String]
) -> Dictionary:
	var station := table.text("station", row)
	if not labs.has(station):
		unnamed.append(station)
		return {}
	# Never stood on: they came in through the air, and the last row before the lip has the speed.
	return {"spacing": station, "takeoff": floor_row if floor_row >= 0 else behind - 1,
		"loop": int(table.number("loop", behind))}


static func _how_of(kind: String) -> String:
	match kind:
		RideTrail.FALL:
			return RideLab.FELL
		RideTrail.CATCH:
			return RideLab.CAUGHT
		RideTrail.UNCLEAR:
			return RideLab.UNCLEAR
	return RideLab.AGAIN


## Reads the stops of a try from the take-off to `row`, its last, and keeps it.
static func _finish(
	open: Dictionary, row: int, how: String, labs: Dictionary, trails: Dictionary,
	all: Array[Dictionary]
) -> void:
	var lab: RideLab = labs[open["spacing"]]
	var trail: RideTrail = trails[open["spacing"]]
	var lane: Dictionary = lab.lanes[0]
	var left := clampi(open["takeoff"] + 1, 0, row)
	var run := {"from": left, "to": row}
	var stops: Array = [{"at": 0, "stood": 0.0, "off": trail.speed(left),
		"jumped": trail.table.number("vy", left) > 0.0, "left": left}]
	stops.append_array(RideGate.stops(trail, run, lane))
	if how == BACK and stops.all(func(stop: Dictionary) -> bool: return stop["at"] == 0):
		return  # A look over the edge, or a jump out and back: no try.
	var down := -1
	if how != RideGate.CROSSED and how != BACK and how != RideLab.CAUGHT:
		down = lab.went_down(trail, run)
	open.merge({"how": RideLab.FELL if down >= 0 else how, "lane": lane, "lab": lab, "trail": trail,
		"stops": stops, "down": down, "row": row})
	open["ended"] = RideGate.last_jump(trail, lab, lane, stops, row, down)
	all.append(open)


static func _headline(all: Array) -> String:
	if all.is_empty():
		return "No try at the stepping blocks: there is nothing to say about the spacings."
	var said := PackedStringArray()
	for spacing: Array in Course.SPACINGS:
		var speeds: Array[float] = []
		var crossed := 0
		for one: Dictionary in all:
			if one["spacing"] == spacing[0]:
				speeds.append(one["stops"][0]["off"])
				crossed += int(one["how"] == RideGate.CROSSED)
		if speeds.is_empty():
			said.append("%s not tried" % spacing[0])
			continue
		speeds.sort()
		var half := speeds.size() / 2
		var median := speeds[half] if speeds.size() % 2 == 1 \
			else (speeds[half - 1] + speeds[half]) / 2.0
		said.append("%s crossed %d of %s, median %.1f m/s at take-off" % [
			spacing[0], crossed, "1 try" if speeds.size() == 1 else "%d tries" % speeds.size(),
			median])
	return "Stepping blocks: %s." % "; ".join(said)


## How the rider went on from the blocks: off again at once, or after time on them.
static func _paces(here: Array) -> String:
	var hopped := 0
	var stepped := 0
	for one: Dictionary in here:
		var far: int = one["lane"]["blocks"].size() + 1
		for stop: Dictionary in one["stops"]:
			if stop["at"] > 0 and stop["at"] < far and stop["jumped"]:
				var hop := RideGate.is_hop(stop)
				hopped += int(hop)
				stepped += int(not hop)
	return "Off the blocks: %d hopped, %d after steps." % [hopped, stepped]
