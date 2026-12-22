extends "res://tests/fixtures/zone/fixture_zone.gd"
## The fixture zone on the v2 sidecar (issue #24): the same course, its art carrying materials by
## name. `art` and `sidecar` are static because a zone builds in `_init`, before a test could set a property; a
## test that changes one restores it.

const ART := "res://tests/fixtures/zone/art_v2.tscn"
## One surface with a material that has no record, one with no material at all.
const UNKNOWN_ART := "res://tests/fixtures/zone/art_v2_unknown.tscn"
## `Wall` wears the haze on its second surface.
const MIXED_HAZE_ART := "res://tests/fixtures/zone/art_v2_mixed_haze.tscn"
const SIDECAR_V2_PATH := "res://tests/fixtures/zone/sidecar_v2.json"
## `sidecar_v2.json` with a frame that repeats an axis.
const BAD_AXES_PATH := "res://tests/fixtures/zone/sidecar_v2_bad_axes.json"

static var art := ART
static var sidecar := SIDECAR_V2_PATH


func _sidecar_path() -> String:
	return sidecar


func _art_path() -> String:
	return art
