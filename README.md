# Contrail

A realistic-battles style WWII air combat game in Godot 4, built on the
[Godot Aerodynamic Physics](https://github.com/addmix/godot_aerodynamic_physics) addon.
Original game: own name, art, maps and UI. Aircraft are historical types tuned to public
performance data.

Status: **M4** (terrain map, airfields, AA) · M3 guns and damage · M2 flight models – three flyable aircraft (Spitfire Mk Vb, Bf 109 F-4, P-51D) tuned to public
top-speed figures, with a mouse-aim instructor over a flat test world. See `docs/plan.md` for the milestones.

## Run
```sh
flatpak run org.godotengine.Godot --path .            # free flight
flatpak run org.godotengine.Godot --path . -e         # editor
tools/test.sh [filter]                                # headless tests
flatpak run org.godotengine.Godot --headless --path . --fixed-fps 120 -s res://tools/perf_report.gd
```

Controls (mouse + keyboard, modelled on the reference game's common setup):
- mouse = aim (the instructor flies there); hold **C** = free look
- **W/S** elevator (S = up), **A/D** ailerons, **Q/E** rudder. Holding any of them hands the
  aircraft to the keys (instructor only assists) and frees the mouse to look around; on
  release the aim continues from the nose.
- **Shift/Ctrl** throttle (above 100 % = WEP) · **mouse wheel** flaps down/up (combat,
  take-off, landing), **F** cycles flaps
- **left mouse** guns · **Space** secondary weapons · **right mouse** zoom
- **N** instructor law: wt-mouse-aim port (default) / Contrail's own ("legacy")
- **V** chase/cockpit · **M** mouse aim / direct · **1-3** aircraft · **T** target drone · **R** restart ·
  **F3** debug · **F8** save the last 15 s of flight to `recordings/` · **Esc** release mouse

## Layout
| Path | What |
|---|---|
| `addons/godot_aerodynamic_physics/` | addon v0.9.1, vendored unmodified (MIT) |
| `aircraft/` | `Aircraft` (AeroBody3D built from an `AircraftSpec`), `LiftSurface3D`, `ParasiteDrag3D`, `PistonEngine3D`, `data/` aircraft specs |
| `control/` | `PilotInput`, `InstructorAssist` (mouse-aim instructor, port of [wt-mouse-aim](https://github.com/cosistra/wt-mouse-aim), MIT), `LegacyInstructorAssist` (Contrail's own), `MouseAimRig`, `PlayerController`, `FlightRecorder` |
| `ui/` | HUD |
| `world/` | test world, ground shader |
| `scenes/` | runnable scenes |
| `tests/` | headless test runner and tests |

## License
Code: MIT (see `LICENSE`). Third-party: `THIRD_PARTY.md`.
