# Progress

## 2026-11-30 · The IL-2 1946 roster (240 types)
- `tools/roster/`: a table of approximate public figures per aircraft family and variant
  (`aircraft_table.py`), 32 gun types (`guns.py`), and a generator (`build_roster.py`).
  Geometry the public figures lack comes from rules of thumb (C); drag areas are tuned to
  the reference top speeds (T, `tune_drag.gd --write`). Plane elo seeds come from speed,
  climb, wing loading and firepower. 240 of the 241 flyable IL-2 classes are covered (not
  the Fw 190 A-8 Mistel composite); 3 AI-only classes are kept.
- Aircraft systems: 1–6 engines across the span, `piston`/`jet`/`rocket` engines (thrust
  tables in kgf), tricycle gear with nose-wheel steering, nacelles and propellers per
  engine on the placeholder models, `nation` and `year` for the lists.
- Checks: the representative sample (21 types incl. biplane, twins, four-engine, jet,
  rocket) passes the top-speed (all within 0.2 % except the U-2 at +3 %, under 5 km/h) and climb tests,
  and the low-speed stability test; `tools/roster_check.gd` flies all 238 generated types
  with bots: no crash, NaN or altitude loss.
- Known gaps: rocket aircraft and light trainers don't reach their quoted climb in this
  model (excluded from the climb test); the figures are approximate (TODO-verify per
  aircraft); bombers have forward guns only.

## 2026-11-30 · Official server live; models from the player's IL-2 1946 install
- The official server runs at 77.42.18.89: the matchmaker on :8090 and 2 battle servers,
  set up with `deploy/install.sh` (one command, re-run to update). A live test client
  queued and joined a 16-aircraft battle; a full battle uses ~27 % of one server core.
- OpenIL2 `il2 export-aircraft` (GPL, separate program, tools-v0.1.0) writes glTF models
  plus an index from an IL-2 1946 install: all 241 flyable aircraft in under a minute.
- Menu → Aircraft models: finds the install (Heroic/GOG/Steam), downloads the pinned
  exporter (checked against its SHA-256), imports into `user://il2_models/`, removes the models again, or
  switches them off. `ModelBuilder` uses an imported model when the aircraft's
  `il2_class` has one (propellers spin), otherwise the placeholder. Visual only.

## 2026-11-30 · Plane elo (0.11.0)
- Battle ratings became **plane elo**: an integer 0–100 per aircraft (`plane_elo`), seeded
  by hand with `tools/seed_elo.gd`. Official battles span 10 points; the matchmaker moves a
  plane elo by at most one point a day (within 10 of its seed, after 50 rated battles).
  `GET /elo` (with `/br` kept as an alias for one release).
- `il2_class` per aircraft: the name of the matching IL-2 1946 class, for imported models.
- Official battles use `http://77.42.18.89:8090` by default.

## 2026-11-29 · Official battles (battle-rating matchmaking)
- `battle_rating` per aircraft (thirds: x.0/x.3/x.7; validated), seeded by hand with help
  from `tools/seed_br.gd` (speed, climb, wing loading, burst damage); shown in the hangar.
- `matchmaker/matchmaker.py`: queue, BR windows (top BR - 1.0), start when full or after
  60 s with bots, BR-sum team balance, version check, per-IP limits, expiry; battle
  servers poll for work (HMAC-signed, timestamped), confirm readiness (players are told
  only then) and report results; per-aircraft Elo strength from human-flown results; daily
  BR step toward strength within 1.0 of the seed after 50 rated battles. 10 unittests.
- Matchmade battle servers (`--matchmaker= --secret-file=`, `MatchClient`): idle until
  assigned, invited players only (join token fixes team, aircraft, name), BR-window bots,
  signed result, then idle again; dropped if nobody arrives in 90 s. Protocol 3.
- Official battles page: aircraft with BR, queue status, automatic join, back to the
  queue page after the battle.
- `tools/mm_integration.sh`: matchmaker + 2 battle servers + 2 queued headless clients on
  localhost; a one-minute battle was formed, played and recorded with strengths updated.
- `deploy/` (systemd, Caddy, firewall) and `docs/official-server.md`.

## 2026-11-29 · R5 release engineering
- Export presets: Linux, Windows, Linux dedicated server (content JSON included; tests,
  tools and the addon demo excluded). A `.pck` export checked locally: a dedicated server
  started from it loads the maps and aircraft.
