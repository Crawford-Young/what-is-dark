extends "res://tests/fixtures/zone/fixture_zone.gd"
## The fixture zone on the v2 sidecar (issue #24): the same course, its art carrying materials by
## name. `art` is static because a zone builds in `_init`, before a test could set a property; a
## test that changes it restores `ART`.

const ART := "res://tests/fixtures/zone/art_v2.tscn"
## One surface with a material that has no record, one with no material at all.
const UNKNOWN_ART := "res://tests/fixtures/zone/art_v2_unknown.tscn"
const SIDECAR_V2_PATH := "res://tests/fixtures/zone/sidecar_v2.json"

static var art := ART


func _sidecar_path() -> String:
	return SIDECAR_V2_PATH


func _art_path() -> String:
	return art
