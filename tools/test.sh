#!/usr/bin/env bash
# Re-imports (refreshes the class_name cache) and runs the headless test suite.
# Usage: tools/test.sh [filter]   (GODOT=<binary> to use another Godot than the Flatpak)
# Exits non-zero if any test fails.
set -o pipefail
cd "$(dirname "$0")/.." || exit 1
GODOT="${GODOT:-flatpak run org.godotengine.Godot}"
$GODOT --headless --path . --import >/dev/null 2>&1
$GODOT --headless --path . --fixed-fps 120 -s res://tests/run_tests.gd -- "$@" 2>&1 \
	| grep -v -e 'leaked at exit' -e 'RID allocations' -e '^$'