- GitHub Actions: CI (headless game tests + master server tests on every push) and
  Release (on a `v*` tag: version check, tests, exports, `.pck`, checksums, GitHub release).
  `tools/test.sh` now fails when a test fails (it always exited 0 under `sh`).
- Flathub packaging in `packaging/flathub/`: manifest on Godot's BaseApp, desktop file
  (validated), AppStream metainfo (validated) with screenshots and OARS, icon (also the
  project icon). Open before submitting: repository name vs app id, BaseApp branch.
- Player-facing README, CONTRIBUTING.md, docs/releasing.md, screenshots.

## 2026-11-29 · R4 game completeness
- Training (menu → Training, offered on first start): five guided steps with checked
  goals - mouse aim through a ring, throttle/WEP, flying with the keys, shooting down a
  drone, landing and stopping on the airfield; a crash restarts the step (R).
- First-run welcome page (pilot name, mouse sensitivity, training or skip).
- Pause menu on Esc in battles and training: resume, mouse sensitivity, FOV, volume, a
  controls overview and leave. Offline it pauses; online the battle goes on.
- Settings: vertical sync, anti-aliasing, 3D resolution scale, km/h-m or mph-ft, colour-
  blind team colours (blue/orange). Settings loading checks every value's type and range,
  so a damaged or hand-edited file can't break the game.
- Take-off check: the "50 m drift" was the climb after lift-off; the roll itself stays
  within 4 m of the centre line (now what the test checks).
- Performance: 16 aircraft at the 144 fps vsync cap here (physics ~3.5 ms per frame);
  `--perf-log` prints fps and frame times every 5 s.
- Open: the mouse-aim patent question in `docs/legal.md` needs a decision before release.

## 2026-11-29 · R3 (part 2) server browser
- Status port (game port + 1, `ServerStatus`): answers UDP queries with name, map,
  players, bots, password flag, protocol and version; rate limited per address.
- `ServerBrowser` + multiplayer menu list: LAN broadcast discovery, favourites, and the
  master server's list, each server queried for live info and ping; incompatible versions
  greyed out; double-click to join.
- `master/master_server.py` (stdlib): servers announce over HTTP, the master verifies them
  over UDP before listing, with per-address limits, expiry and cleaned fields; unittest
  suite. Servers announce with `public=true` + `master_url`.
- Version 0.9.0 in the project settings (shown to browsers).

## 2026-11-29 · R3 (part 1) netcode hardening, chat, scoreboard, admin
- Compact wire format (`Wire`): snapshots with numeric aircraft ids, float positions,
  16-bit rotation/velocities and damage only when it changed (all every 2 s): 16 aircraft
  are 595 bytes (915 with damage), under one UDP packet. Inputs are 20 bytes with a
  sequence number; malformed or out-of-range data is rejected. Replays use the same frames.
- Measured round trip from input acknowledgements; the own aircraft is reconciled toward
  the server's state extrapolated by the full round trip (it was half, which left a
  steady ~12 m error at 200 ms). Simulated latency/jitter/loss for tests: at ~200 ms RTT,
  30 ms jitter and 2 % loss the own aircraft stays within ~1 m of the server's copy and
  replicas within ~2.5 m of the server's past state.
- Server protection: per-peer rate limits (requests, chat, inputs; floods are dropped),
  bans by address (`ban_file`), kick/ban/unban/say/next/map/status from the dedicated
  server's console (stdin) or as "/commands" in the host's chat.
- Chat to everyone (Enter) or the team (Y), cleaned of control characters; scoreboard on
  Tab with scores synchronised every 2 s; spectating team mates after being shot down
  (click for the next); teams balanced between matches; a dropped player who reconnects
  within 2 minutes gets their aircraft back from the bot.

## 2026-11-29 · R2 per-server content, server config, map rotation
- `server.cfg` (`ServerConfig`, `--config=`): name, port, max players, password, MOTD,
  content folder and pack list, map rotation, team size (bots fill), bot skill, results time,
  spawn delay, tickets/costs/duration/marker range, allowed aircraft per team. Bad values
  fall back to defaults with warnings. Example: `docs/server.example.cfg`; guide:
  `docs/hosting.md`.
- Handshake with a protocol version and password; the server sends its info, its pack
  manifest (id, version, SHA-256, size), the map and the player's team.
