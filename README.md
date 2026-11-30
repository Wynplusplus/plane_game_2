# Plane Game 2

Realistic WWII air combat, 1941–45, built with Godot 4.7 and the Godot Aerodynamic Physics
addon. Fly against bots offline, or online on community servers. Bots fill the teams, and
servers can add their own aircraft and maps.

![Battle over the Alpine Valley map](docs/screenshots/battle.png)

- 243 aircraft from biplanes to jets: every flyable type of IL-2 Sturmovik 1946 (from
  public data). Single- and multi-engine aircraft, jets and rocket fighters fly on a full
  aerodynamic model, each tuned to its published top speed.
- Mouse aim: you point and an instructor flies the aircraft there. Or fly it directly with
  keys, gamepad or HOTAS.
- Battles of two teams with one life per match, tickets, ground targets, enemy markers at
  close range, and landing on your airfield to repair, rearm and refuel.
- Damage to wings, tail, controls, engine, fuel and pilot; fires and oil leaks.
- Official battles: matchmaking by **plane elo** (0–100 per aircraft, adjusted from battle
  results), with bots filling empty places.
- Online play: a server browser with LAN discovery and an optional master server, chat, a
  scoreboard and reconnecting. Joining players download the server's custom content.
- Optional: show the original aircraft models from your own IL-2 Sturmovik 1946 install
  (menu → Aircraft models, guide: [docs/il2-models.md](docs/il2-models.md)). They stay on your
  computer; nothing of IL-2 is shipped.
- Training, replays, two maps (Channel Coast, Alpine Valley), and content packs for new
  aircraft and maps (`docs/modding.md`).

Status: version 0.9.0, the first public test release. What's done and what's next:
`PROGRESS.md` and `docs/release_plan.md`.

## Install and play

- **Linux / Windows:** download the latest build from
  [Releases](https://github.com/Wynplusplus/plane_game_2/releases), unpack it and run
  `plane_game_2.x86_64` or `plane_game_2.exe`.
- **Flatpak:** a Flathub build is being prepared (`packaging/flathub/`).
- **From source:** install Godot 4.7.2 and run `godot --path .` in this folder.

On first start the game offers **Training**: about ten minutes covering mouse aim,
throttle, gunnery and landing.

### Controls (defaults; rebind them under Key bindings)

| | |
|---|---|
| Mouse | aim: the instructor flies where the circle is; hold **C** for free look |
| **W/S A/D Q/E** | elevator, ailerons, rudder. A held key overrides the mouse aim on its own axis; on release the aircraft flies back to the aim (Settings: or hand the whole aircraft to the keys) |
| **Shift / Ctrl** | throttle (above 100 % = WEP, emergency power) |
| **Left mouse** / **Space** | guns / secondary weapons; **right mouse** zoom |
| Mouse wheel, **F** | flaps |
| **G** / **B** | landing gear / wheel brakes. Land on your airfield and stop for 15 s to repair and rearm |
| **Tab** | scoreboard (hold) |
| **Enter** / **Y** | chat to everyone / to your team |
| **V** / **M** | camera view / mouse aim or direct control |
| **F9** | save a replay (battles are also saved when they end) |
| **Esc** | menu (pauses offline) |
| Gamepad | left stick pitch/roll, triggers rudder, right stick aim, RB guns, D-pad throttle, X flaps, Y gear, B brakes. Curve, deadzone and an absolute throttle axis are in Settings |

### Multiplayer

**Multiplayer** in the menu lists servers on your LAN, your favourites, and (with a master
server URL) internet servers. Double-click one to join. To play with friends, one of you
clicks **Host battle**, or runs a dedicated server: see [docs/hosting.md](docs/hosting.md).

## Modding and hosting

- [docs/il2-models.md](docs/il2-models.md): setting up the original IL-2 1946 aircraft models
  from your own copy.
- [docs/modding.md](docs/modding.md): content packs (aircraft, maps and guns as JSON).
- [docs/hosting.md](docs/hosting.md): dedicated servers, `server.cfg`, the console, the
  master server.
- [docs/official-server.md](docs/official-server.md): the official server with
  plane-elo matchmaking (matchmaker, battle servers, deployment).

## Development

```sh
godot --path .                                   # menu
godot --path . -- --battle --map=valley --aircraft=p51d --bots=6 --runway
godot --path . -- --free-flight                 # free flight (T: target drone, R: restart)
godot --headless --path . -- --dedicated --config=server.cfg
godot --path . -- --join=192.168.1.10:24680 --name=Me
tools/test.sh [filter]                           # headless tests (GODOT=<binary>; Flatpak by default)
(cd master && python3 -m unittest)               # master server tests
(cd matchmaker && python3 -m unittest)           # matchmaker tests
tools/mm_integration.sh                          # official matchmaking end to end on localhost
```

| Path | What |
|---|---|
| `addons/godot_aerodynamic_physics/` | addon v0.9.1, vendored unmodified (MIT) |
| `aircraft/` | `Aircraft` (built from an `AircraftSpec`), custom aero surfaces, engine, gear, vapour trails |
| `content/` | `Content` registry and the built-in `core` pack (aircraft, maps, guns as JSON) |
| `control/` | `PilotInput`, `InstructorAssist` (mouse-aim instructor), `MouseAimRig`, `PlayerController`, `BotController` |
| `combat/` | guns, projectiles, damage model, AA guns, effects |
| `match/` | `MatchRules`, `GroundUnit` |
| `net/` | `NetSession` (server-authoritative ENet), `Wire` (encoding), content transfer, server config, status port, browser |
| `master/` | master server (Python, stdlib) |
| `matchmaker/` | official matchmaking by plane elo (Python, stdlib + sqlite) |
| `deploy/` | systemd units, Caddy and firewall for the official server |
| `world/` | `TerrainWorld` built from a `MapSpec` |
| `ui/`, `scenes/` | menus, HUD, battle, training |
| `tests/` | headless tests |

Conventions for contributors: [CONTRIBUTING.md](CONTRIBUTING.md). Releases:
[docs/releasing.md](docs/releasing.md).

## AI disclosure

Plane Game 2 was built with the help of an AI coding assistant (Anthropic's Claude via
Claude Code), directed and playtested by the repository owner. Most of the code,
documentation and game data was AI-generated. See [AI_DISCLOSURE.md](AI_DISCLOSURE.md) for
what that covers and how it was checked.

## License

MIT (see `LICENSE`). Third-party components: `THIRD_PARTY.md`. Plane Game 2 is an original
game. It doesn't use any other game's name, art, models, sounds, maps, UI or data
(`docs/legal.md`).
