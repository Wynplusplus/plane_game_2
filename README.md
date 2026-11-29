# Contrail

A realistic-battles style WWII air combat game in Godot 4, built on the
[Godot Aerodynamic Physics](https://github.com/addmix/godot_aerodynamic_physics) addon.
Original game: own name, art, maps and UI. Aircraft are historical types tuned to public
performance data.

Status: **M2** – three flyable aircraft (Spitfire Mk Vb, Bf 109 F-4, P-51D) tuned to public
top-speed figures, with a mouse-aim instructor over a flat test world. See `docs/plan.md` for the milestones.

## Run
```sh
flatpak run org.godotengine.Godot --path .            # free flight
flatpak run org.godotengine.Godot --path . -e         # editor
tools/test.sh [filter]                                # headless tests
flatpak run org.godotengine.Godot --headless --path . --fixed-fps 120 -s res://tools/perf_report.gd
```

Controls: mouse = aim (the instructor flies there) · W/S, A/D, Q/E = pitch/roll/yaw override
(direct control in direct mode) · Shift/Ctrl = throttle (above 100 % = WEP) · F/G = flaps
down/up · C (hold) = free look · V = chase/cockpit camera · M = mouse aim / direct ·
1-3 = aircraft · R = restart · F3 = debug · F8 = save the last 15 s of flight to `recordings/` · Esc = release mouse.

## Layout
| Path | What |
|---|---|
| `addons/godot_aerodynamic_physics/` | addon v0.9.1, vendored unmodified (MIT) |
| `aircraft/` | `Aircraft` (AeroBody3D built from an `AircraftSpec`), `LiftSurface3D`, `ParasiteDrag3D`, `PistonEngine3D`, `data/` aircraft specs |
| `control/` | `PilotInput`, `InstructorAssist` (mouse-aim autopilot), `MouseAimRig`, `PlayerController` |
| `ui/` | HUD |
| `world/` | test world, ground shader |
| `scenes/` | runnable scenes |
| `tests/` | headless test runner and tests |

## License
Code: MIT (see `LICENSE`). Third-party: `THIRD_PARTY.md`.
