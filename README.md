# Contrail

A realistic-battles style WWII air combat game in Godot 4, built on the
[Godot Aerodynamic Physics](https://github.com/addmix/godot_aerodynamic_physics) addon.
Original game: own name, art, maps and UI. Aircraft are historical types tuned to public
performance data.

Status: **R4** training, pause menu, more settings. **R3** server browser, LAN/master server, chat, scoreboard, admin console, latency-tested netcode. **R2** servers: `server.cfg` (`docs/hosting.md`), map rotation, bots fill the teams,
and joining players download the server's aircraft and maps. **R1** content packs: aircraft, maps and gun types are validated JSON data
(`docs/modding.md`); five aircraft (Spitfire Mk Vb, Hurricane Mk IIC, Bf 109 F-4,
Fw 190 A-4, P-51D) and two maps (Channel Coast, Alpine Valley). Road to 1.0:
`docs/release_plan.md`.

Earlier: M9 polish (synthesised sound, vapour/contrails, replays, gamepad/HOTAS) · M8 multiplayer (ENet, server-authoritative, host/dedicated/join) · M7 menus (hangar, battle setup, settings, key bindings) · M6 bot battles (two teams, tickets, one life, land to repair, AI pilots) · M4
terrain map with airfields and AA · M3 guns and damage · M2 flight models: three flyable
aircraft (Spitfire Mk Vb, Bf 109 F-4, P-51D) tuned to public top-speed figures, with a
mouse-aim instructor. See `docs/plan.md` for the milestones.

## Run
```sh
flatpak run org.godotengine.Godot --path .            # menu → hangar → battle vs bots
flatpak run org.godotengine.Godot --path . res://scenes/battle.tscn -- --map=valley --aircraft=p51d --bots=6 --runway --skill=0.7
flatpak run org.godotengine.Godot --path . res://scenes/test_flight.tscn   # free flight
# multiplayer: host from the menu, or a dedicated server + clients
flatpak run org.godotengine.Godot --headless --path . res://scenes/battle.tscn -- --dedicated --config=server.cfg   # see docs/hosting.md
flatpak run org.godotengine.Godot --path . res://scenes/battle.tscn -- --join=192.168.1.10:24680 --name=Me --aircraft=p51d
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
- **G** landing gear · **B** wheel brakes (land on your airfield, stop and wait 15 s to
  repair, rearm and refuel)
- **left mouse** guns · **Space** secondary weapons · **right mouse** zoom
- **F9** save a replay (battles are also saved at the end) · replay viewer: **Tab** next
  aircraft, **P** pause, **Shift/Ctrl** speed
- Gamepad/HOTAS: left stick pitch/roll, triggers rudder, right stick aims, RB guns, LB
  secondary, D-pad throttle, X flaps, Y gear, B brakes; curve, deadzone and an absolute
  throttle axis in Settings
- **N** instructor law: wt-mouse-aim port (default) / Contrail's own ("legacy")
- **V** chase/cockpit · **M** mouse aim / direct · **1-3** aircraft · **T** target drone · **R** restart ·
  **F3** debug · **F8** save the last 15 s of flight to `recordings/` · **Esc** release mouse

## Layout
| Path | What |
|---|---|
| `addons/godot_aerodynamic_physics/` | addon v0.9.1, vendored unmodified (MIT) |
| `aircraft/` | `Aircraft` (AeroBody3D built from an `AircraftSpec`), `LiftSurface3D`, `ParasiteDrag3D`, `PistonEngine3D`, `data/` aircraft specs |
| `control/` | `PilotInput`, `InstructorAssist` (mouse-aim instructor, port of [wt-mouse-aim](https://github.com/cosistra/wt-mouse-aim), MIT), `LegacyInstructorAssist` (Contrail's own), `MouseAimRig`, `PlayerController`, `BotController` (AI pilot), `FlightRecorder` |
| `combat/` | guns, projectiles, damage model, AA guns, effects |
| `net/` | `NetSession`: ENet server-authoritative multiplayer |
| `match/` | `MatchRules` (teams, tickets, one life, bounds, repair, result), `GroundUnit` |
| `audio/` | `SoundBank` (synthesised sounds), `AircraftAudio` |
| `ui/` | HUD (incl. tickets, kill feed, results) |
| `world/` | `TerrainWorld` battle map, flat test world, shaders |
| `scenes/` | runnable scenes |
| `tests/` | headless test runner and tests |

## License
Code: MIT (see `LICENSE`). Third-party: `THIRD_PARTY.md`.