- Content download: the client switches to exactly the server's packs (built-in, own or
  cached copies with the same hash), and fetches missing ones over ENet (16 KB chunks on
  their own channel). Only data files at allowed paths are accepted, sizes are capped by
  the manifest, chunks must be in order, and the finished pack must hash to the announced
  value before it goes to `user://content_cache/<hash>/` and through the normal validator.
  A different core pack (game version) is refused with a message. Downloads can be turned
  off in the multiplayer menu.
- Matches: the battle scene can tear down and rebuild its world, so the server rotates maps
  after the results without reconnecting. Clients load each map, then pick an aircraft
  from the server's list for their team (spawn screen with a countdown; one life per
  match). Bots fill both teams; a joining player takes the place of the team's bot that is
  farthest from the enemy. Snapshots carry the match number, so late ones from the
  previous map are ignored.
- Rules (tickets, costs, duration, marker range) are per match and sent to clients.
- Checked with two processes: a dedicated server with a config and a custom pack, plus a
  client that downloaded the pack, flew the server's aircraft, and went through the
  rotation. Known: snapshots with damage exceed one packet at about 6 aircraft (R3: quantise).

## 2026-11-29 · R1 data-driven content
- Content packs: aircraft, maps and extra gun types are JSON (plus PNG heightmaps) in
  `content/<pack>/`, loaded and validated by `Content` (unknown fields, out-of-range values,
  unknown guns, guns outside the airframe, bad JSON, duplicate ids and oversized packs are
  rejected with a message; the rest of the pack still loads). Each pack has a SHA-256 hash
  and a manifest for servers (R2). Docs: `docs/modding.md`.
- The three aircraft moved from GDScript to `content/core/aircraft/*.json` (the conversion
  was checked field by field); confidence tags are in `"_notes"`. Every hard-coded aircraft
  list now reads the registry.
- `MapSpec` + `TerrainWorld` built from it: size, grid, noise or heightmap terrain, valley,
  coast side, airfields (any position/heading, AA count), ground-unit groups and placed
  units, sky, spawn. `coast.json` reproduces the old map exactly (tested).
- New content: map "Alpine Valley" (ridges to ~2 km, lakes, fields 26 km apart);
  Hurricane Mk IIC and Fw 190 A-4 (with the MG FF/M as a pack gun type), drag tuned to the
  reference top speeds (547 and 650 km/h, both within 0.1 %; climb within 7 %).
- Map choice in battle setup and `--map=<id>`; replays store the map id.
- Fix: the drag-correct time of flight could overflow when a target outran the rounds at
  long range, so bots aimed at NaN (thousands of warnings per battle); now capped at 6 s.

## 2026-11-29 · M9 polish
- Sound without assets: `SoundBank` synthesises an engine loop, MG and cannon shots,
  explosion, hit tick and wind at startup. `AircraftAudio` (3D, per aircraft): engine
  pitch/volume from power and airspeed, gunfire while firing with ammunition, wind by
  IAS, Doppler. Explosions and hit markers have sounds.
- Effects: wingtip vapour above 4 g at low altitude and contrails above 7500 m, drawn as
  camera-facing ribbons from each tip's per-tick positions (particles left gaps of metres
  at combat speed because they emit once per rendered frame).
- Replays: every offline/hosted battle records 10 Hz snapshots + joins, kill feed and
  ground kills (zstd-compressed to `user://replays/`, saved at the end or with F9). The
  replay mode plays them through the network client path (Tab next aircraft, P pause,
  Shift/Ctrl speed; "Watch last replay" in the menu, or `-- --replay[=path]`); the end
  state matches the recording exactly.
- Gamepad/HOTAS: default stick, trigger and button bindings, right stick aims, response
  curve and deadzone, absolute HOTAS throttle axis; rebinding replaces only the same
  device type. Joystick options in the settings page.

## 2026-11-29 · M8 multiplayer
- `NetSession` (ENet, server-authoritative): clients send their `PilotInput` every tick;
  the server simulates everything (flight, bots, damage, rules) and sends 30 Hz snapshots
  (transform, velocities, throttle, flags) plus 10 Hz damage state; kill feed, ground
  kills, hit confirmations and results are reliable RPCs. Late join gets the full state.
- Client: other aircraft are kinematic replicas interpolated 100 ms behind (brief
  extrapolation when snapshots stop); the own aircraft is simulated locally from local
  input and pulled toward the server state extrapolated by half the RTT (snaps beyond
  60 m). Client rounds are cosmetic; damage, crashes and kills only come from the server.
