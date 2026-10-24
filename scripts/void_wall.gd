class_name VoidWall
extends Node3D
## Visual only: a featureless black sheet standing at the void's progress
## point on the course path. Never a creature (spec §2).
##
## `Course` places it each frame on the line's PLAN heading (#26), so it always stands upright —
## a climb straight up has no plan heading and keeps the leg before it — and sizes it per place.

@onready var _sheet: MeshInstance3D = $Sheet


## Stands the sheet at `pos`, its face looking down the level direction `heading`.
func place(pos: Vector3, heading: Vector3) -> void:
	global_position = pos
	look_at(pos + heading, Vector3.UP)


## Sizes the sheet to the place: `size` is width x height x depth in metres, the face at the
## void's point and the box running `size.z` behind it; `below` is how far under the line's point
## it reaches. The mesh is a private copy — `void_wall.tscn`'s is shared by every instance.
func size_sheet(size: Vector3, below: float) -> void:
	var box := (_sheet.mesh as BoxMesh).duplicate() as BoxMesh
	box.size = size
	_sheet.mesh = box
	_sheet.position = Vector3(0.0, size.y * 0.5 - below, size.z * 0.5)
