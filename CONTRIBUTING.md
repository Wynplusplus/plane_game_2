# Contributing

Thanks for helping! A few rules keep the game consistent and safe to distribute.

## Ground rules

- **Original work only.** Never add another game's name, art, models, sounds, maps, UI look
  or data files (`docs/legal.md`). Historical aircraft are fine; their numbers must come
  from public references.
- **Every number has a source.** Aircraft and gun values carry a confidence tag in the
  file's `"_notes"`: **A** published, **B** derived from published figures,
  **C** estimate, **T** tuned to meet a reference.
- **Content is data, never code.** Aircraft, maps and gun types are JSON in content packs
  (`docs/modding.md`). Don't add scripts that load code from packs.
- **The addon stays unmodified.** Extend `addons/godot_aerodynamic_physics/` by subclassing.
- **Aircraft are driven only through `PilotInput`.** Players, bots and network peers all
  use the same path.
- **Tests pass before every commit**: `tools/test.sh` (set `GODOT=<binary>` if you don't use
  the Flatpak) and `cd master && python3 -m unittest`.

## Conventions

- GDScript with static types where they help. Axes: −Z forward, +Y up, +X right.
- Physics runs at 120 Hz with physics interpolation; render-side code reads
  `get_global_transform_interpolated()`.
- Network messages are validated on the receiving side. Bump `NetSession.PROTOCOL` when
  they change.
- `tools/format_json.py` formats content JSON. `tools/tune_drag.gd -- <id>` and
  `tools/perf_report.gd -- <id>` help tune aircraft against their reference data.
- Keep the style of the surrounding code: short doc comments that say *why*.

## Pull requests

Describe what changed and how you checked it: test output, plus a screenshot or short clip
for anything visual. One topic per pull request.
