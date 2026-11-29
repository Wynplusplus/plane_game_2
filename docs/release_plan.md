# Plan: Plane Game 2 1.0 — from playable prototype to released game

## Context
Milestones M0–M9 are done: flight model, instructor, weapons and damage, terrain map, match rules, bots,
menus, ENet multiplayer, replays, sound, effects and gamepad support. The repo is
`Wynplusplus/plane_game_2` with 56 tests. The user says it plays well and wants a finished game.

User decisions:
- **Main focus:** online PvP, with bots filling empty slots. Offline battles stay.
- **Release:** GitHub Releases and Flathub. Licence **MIT** (`LICENSE` is already MIT, © Wynplusplus).
- **Finding matches:** a server browser. Anyone can run a dedicated server, a small master server lists them, and
  direct IP and LAN still work.
- **Content:** small, but every server can add its own aircraft and maps.
- **Models and sound:** keep the current procedural models and synthesised sound for now.

Working rules stay the same:
- Commit and push each milestone to origin main, with tests passing first.
- The addon stays unmodified.
- Aircraft are driven only through `PilotInput`.
- Every number carries a confidence tag.

## Key constraint: server content must be data, never code
Today aircraft are GDScript (`aircraft/data/*.gd`, each with a `make() -> AircraftSpec`). The map is hard-coded
in `world/terrain_world.gd` (seed, noise, `AIRFIELD_X`, coast). The aircraft list is spread around as string
literals (`settings.gd`, tests, `tools/tune_drag.gd`).

Content that a server sends to clients must not be able to run code. Godot `.tres`, `.tscn` and `.pck` files can
embed scripts, so content packs are **JSON plus PNG files only**. They are parsed into `AircraftSpec` or a new
`MapSpec`, and every field is checked against a schema with limits.

## Milestones

### R1 — Data-driven content (packs)
- **Pack format.** `content/<pack_id>/pack.json` holds id, version and author. It contains
  `aircraft/*.json` (AircraftSpec fields; guns refer to presets in `combat/guns.gd` or define their own
  ballistics within limits) and `maps/*.json`.
- **MapSpec.** Size (up to 40 km), terrain from noise parameters or an optional 16-bit PNG heightmap
  (up to 1025²), sea level and coast, airfields (position, heading, team), AA and ground-unit positions,
  cloud and sun settings, spawn points and ticket values.
- **Code changes:**
  - `ContentRegistry` autoload: loads the built-in packs from `res://content/`, then user packs from
    `user://content/`, and validates them (rejecting bad fields with a clear error). It provides `aircraft(id)`,
    `map(id)` and `list_*()`, plus a per-pack SHA-256 hash.
  - The 3 aircraft move from `.gd` to `.json` in a `core` pack. Confidence tags move into a `"_notes"` field
    next to each value. The `.gd` files and every hard-coded aircraft list are deleted.
  - `TerrainWorld` builds from a `MapSpec`. The current map becomes `core/maps/coast.json`.
  - Menus, bots, `Settings.battle` and the tests read from the registry.
- **New content (small):**
  - A second map, an inland valley with different airfield placement.
  - About two more aircraft, so each side has more than one choice (e.g. Fw 190 A and Hurricane II;
    public data, same confidence tagging).
- **Tests:**
  - The JSON aircraft give the same results as the old `.gd` specs; `test_performance` still passes.
  - Validation rejects bad packs.
  - Both maps load, and `ground_height` matches the collision shape.

### R2 — Per-server content and server config
- **`server.cfg`** (ConfigFile) for dedicated servers: name, port, max players, password, enabled packs,
  map rotation, allowed aircraft per team, bot fill target, bot skill, tickets, timer, marker range and MOTD.
  The command line `--config=path` overrides the defaults.
- **Handshake** (`net/net_session.gd` `_hello`/`_welcome`):
  - Add a protocol version.
  - The server sends a content manifest: a list of pack id, version and hash, plus the current map.
- **Content download.** The client finds packs it is missing or whose hash differs and fetches them over the
  same ENet connection, using a reliable channel in chunks:
  - Size cap per pack (e.g. 32 MB) and in total.
  - The hash is verified, the pack is cached in `user://content_cache/<hash>/` and loaded through the same
    validator.
  - The download progress shows on the join screen.
  - A client option to refuse downloads.
- **Map rotation and match flow:** results screen → next map from the rotation → everyone respawns, without
  reconnecting. An aircraft-select step comes before each match, so players pick from the server's allowed
  list.
- **Bot fill:** the server keeps each team at the target size and removes bots as players join.
- **Tests:**
  - An in-process server with a custom pack: the client downloads it, verifies it and flies that aircraft.
  - A wrong hash is rejected.
  - Map rotation advances.

### R3 — Online play: server browser, robustness
- **Master server** (`master/`, a separate small program in the same repo):
  - Python stdlib only, so it runs on any cheap VPS, with a systemd unit and a Dockerfile.
  - Servers send a heartbeat over UDP or HTTP every 30 s; the entry expires after 90 s.
  - Clients fetch the list as JSON.
  - Basic rate limiting.
  - The master URL is a setting, so the community can run others.
- **In-game browser** (menu multiplayer page):
  - Each entry shows name, map, players/bots, ping, password and whether content downloads are needed.
  - Favourites and direct IP.
  - LAN discovery by UDP broadcast.
