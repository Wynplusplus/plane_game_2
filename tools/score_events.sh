#!/bin/sh
# Replays the moments around reported problems in recordings: 2.5 s before to 1.5 s after.
# Usage: tools/score_events.sh recordings/x.csv:3.8 recordings/y.csv:14.3 ...
cd "$(dirname "$0")/.." || exit 1
GODOT="${GODOT:-flatpak run org.godotengine.Godot}"
ARGS=""
for a in "$@"; do f="${a%:*}"; t="${a##*:}"; ARGS="$ARGS $(realpath "$f"):$t"; done
$GODOT --headless --path . --fixed-fps 120 -s res://tools/replay.gd -- --events $ARGS 2>&1 \
	| grep -v -e 'leaked at exit' -e 'RID allocations' -e '^$' -e '^Godot Engine'
