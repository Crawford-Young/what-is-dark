class_name RideEntries
extends RefCounted
## The rides in the rides download (issue #26), in the order they are listed: what each one is,
## what to judge on it and which keys it has. Plain data; `RidesMenu` shows it and
## `tools/rides/write_texts.gd` prints it into the download's READ ME.

## Keys every ride shares, as [key, what it does]. The game's own are `project.godot`'s `[input]`
## and `Player.mouse_mode_after`; the way back is `RideSession.BACK_KEY`.
const COMMON_KEYS: Array[Array] = [
	["W A S D", "move"],
	["Mouse", "look"],
	["Space", "jump, and kick off a wall"],
	["Q (hold)", "look behind you"],
	["Backspace", "back to this list"],
	["Esc", "free the mouse"],
	["Left click", "take the mouse back"],
]

const RECORDINGS_NOTE := (
	"Every ride is written to two files on this computer: your position and speed and, where there is a"
	+ " dark, how close it is; and (_frames) how long each frame took, with your graphics card and"
	+ " screen. No name, nothing is sent anywhere. With what you thought of the ride, please send both."
)

const WINDOWS_FOLDER := "%APPDATA%\\Godot\\app_userdata\\What Is Dark\\rides"


## `id` names the ride's recordings, so it must be safe in a file name.
static func all() -> Array[Dictionary]:
	return [
		{
			"id": "first-course-blocks",
			"title": "The first course, with blocks",
			"scene": "res://scenes/slice_blocks.tscn",
			"judge": (
				"At 600 m, click the yellow Target over the gap for stepping blocks; B changes the "
				+ "spacing. Which of the three suits a lap best? Possible without bunny hops?"
			),
			"keys": "L: next loop    B: next spacing    Left click on the target: open",
		},
		{
			"id": "kitchen",
			"title": "The kitchen",
			"scene": "res://scenes/kitchen.tscn",
			"judge": (
				"Do you feel ant-sized? Is the wall ride over the big gap hard but repeatable?"
				+ " Do the stairs suit your jump rhythm? Is loop 5 too dark?"
				+ " One lap is about 70 seconds."
			),
			"keys": "L: next loop",
		},
		{
			"id": "kitchen-dressed",
			"title": "The kitchen, dressed",
			"scene": "res://scenes/kitchen_look.tscn",
			"judge": "Do the lamps and the fade look right as the loops go up? Does it run smoothly?",
			"keys": "L: next loop",
		},
		{
			"id": "gate-lab",
			"title": "Gate lab",
			"scene": "res://scenes/gate_lab.tscn",
			"judge": (
				"The last three lanes are the stepping blocks (BLOCKS-3, -5, -6): press P one to"
				+ " three times. Are the jumps well spaced? Can you read the far blocks in time?"
			),
			"keys": "N / P: next / previous lane    R: restart    Left click on the target: open",
		},
		{
			"id": "surf-lab",
			"title": "Surf lab",
			"scene": "res://scenes/surf_lab.tscn",
			"judge": (
				"Are the rounded joins (lanes AR and BR) better to ride than the sharp ones"
				+ " (A and B)? It starts at A; N goes on to B, then AR, then BR, six lanes each."
			),
			"keys": "N / P: next / previous lane",
		},
		{
			"id": "obstacle-lab",
			"title": "Obstacle lab",
			"scene": "res://scenes/obstacle_lab.tscn",
			"judge": "Can you read the openings at speed?",
			"keys": "N / P: next / previous start    R: restart",
		},
		{
			"id": "pursuit-lab",
			"title": "Pursuit lab",
			"scene": "res://scenes/pursuit_lab.tscn",
			"judge": "When the dark catches you, does it feel fair?",
			"keys": "N / P: next / previous start    R: restart    0 / 2 / 5: pick the loop",
		},
		{
			"id": "first-course",
			"title": "The first course",
			"scene": "res://scenes/slice.tscn",
			"judge": (
				"Ride past the start and look back at the dark. Fall on loop 1 and on loop 5."
				+ " Is the dark fair, and is the respawn quick enough?"
			),
			"keys": "L: next loop",
		},
	]


## The download's READ ME.
static func read_me() -> String:
	var lines: Array[String] = [
		"WHAT IS DARK - RIDES", "",
		"Run WhatIsDarkRides.exe. Windows warns because the program is not signed:",
		"More info, then Run anyway.",
		"Pick a ride with the mouse, or with the arrow keys and Enter.", "",
		"KEYS IN EVERY RIDE",
	]
	for key in COMMON_KEYS:
		lines.append("  %s %s" % [str(key[0]).rpad(12), key[1]])
	lines.append_array(["", "RIDES"])
	var number := 0
	for entry in all():
		number += 1
		lines.append_array([
			"%d. %s" % [number, entry["title"]], "   %s" % entry["judge"], "   %s" % entry["keys"], "",
		])
	lines.append_array(["RECORDINGS", RECORDINGS_NOTE, WINDOWS_FOLDER, ""])
	return "\n".join(lines)
