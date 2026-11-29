# Plan: Air-RB-style combat flight game in Godot (working title "Plane Game 2")

## Context
You want a realistic-battles style WWII air combat game in Godot. It uses the **Godot Aerodynamic Physics** addon
(addmix, MIT, GDExtension, Godot ≥ 4.5) for the flight model, not a hand-written one like `~/airrb/crates/fm_core`.
Gameplay follows the Air RB formula: realistic flight, one life per match, tickets, limited-range enemy markers,
land to repair/rearm, mouse-aim instructor. It is an **original game in that genre**: its own name, UI, maps and
models. Aircraft are real historical types tuned to public performance data. It does not use War Thunder's
name, art, hangar look or game files, so nothing from the `~/airrb` extractor or `local_data/` is used.

Installed: Godot 4.7.2 (Flatpak `org.godotengine.Godot`, standard non-.NET build) → **GDScript**.
The project is a new, separate repo at `~/projects/contrail`. `~/airrb` stays as a design reference:
`docs/research/rules.md`, `netcode.md` and the bot AI in `crates/game` are useful to read; no code is ported.

## Key finding: the instructor already exists in the addon
`core/flight_assist.gd` (`class_name FlightAssist`, a Resource on `AeroControlComponent`) has:
- `enable_target_direction` + `direction_target: Vector3` → pitch/yaw/roll PIDs that point the nose at a world
  direction. `use_velocity_vector_for_targetting` points the *flight path* instead (better for gunnery).
  Roll is computed from the desired acceleration, so the plane banks into turns naturally, and yaw is disabled
  past 90° (`disable_yaw_on_immelmann`).
- G limiter (`g_limit`, `g_limit_curve` by speed), AoA limiter, dynamic-pressure control scaling, and
  speed/altitude/heading holds.
- `demo/misc_demo_assets/mouse_control.gd` already sets `direction_target` from the camera's mouse ray.

What it lacks compared with an RB instructor, and what we add:
1. **Free mouse-aim camera**: the mouse rotates an aim/camera rig that does *not* follow the plane's roll.
   The demo uses the screen mouse position, which drifts with the camera.
2. **Manual override**: the addon has `#TODO: add option so that previous inputs can override`. We take over
   any axis that has keyboard/stick input and fade the autopilot back in when the key is released.
3. **Safety logic**: ground avoidance (pull up when the time to impact gets too short), stall/low-speed
   relaxation, and a stronger AoA limit near the stall.
4. **Per-aircraft tuning**: PID gains and limits stored in each aircraft's resource.

Implement it as `class_name InstructorAssist extends FlightAssist`. Override `target_direction()` and `update()`
and call `super`, so the addon is never edited.
Legal note (from your airrb notes): US 9,011,152 may cover instructor mouse aim. Fine for private use; revisit
before any public US release. Keep it isolated in `InstructorAssist` + `MouseAimRig` so it can be swapped out.

## Architecture
```
contrail/
  addons/godot_aerodynamic_physics/   # pinned commit, vendored (MIT notice kept)
  autoload/  Game.gd (state machine), Settings.gd, Net.gd (later)
  aircraft/  aircraft.tscn (base AeroBody3D), <type>/<type>.tscn + <type>.tres (AircraftSpec)
  control/   pilot_input.gd (PilotInput: aim_dir, pitch/yaw/roll overrides, throttle, fire flags)
             instructor_assist.gd, mouse_aim_rig.gd, player_controller.gd, bot_controller.gd
  combat/    gun.gd, projectile_system.gd (pooled ray-stepped bullets), damage_model.gd, hit_zone.gd
  world/     terrain, airfield.tscn, aa_gun.tscn, sky/clouds
  match/     match_rules.gd (teams, tickets, one life, timer, win), spawn.gd, repair_zone.gd
  ui/        hud (aim circle, nose cross, velocity marker, IAS/alt/throttle/ammo), markers, menus
  tests/     headless test runner + flight test scenes
```
Principles:
- **Every aircraft is driven only by a `PilotInput`** (player, bot or network peer). The bot AI also just sets
  `aim_dir` on the instructor, which makes bots cheap and keeps multiplayer simple.
- Aircraft data is a Resource (`AircraftSpec`): mass, surfaces, engine curve, guns, hit zones, and
  instructor gains/limits, plus public reference targets (top speed at altitude, climb, turn time) with sources.
- Physics tick 120 Hz. Single-precision Flatpak build → keep maps ≤ ~40 km and add origin shifting only if
  jitter shows up (the addon offers double-precision builds as a fallback).

## Milestones (commit each one)
- **M0 Setup**: git init, Godot project, addon at a pinned commit, input map, 120 Hz physics, flat test
  map, test runner.
- **M1 Flyable plane + instructor**: base aircraft scene (AeroBody3D, AeroSurface3D wings/ailerons/elevator/
  rudder/flaps, AeroPropeller3D/thruster, AeroControlComponent), one fighter, `MouseAimRig`,
  `InstructorAssist` with overrides + ground avoidance, chase/cockpit-ish cameras, basic HUD. Joystick/
  direct-mouse mode as an alternative.
- **M2 Flight-model tuning**: debug overlay (AoA, G, IAS/TAS, Mach, energy), headless test flights
  (level speed vs altitude, climb rate, sustained turn time, stall speed) compared with the spec's reference values;
  engine power vs altitude, WEP/overheat, tune 3 aircraft (e.g. Spitfire Mk V, Bf 109 F-4, P-51D) with
  original low-poly models.
- **M3 Weapons & damage**: guns with real muzzle velocity/ROF, convergence, ballistic drop and drag, tracers;
  hit zones (wings, tail, control surfaces, engine, fuel, pilot) that change aero nodes (lose a surface or
  lift, jam controls, engine fire/oil leak/seize); crashing, bailing out.
- **M4 World**: heightmap terrain, two airfields with runways, AA, clouds/sky, map bounds.
- **M5 Match rules**: two teams, one life, tickets for kills and ground targets, markers within ~2 km
  (configurable), spawn in the air or on the runway, land to repair/rearm, 25 min timer, results screen.
- **M6 Bots**: lead pursuit, defensive breaks, energy management, ground avoidance, all through `aim_dir`.
- **M7 Menus**: original hangar/aircraft select, map/bot settings, key bindings, graphics settings.
- **M8 Multiplayer**: ENet with a server-authoritative sim. Clients send `PilotInput` each tick; the server
  sends snapshots; clients interpolate other planes and predict their own with reconciliation (addon
  determinism is unknown, so we correct smoothly). Host or dedicated `--headless --server`.
- **M9 Polish**: engine/gun sounds, effects (smoke, fire, contrails), replays, gamepad/HOTAS curves.

## Verification
- Headless: `flatpak run org.godotengine.Godot --headless --path ~/projects/contrail -s tests/run_tests.gd`
  with unit tests (InstructorAssist override blending, ballistics, rules) and flight tests (the instructor reaches
  a 90° heading change within N s without exceeding the G limit; level speed within ±3% of spec; no ground impact
  in a ground-avoidance dive test).
- Visual checks: run the test map and capture frames with `--write-movie` to confirm the HUD/markers.
- Each milestone ends with a playable build: M1 fly around, M5 a full bot match, M8 two local clients + server.