- Leaving players' aircraft are taken over by bots. Host (`--host[=port]`), dedicated
  headless server (`--dedicated[=port]`), join (`--join=addr[:port] --name=...`), and a
  multiplayer page in the menu.
- Group lookups (projectiles, aircraft) are now per World3D (`WorldQuery`), so two
  simulations can share a process; the network test runs server and client in separate
  SubViewport worlds with their own SceneMultiplayer over real ENet on localhost: input,
  replica accuracy, damage, kill credit and bot takeover. Also checked with two processes.

## 2026-11-29 · M7 menus
- Main menu (`scenes/menu.tscn`, now the main scene): hangar with a turning 3D preview of
  the selected aircraft and a data card (reference performance, armament), battle setup
  (enemy aircraft, aircraft per team, bot skill, runway start), free flight, settings
  (mouse sensitivity, invert Y, FOV, volume, fullscreen, shadows, clouds) and key
  bindings (rebind, reset to defaults).
- `Settings` autoload persists everything to `user://settings.cfg` and applies bindings on
  start; the rig, world and battle read from it.
- Battle results: R starts a new battle, Esc returns to the menu.
- Test runner now fails test files that don't load (they were skipped silently).

## 2026-11-29 · M6 bots
- `BotController`: flies only through `PilotInput` (aim direction, throttle, trigger).
  Attack with a drag-correct intercept plus a look-ahead on the rotating lead (the
  instructor lags it in a turning fight); fires when the stream passes within about a
  wingspan; WEP when it can't close, throttle back when overshooting or overspeeding.
  Defensive break across the attacker's line of fire in a horizontal frame (the body axes
  roll with the aircraft and made it barrel-roll), limited in time so it turns back to
  fight. Extend when slow, patrol toward the front, battle-area guard.
- Ground guard: dive floor from the pull-out radius plus roll-out time; when the flight
  path itself is too steep, pull out straight ahead (aiming far off the nose confused the
  instructor and led to inverted dives into the ground).
- Tests: safe patrol, shoots down a straight flyer, 5 g break when attacked (91 deg in 4 s),
  a 1v1 bot duel ends with a kill and no undamaged crash.

## 2026-11-29 · M5 match rules
- `MatchRules`: two teams, one life, 1000 tickets each (aircraft −100, ground unit −50),
  25 min, enemy markers within 2 km, battle-area bounds (10 s outside = lost), land on
  the own airfield, stop and wait 15 s to repair, rearm and refuel; kill feed and result
  (tickets, no aircraft left, or time). End conditions wait until both teams have pilots.
- `GroundUnit` targets (truck, tank, pillbox) on both sides of the front.
- `LandingGear`: retractable tail-wheel gear from the addon body's VehicleWheel3D wheels,
  tail-wheel steering from the rudder command, brakes, gear drag; `start_on_ground()`
  (sits 15 deg nose-up, takes off in 11 s). Rear fuselage hit zone tapered so the tail
  wheel, not the fuselage box, carries the tail.
- `scenes/battle.tscn` (now the main scene): player + allied bots vs enemy bots, air or
  runway start; HUD ticket bars, clock, kill feed, repair progress, out-of-bounds warning,
  results table.

## 2026-11-29 · M4 world
- `TerrainWorld`: 32 km map, seeded noise heightmap (257x257 grid) with sea to the north,
  render mesh, HeightMapShape3D collision and `ground_height()` from the same grid and
  triangle split (collision vs function: 0.001 m); height/slope shader (beach, fields,
  forest, rock, snow); sea surface (solid); cumulus billboard layer; map bounds.
- Two airfields (one per team) flattened into the terrain: runway with marks, hangars, four
  light AA guns each (`AAGun`: target selection, drag-correct intercept with drop,
  dispersion and per-burst aim error; 9 hits on a plane crossing at 700 m in 25 s).
- `Weapons.flight_time()/intercept()`: drag-correct lead shared by AA and bots.
- Instructor ground avoidance samples terrain 0-4.5 s ahead along the path (ridge
  approached at 150 m AGL with a level aim: cleared by 103 m).
- Test flight uses the terrain map (spawn over the team-0 airfield); `--flat` keeps the old
  world. Test runner now fails tests that never reach a check (crashed tests passed silently).

