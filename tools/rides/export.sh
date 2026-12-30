#!/bin/sh
# just export-rides — builds the rides download (issue #26) into build/<folder>.
# usage: export.sh [preset] [folder] [program]
# Godot reads presets only from the project root, where export_presets.cfg is each developer's own
# and gitignored. So this one is copied in for the export, and whatever was there comes back after.
set -eu

preset="${1:-Rides Windows}"
folder="${2:-what-is-dark-rides-windows}"
program="${3:-WhatIsDarkRides.exe}"
godot="${GODOT:-godot}"

cd "$(dirname "$0")/../.."
out="build/$folder"
log="build/$folder.log"
own="export_presets.cfg"
aside=".godot/export_presets.cfg.aside"

if [ -e "$aside" ]; then
	echo "error: $aside is a preset an interrupted run left there; move it back to $own first" >&2
	exit 1
fi

mkdir -p "$out" .godot
touch build/.gdignore  # or Godot imports its own output
rm -f "$out"/*

restore() {
	rm -f "$own"
	if [ -e "$aside" ]; then mv "$aside" "$own"; fi
}
if [ -e "$own" ]; then mv "$own" "$aside"; fi
trap restore EXIT
trap 'exit 1' INT TERM HUP
cp tools/rides/export_presets.cfg "$own"

status=0
"$godot" --headless --verbose --path . --export-release "$preset" "$out/$program" >"$log" 2>&1 ||
	status=$?
"$godot" --headless --path . -s tools/rides/write_texts.gd -- "$out" >>"$log" 2>&1 || status=$?

# An export can exit 0 and be broken, so the log and the files are read too.
if grep -E "ERROR:|WARNING:|SCRIPT ERROR|Failed to load" "$log"; then status=1; fi
for file in "$program" "READ ME.txt" "GODOT LICENCE.txt"; do
	if [ ! -s "$out/$file" ]; then echo "error: no $out/$file" >&2; status=1; fi
done
if [ "$status" -ne 0 ]; then
	# What the engine still held when it stopped, by kind and by file, and how the export ended.
	grep -aoE "Leaked instance: [A-Za-z0-9_]+|Resource still in use: .*" "$log" |
		sort | uniq -c | sort -rn | head -n 100 >&2 || true
	tail -n 25 "$log" >&2
	echo "error: the export failed; the whole log is $log" >&2
	exit 1
fi
ls -l "$out"
