# Contrail: working conventions

Realistic-battles style WWII air combat in Godot 4.7 (GDScript) on the Godot Aerodynamic
Physics addon. Plan and milestones: `docs/plan.md`. Progress: `PROGRESS.md`.

## Rules
- Original game: never use another game's name, art, UI look or data files (`docs/legal.md`).
- The addon in `addons/godot_aerodynamic_physics/` stays unmodified. Extend it by subclassing
  (`LiftSurface3D`, `ParasiteDrag3D`, `PistonEngine3D`, `InstructorAssist`).
- Aircraft are built in code from an `AircraftSpec` (`aircraft/data/*.gd`). Every number
  carries a confidence tag in a comment: A published, B derived, C estimate, T tuned.
- Aircraft are driven only through `Aircraft.pilot` (`PilotInput`): player, bots and network
  peers use the same path.
- Axes: -Z forward, +Y up, +X right. Control signs: +pitch nose up, +yaw nose left,
  +roll roll left (body rates +X/+Y/+Z). `tests/test_controls.gd` guards them.
- Physics at 120 Hz with physics interpolation; render-side code uses
  `get_global_transform_interpolated()`.

## Tools
- `tools/test.sh [filter]` – re-import and run the headless tests (must pass before commits).
- Frames for visual checks: `flatpak run org.godotengine.Godot --path . --write-movie
  movie/<dir>/f.png --fixed-fps 30 --quit-after 200 -- --demo` (Flatpak cannot see /tmp; the
  `movie/` folder is git-ignored).
- New `class_name` scripts need the import pass that `tools/test.sh` runs.