- **Netcode hardening for real latency:**
  - Test with `tc netem` at 50–200 ms, 1–3% loss and jitter, and tune interpolation delay, reconciliation and
    the snap threshold. The current offset is about 9 m on localhost.
  - Make sure hits feel right; consider server-side lag compensation for hits from clients.
  - Bandwidth budget for 16 players plus bots; quantise the snapshots.
- **Server-side checks:**
  - Clamp and validate `PilotInput` values, and rate-limit RPCs.
  - Ignore impossible requests, e.g. an aircraft the server doesn't allow.
  - Kick and ban by name or IP via the console or `server.cfg`.
- **Multiplayer features:**
  - Text chat (all / team).
  - Scoreboard (Tab).
  - Team auto-balance.
  - Spectating after death, which is needed with one life per match.
  - Reconnect within a grace period, taking the aircraft back from the bot.
- **Dedicated server packaging:** a headless export plus a sample systemd unit, and docs/hosting.md.

### R4 — Game completeness
- **Training:** a short guided first-flight mode covering mouse aim, throttle and WEP, gunnery on drones,
  landing and repair. It reuses `control/target_drone.gd` and the free-flight scene.
- **Menus:**
  - A pause/escape menu in battle (settings, leave).
  - A controls overview screen.
  - A first-run screen for name and sensitivity.
  - Graphics options: resolution, vsync, MSAA, render scale.
- **HUD:** an options page for marker range and units (metric/imperial), and colour-blind-safe team
  colours.
- **Open feel issues:**
  - The instructor gives brief control kicks on quick flicks.
  - The automatic take-off drifts 50 m off the centre line.
  - Look at taxiing and the ground handling of tail-draggers.
- **Robustness:**
  - Crash logs to `user://logs`.
  - Errors in settings migration are handled.
  - A performance pass on mid-range hardware: target 60 fps with 16 aircraft and clouds on.
- **Mouse-aim patent note (`docs/legal.md`):** you need to decide this before the public release (not legal
  advice). The choices are:
  - (a) release as is and accept the risk;
  - (b) make direct control the default and the instructor optional;
  - (c) get advice.

### R5 — Release engineering
- **Versioning:** semantic version in `project.godot` and a `VERSION` file. The protocol version is shown in
  the browser.
- **CI** (GitHub Actions):
  - Headless tests on every push.
  - On a `v*` tag, export Linux x86_64, Windows x64 and the headless server with the Godot 4.7.2 export
    templates, and attach them to a GitHub Release with a changelog.
- **Flathub:**
  - App id `io.github.Wynplusplus.plane_game_2` (matches the GitHub repo owner, as Flathub requires).
  - The manifest uses `org.godotengine.godot.BaseApp`, which Flathub uses to build Godot games from source. The
    project is exported to a `.pck` during the build, so there are no prebuilt binaries.
  - Add a `.desktop` file, an icon (made in code / SVG), and AppStream `metainfo.xml` with screenshots,
    release notes and OARS (violence-realistic, moderate) plus multiplayer chat.
  - Network permission (`--share=network`), and `--device=all` for gamepads.
  - Check with `flatpak-builder` and `flatpak run --command=flatpak-builder-lint` locally, then send a PR to
    `flathub/flathub`.
- **Docs:**
  - A rewrite of the README: player guide and screenshots.
  - `docs/modding.md` (pack format and schema, with an example pack).
  - `docs/hosting.md`.
  - `CONTRIBUTING.md`.
  - `THIRD_PARTY.md` checked: the addon and wt-mouse-aim are MIT; Godot is MIT.

### 1.0 release checklist
All tests are green in CI. A 2-hour soak test passes: a dedicated server with 16 bots, 2 clients over netem,
and map rotation, with no errors or memory growth. A clean install from the Flathub build and the GitHub zip on
a second machine. A public master server is running. The patent decision is recorded. Tag `v1.0.0`.

## Critical files
- **New:** `autoload/content_registry.gd`, `content/core/**.json`, `world/map_spec.gd`, `net/content_transfer.gd`,
  `net/server_config.gd`, `master/master_server.py`, `ui/server_browser.gd`, `.github/workflows/*.yml`,
  `packaging/flathub/*`, `docs/modding.md`, `docs/hosting.md`.
- **Changed:**
  - `aircraft/aircraft_spec.gd` (from_dict/validate).
  - `world/terrain_world.gd` (built from a MapSpec; the constants go).
  - `net/net_session.gd` (protocol version, manifest, rotation, chat, spectate, reconnect).
  - `scenes/battle.gd`, `ui/menu.gd`, `autoload/settings.gd`, `match/match_rules.gd` (rules from config).
- **Reused:**
  - `ModelBuilder.build(spec)` already builds models from spec numbers, so pack aircraft get models for free.
  - `combat/guns.gd` presets.
  - `NetSession` replay and snapshot path.
  - `WorldQuery` multi-world tests for the network tests.
  - `tools/tune_drag.gd` for tuning new aircraft.

## Verification
- `tools/test.sh` (headless) after every milestone, plus new tests: pack validation, JSON/GDScript spec
  equivalence, content download and hash rejection, rotation, chat, reconnect, and the master server (pytest).
- Visual checks with `--write-movie` renders of the new map, browser and training.
- Two-process tests: a dedicated server with `server.cfg` and a custom pack, plus clients on localhost under
  `tc netem` delay and loss.
- Release checks: CI builds the release artifacts on a test tag; a local `flatpak-builder` build installs and
  runs; a joined match works from the Flatpak build.