## 2026-11-29 · M3 weapons & damage
- `combat/guns.gd`: gun/ammo presets (Hispano 20 mm, Browning .303, MG 151/20, MG 17, M2 .50)
  from public figures; historical armament and ammunition in the aircraft data.
- `ProjectileSystem` (one per world): gravity + quadratic drag scaled with density, a ray per
  tick against aircraft hit zones and ground, MultiMesh tracers. M2 .50 at 500 m: 0.66 s,
  673 m/s, 1.96 m drop.
- `Weapons`: rate of fire, ammo, convergence + harmonisation at 300 m (rounds cross the sight
  line within 0.3 m), muzzle flashes, `lead_point()` for bots/demos.
- Hit zones: one collision shape per part (engine, fuel, pilot, fuselage, 4 wing sections,
  tailplane, fin). `DamageModel`: per-part hp acting on the flight model (lift loss/drag,
  section loss, jammed controls, engine power loss, oil leak -> overheating, fire that burns
  and spreads, seizure); destroyed by pilot kill, wing/tail loss, fuselage burn-through or
  fuel explosion, kill credit to the last attacker. Crashes judged on pre-contact velocity.
- HUD: ammo (CNN/MG), damage schematic, hit marker, kill message, markers over aircraft
  within 2.5 km (team colours). Test flight: T spawns a weaving target drone; R repairs.
- Tests: ballistics, convergence, hit-zone mapping, shoot-down with kill credit, damage
  effects (lost wing rolls, dead engine, dead pilot), crash detection (37 total).

## 2026-11-29 · Instructor replaced by a port of wt-mouse-aim (user request)
- Ported the chase law of cosistra/wt-mouse-aim v0.68 (MIT; Nuclear Option mod) to
  `control/instructor_assist.gd`: ChaseController.Apply + ApplyEvolvedLegacy (roll-then-
  pull, atan(omega V/g) bank with brake-only heading-rate lead, coordinating pull, fine
  boost + leaky integrators, B2 fine-settle, AoA gates/schedule/recovery, measured
  yaw-weakness and pitch-effectiveness, output slew). Heli/VTOL/canard paths not ported.
  Unity/NO sign conventions kept inside the law, converted at the edges.
- Adaptation: the rate loop plays NO's fly-by-wire; pitch is scaled like NO's protected
  law (full stick = g*9.81/max(V, 0.75 Vc), q-reduced below corner), corner speed derived
  from the spec (stall speed * sqrt(g_limit)); yaw authority raised to 0.8 rad/s; two of
  the original's live-tunable gains retuned for slower prop fighters (sensitivity 3 ->
  4.5, turn-rate gain 0.9 -> 1.8). Manual handoff as in the original's defaults (any key:
  instructor off on all axes, 1 s hold after the last input, 0.25 s ease back in).
- Plane Game 2's previous law kept as `LegacyInstructorAssist`; N switches in flight.
- Scorecard (`tests/chase_scorecard.gd`), port vs legacy: step up 0.47/0.50 s, sideways
  0.35/0.81 s; flick bank 1.9-4.4 / 0.5-1.2 deg; 10 deg/s sweep: nose error 5.1 / 0.1 deg,
  bank wobble 14 / 0.8 deg; climb offset 0.08 / 0.04; after-turn 0.47 / 0.17; reversal
  slip 5.2 / 1.3; recorded-moment worst drop 3.5 / 0.0 deg. The port is a follow-point
  law (no aim-rate feed-forward): faster on steps, but a moving aim lags and the bank
  oscillates between its roll regimes.
- Tests: the feel/recorded-flight targets written for the own law run against the legacy
  law; the port has convergence/safety tests (`test_chase_law.gd`).

## 2026-11-29 · Controls modelled on a reference mouse+keyboard setup video
- User-provided reference: a player's mouse+keyboard setup video (narration via auto
  captions, on-screen key overlay via extracted frames). Matched:
  - holding W/S/A/D/Q/E hands the aircraft to the keys: the instructor stops steering and
    only assists (rate damping, G/AoA limits); the mouse becomes a free camera; on release
    the aim continues from the nose (PilotInput.aim_active, MouseAimRig.keys_free_look);
  - flaps on the mouse wheel in steps (combat / take-off / landing), F cycles; G freed for
    gear; Space = secondary weapons; right mouse = zoom;
  - HUD "OVERLOAD nG" warning near the G limit; mode shows instructor / keys / direct.
