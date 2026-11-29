#!/bin/sh
# Scores the instructor against recorded flights: tools/score_recordings.sh [csv...]
# (default: every recording in recordings/).
cd "$(dirname "$0")/.." || exit 1
GODOT="${GODOT:-flatpak run org.godotengine.Godot}"
if [ "$#" -eq 0 ]; then set -- recordings/*.csv; fi
FILES=""
for f in "$@"; do FILES="$FILES $(realpath "$f")"; done
$GODOT --headless --path . --fixed-fps 120 -s res://tools/replay.gd -- --score $FILES 2>&1 \
	| grep -v -e 'leaked at exit' -e 'RID allocations' -e '^$' -e '^Godot Engine'
