# Plane Game 2: working conventions

Realistic-battles style WWII air combat in Godot 4.7 (GDScript) on the Godot Aerodynamic
Physics addon. Plan and milestones: `docs/plan.md` (M0–M9, done) and `docs/release_plan.md`
(R1–R5 toward 1.0). Progress: `PROGRESS.md`.

## Rules
- Original game: never ship another game's art, models, UI look or data files, and never use
  another game's data for flight models or balance (`docs/legal.md`). The one exception is
  optional: models the player imports from their own IL-2 1946 install through the separate
  OpenIL2 exporter, kept in `user://il2_models/` and used for drawing only. Releases and the
  repository contain none of them.
- The addon in `addons/godot_aerodynamic_physics/` stays unmodified. Extend it by subclassing
  (`LiftSurface3D`, `ParasiteDrag3D`, `PistonEngine3D`, `InstructorAssist`).
- Content is data, never code: aircraft, maps and gun types are JSON in content packs
  (`content/<pack>/`, loaded and validated by `Content`; format in `docs/modding.md`), so
  servers can send them to clients safely. Every number carries a confidence tag in the
  file's `"_notes"`: A published, B derived, C estimate, T tuned.
- Never name a static function `reload()` or call `SomeClass.reload()` on a class_name script:
  that is `Script.reload()`, which recompiles the class and wipes its static data. Use
  `Content.reload_packs()` and `ImportedModels.reload_index()`.
- Aircraft are driven only through `Aircraft.pilot` (`PilotInput`): player, bots and network
  peers use the same path.
- Axes: -Z forward, +Y up, +X right. Control signs: +pitch nose up, +yaw nose left,
  +roll roll left (body rates +X/+Y/+Z). `tests/test_controls.gd` guards them.
- Physics at 120 Hz with physics interpolation; render-side code uses
  `get_global_transform_interpolated()`.

## Tools
- `tools/test.sh [filter]` – re-import and run the headless tests (must pass before commits).
- Frames for visual checks: `flatpak run org.godotengine.Godot --path . --write-movie
  movie/<dir>/f.png --fixed-fps 30 --quit-after 200 -- --free-flight` (Flatpak cannot see /tmp; the
  `movie/` folder is git-ignored).
- New `class_name` scripts need the import pass that `tools/test.sh` runs.
- The roster (240 IL-2 1946 types) is generated: edit `tools/roster/aircraft_table.py`
  (public figures) or `guns.py`, then run `python3 tools/roster/build_roster.py [--only ids]`,
  `tools/format_json.py`, and `tools/tune_drag.gd -- --write <ids>` for changed aircraft.
  Tuned drag areas are kept (`_tuned`). `tools/roster_check.gd` flies the whole roster with
  bots; `tools/content_check.gd` lists validation errors. The five hand-made aircraft
  (spitfire_mk5, hurricane_2c, bf109_f4, fw190_a4, p51d) are not generated.
- `tools/format_json.py FILE...` formats content JSON; `tools/tune_drag.gd -- <id>` suggests
  `fuselage_cda` for the reference top speed; `tools/perf_report.gd -- <id>` prints speeds
  and climb.