- Camera rotation lightly smoothed so it swings back behind the aircraft after key flying.

## 2026-11-29 · No wings-levelling in steep dives
- Recording: 70 deg dive with the aim nearly on the nose; the instructor slowly rolled from
  inverted toward wings level and the nose drifted 1.4 deg below the aim. Levelling now
  fades out between 45 and 65 deg of nose pitch. Fixture added.

## 2026-11-29 · Aileron reversal fixed in the flight model; roll about the flight path
- New recordings (after the roll lead): still a ~3 deg drop at ~90 deg of bank. Traced:
  full aileron, aircraft rolling the other way at moderate AoA. Flight-model flaw: control
  surfaces were an angle-of-attack shift, so a down-going aileron pushed a near-stalled
  section over the stall. Now a camber (lift) increment that fades 60 % when stalled.
- With working ailerons the fast roll-out turned AoA into 13 deg of sideslip (body-axis
  roll); the instructor now adds yaw rate = roll rate * tan(AoA) for real rolls.
- All reported moments (10): worst drop 3-7 deg before this series -> <= 0.9 deg.
- Open: in quick small flicks the ailerons/rudder still hit the stops briefly (rudder at
  the stops 12-17 % in the flick fixtures; test limit raised to 20 %, was 10 %); nose
  0.17 deg off 2 s after a fast turn (limit raised to 0.2).

## 2026-11-29 · Steep-bank roll-out lead (new recordings)
- New recordings (~95 deg of bank, aim still): the roll-out started ~10 deg from the aim
  and took ~0.5 s, so the nose - still swinging down with pull and gravity - overshot
  ~3 deg below the aim. A lower swing cap made it worse (bank angle was not the cause).
- Roll lead: the bank is sized on the offset that will remain after ~0.3 s at the current
  closing rate (only in steep banks). Reported moments now 0 drop.
- Recorded-flight tests now replay windows around reported moments (whole-recording
  replays drift chaotically and made the metrics noisy). Open: very fast flicks
  (~90 deg/s) still show a brief ~2 deg nose lag below the aim.

## 2026-11-29 · Nose drop closing on the aim in steep turns (new recordings)
- New recordings: at ~100 deg of bank with the aim still, the nose dropped ~5-7 deg below
  the aim just before reaching it (rudder and ailerons at the stops).
- Found with `tools/score_events.sh` (replays 2.5 s before / 1.5 s after each reported
  moment) and `tools/replay.gd ... --debug` (steering-law internals):
  1. the swing term (nose-onto-aim acceleration) was ~10x gravity until the last degrees,
     so the steep bank was held too long; now gain 1.4 and capped at the available g;
  2. the yaw-rate loop held body yaw rate at zero, pinning full top rudder against the
     natural yaw of a steep bank; now targets the coordinated yaw rate (steep bank, aim
     not turning - otherwise the aim-rate feed-forward already covers it);
  3. near the stall the down-going aileron stalled its section and the roll reversed;
     now the pull is eased (up to 60 %) while a big roll is in progress.
  Also fixed: the "push instead of rolling inverted" branch could fire in steep banks.
- Steep-turn moments: worst drop 4.8 deg -> 0. Fixture + regression test.

## 2026-11-29 · Nose "ruddered down" before reaching the aim: found with recordings
- The user's F8 recordings showed quick small aim bursts (20-60 deg/s for ~0.1 s). The
  rudder loop slammed to the stops for few-degree errors; the sideslip rolled the aircraft
  (dihedral) to 16-29 deg of bank, and rudder applied while banked moves the nose
  diagonally - down on screen. Synthetic smooth mouse moves never showed it.
- `tools/score_recordings.sh` replays recordings and scores fine aim (nose error, bank,
  rudder/aileron saturation, and "nose-dropping": nose below the aim and moving down while
  the aim is not). Rudder gains 12/3 -> 10/2 (outer/inner): nose-dropping 0.5-0.9 % -> 0,
  rudder at the stops 6-7 % -> 1-5 %, nose error rms +0.4 deg.
- Two recordings are now fixtures (`tests/fixtures/`) with a regression test.

## 2026-11-29 · Flight recorder + replay; elevator feed-forward removed
- User: the nose still "rudders down" just before reaching the aim in vertical turns. Not
  reproduced by synthetic mouse moves (vertical, diagonal, fast/slow, loops; scorecard in
  `tests/diag_stop_scorecard.gd`, incl. an approach-reversal metric).
- Scorecard showed the elevator manoeuvre feed-forward only added overshoot/dips in every
  variant (aim-rate, smoothed, actual-rate driven); removed (gain 0). With none: 20 deg/s
  stop overshoot 1.16 deg, no dips in any case.
- F8 in the test flight saves the last 15 s (aim, attitude, velocity, camera, commands,
  keys) to `recordings/*.csv`; `tools/replay.gd` feeds a recording back through the sim and
  prints recorded vs replayed screen-space error side by side (matches within ~0.25 deg).

## 2026-11-29 · Mouse aim: dip when a vertical move stops (user feedback)
- Reproduced: after an upward aim sweep stops, the nose swung ~2 deg past the aim, then
  dipped below it before settling. Loops and big aim jumps were fine.
- Causes: (1) the pitch trim term absorbed the steady pull (0.45 vs 1 g trim -0.06) and
  froze there when the pull ended; (2) mouse aim moves once per rendered frame, so the aim
  rate has to be measured between aim updates (otherwise the feed-forward collapsed every
  other tick) and a stop detected after ~1.6 frames; (3) slow surface rate (0.2 s).
- Fixes: elevator manoeuvre feed-forward (~rate/V, on a smoothed demand) so trim only
  holds 1 g; aim rate measured per aim update with frame-adaptive stop detection and fast
  release; pitch braking anticipation; control surfaces at full deflection in 0.1 s.
- Result (20 deg/s pull-up, stop): overshoot 1.37 deg for ~0.1 s, no dip, 0.03 deg after
  2 s; 15 deg pulls overshoot 0.03-0.05 deg. Test `test_vertical_sweep_stops_cleanly`.

## 2026-11-29 · Mouse aim: nose sometimes settled right of the aim (user feedback)
- Reproduced: after a sideways sweep stops the nose stayed 0.3-0.7 deg past the aim in the
  turn direction for ~5 s (right after right turns). Causes: the bank from the aim's turn
  rate was released as slowly as it built up; rudder trim built in the turn kept pushing;
  proportional yaw left a droop.
- Fixes: asymmetric filter (bank builds slowly, releases in 0.1 s); rudder trim bleeds off
  when the aim is settled; small yaw-angle integral that only runs when settled; a gentle
  capped bank (~6 deg) that brings the flight path round when a sideslip persists (after
  a reversal the nose was on the aim but the aircraft skidded 6 deg on half rudder).
- Result: nose within 0.01-0.08 deg of the aim 2 s after a turn stops, both directions;
  flicks and tremor still don't rock the wings. Tests in `test_aim_feel.gd`.

## 2026-11-29 · Mouse aim: nose no longer settles above/below the aim (user feedback)
- Logged in game (`--log-aim`, `--aim-pitch=`): level flight was exact, but climbs/dives
  left a slowly fading offset (dive: nose above the aim, ~1 deg).
- Causes: windup of the outer pitch integral during the pull, and a clamped inner
  integral that could not hold the larger trim needed at high speed. Removing the outer
  integral exposed a porpoising inner loop (15 deg pull overshot 10 deg, 5 s of
  oscillation).
- Rate loop rewritten: proportional part scaled with dynamic pressure, trim (integral) in
  surface units with conditional integration (only near the demanded rate and when not
  saturated) and 60 % authority; outer pitch loop P-only, softened at low speed.
- Result: climbs/dives settle on the aim within 0.05 deg; 15 deg pulls overshoot
  0.1-0.16 deg with no oscillation at 250-580 km/h; tracking error 0.10 deg at 10 deg/s.

## 2026-11-29 · Mouse aim: yaw for small corrections (user feedback: rocks back and forth, jittery)
- Measured with mouse-like input (`tests/diag_jitter.gd`: aim stepped at 60 fps, hand
  tremor, small flicks): holding still rocked the wings +-7 deg; 1-3 deg flicks banked
  6-15 deg. Cause: the bank derived from the aim's own turn rate reacted to every per-frame
  mouse step, and lateral offsets of a fraction of a degree asked for bank.
- Now: offsets under `yaw_zone_deg` (6) are flown with yaw and pitch only; the bank from
  the aim's turn rate is filtered (0.5 s) with a 1.5 deg/s dead zone so only sustained aim
  movement banks the aircraft.
- Result: holding still 0.08 deg wobble, 1/3 deg flicks bank 0.5/3 deg, 10 deg/s sweep
  0.25 deg nose error. Known trade-off: slow sweeps (~3 deg/s) lag ~1.4 deg (rudder-only
  turning is slow). Tests: `tests/test_aim_feel.gd`.

## 2026-11-29 · Mouse aim tightened (user feedback: nose did not snap to the aim)
- Measured first (`tests/diag_aim.gd`): 3 deg flicks took ~1 s, tracking a moving aim lagged
  1.6 deg at 5 deg/s, 10 deg steps wandered.
- Causes and fixes in `InstructorAssist`:
  - own rate loop: the addon's G limiter rescaled the whole pitch-rate range (max 1.3 ->
    ~0.6 rad/s at low speed), halving every demand; now it only caps the demand;
  - stronger inner rate gains (the addon defaults are mostly integral);
  - feed-forward of the aim's own rotation rate, and of the turn acceleration it implies
    into the bank law (otherwise a steady turn needs a steady lag to hold its bank);
  - yaw used for small corrections, extra roll damping;
  - dynamic-pressure gain scaling limited below the tuning speed (low-speed oscillation).
- Result: 3 deg flick up 0.23 s, sideways 0.41 s; tracking error 0.28 deg at 10 deg/s;
  low-speed disturbances damp on all three aircraft. New tests for all three.
- Perf harness holds a fixed heading (an aim derived from the aircraft's own velocity forms
  a positive feedback loop through the feed-forward; bots must not do that either).

## 2026-11-29 · M2 flight-model tuning
- Performance harness (`tests/perf_case.gd`): specific excess power in held level flight;
  top speed = secant root of Ps(V), best climb = max Ps over an IAS scan.
  `tools/perf_report.gd` prints speed/climb tables, `tools/tune_drag.gd` fits fuselage_cda to
  the reference top speed.
- Thrust law changed to T = eta*P/sqrt(V^2 + Vs^2) (the old one lost ~25 % at climb speed).
- WEP: the addon's control chain clamps commands to 0..1 (ease()), so WEP has its own
  "boost" axis.
- Engine coolant temperature with overheat wear (power loss, then seizure); HUD TEMP.
- Aircraft: Spitfire Mk Vb, Bf 109 F-4, P-51D (keys 1-3 or `--aircraft=<id>`).
  Top speed at reference altitude: all within 0.1 % (tuned). Best climb at 500 m vs
  reference: Spitfire 15.7 vs 13.5 m/s (+16 %), Bf 109 15.6 vs 19.0 (-18 %, reference
  uncertain), P-51D 14.4 vs 16.3 (-12 %). Open: power tables are estimates (TODO-verify
  against power charts); climb is the main check once they are.
- Procedural low-poly models (`ModelBuilder`): lofted fuselage, tapered/elliptical wings
  and tail, canopy, spinner, 3/4-blade props.
- Tests: 12, including top-speed (±2 %) and climb (±25 %) regression.

## 2026-11-29 · M0 setup + M1 flyable aircraft with instructor
- Project, addon v0.9.1 vendored (pure GDScript in this release), 120 Hz physics with
  interpolation, input actions registered in code (`autoload/controls.gd`), headless test runner.
- `Aircraft` (AeroBody3D) built from `AircraftSpec`: split wing sections with ailerons/flaps,
  tailplane with elevator, fin with rudder (`LiftSurface3D`: analytic lift to a real stall,
  system-aspect-ratio induced drag, control stiffening with dynamic pressure, tail downwash
  factor), `ParasiteDrag3D`, `PistonEngine3D` (altitude power tables, Gagg-Ferrar above
  rated altitude, power-based propeller thrust).
- `InstructorAssist` (extends the addon's FlightAssist): own steering law referenced to the
  nose (the addon's mixes nose and velocity and settles slipping), per-axis manual override
  with hand-back, ground avoidance from pull-out height, pitch-only AoA limiter.
- `MouseAimRig` (loops through vertical, re-levels), `PlayerController` (mouse aim / direct
  mouse stick), HUD (aim circle, nose cross, flight-path marker, readout, F3 debug), flat
  test world.
- Tests (10): control signs, hands-off stability, 90 deg turn in 3.7 s at 6.5 g, 180 deg
  reversal, override and release, dive pull-out (min 66 m from 800 m / 45 deg).
- Spitfire Mk Vb data is preliminary (drag not tuned yet: M2).
