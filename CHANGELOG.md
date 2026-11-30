# Changelog

## 0.14.0 (2026-11-30)

- New mouse-aim mode: a neural network trained to bring the nose onto the aim and settle there
  in the least time. Choose "Mouse aim: neural network" in Settings or tick "Neural network
  mouse aim" in the Esc menu; the hand-tuned instructor stays the default.
  - The network corrects the instructor's commands from the aim and the aircraft's state.
    Within 2 degrees of the aim its correction fades out and the instructor holds the aim.
    The g and AoA limiters, ground avoidance and the key override work as before.
  - Trained with evolution strategies in the game's own physics on 16 aircraft
    (`tools/nn/train.py`). It also flies aircraft it never trained on.
  - Validation flights (lower is better): 2.55 against 3.40 for the instructor; 3.00 against
    3.75 on the untrained aircraft. A Spitfire reaches a 30 degree aim in 1.5 s instead of
    2.2 s, and a 90 degree aim in 4.9 s instead of 6.9 s.
- Network protocol unchanged (4). Online, the neural mode needs a 0.14 server; a 0.13 server
  flies your aircraft with the instructor.

## 0.13.1 (2026-11-30)

- HUD: pitch, roll and yaw commands (what goes to the control surfaces, after the instructor)
  in the bottom right corner, as bars with percentages.
- Fix: the HUD had no size, so the damage panel, "OVERLOAD", "PULL UP", kill notices and
  messages were drawn off-screen or in the top left corner. The same fix for the spawn screen
  and the menus.

## 0.13.0 (2026-11-30)

- Mouse aim: zooming slows the mouse down to match the magnification, so the aim circle moves
  as far on screen as without zoom (fine aiming while zoomed is no longer twitchy).
- New slider "Instructor response (smooth .. sharp)" in Settings and the Esc menu. The middle
  is the previous behaviour; smooth flies the nose to the aim more gently, sharp more firmly
  (Spitfire, 15 degree aim change: 1.8 / 1.3 / 0.9 s). Heavy aircraft keep their full roll
  authority on smooth.
- Network protocol 4 (the input carries the response setting): 0.12 clients and servers can't
  play with 0.13 ones; update both.

## 0.12.10 (2026-11-30)

- Stronger push in mouse aim, always on (0.12.9 had it as a setting; the setting is gone). The
  instructor may push to 60 % of the aircraft's positive g limit instead of its own negative
  limit, e.g. the Spitfire's full push goes from -2.6 g to about -3.4 g, where its wing
  reaches its limit. Bots keep the normal limits.

## 0.12.8 (2026-11-30)

- Online: clients process server updates every physics step, so other aircraft move
  smoothly on slower computers too (updates arrived in clumps there).
- The 0.12.7 release build stopped on that test; 0.12.8 includes its change (below).

## 0.12.7 (2026-11-30, not published)

- Imported propellers spin about the right axis. Each model's propeller nodes have their own
  frame, so a fixed axis made them tumble sideways; the axis is now worked out per propeller
  (the one pointing along the nose). All 307 propellers of the 243 models were checked.

## 0.12.6 (2026-11-30)

- Release builds for 0.12.1, 0.12.3, 0.12.4 and 0.12.5 stopped on intermittent test
  failures, so they were never published; 0.12.6 contains all of their changes (below).
- The network latency test uses fixed (seeded) simulated packet loss.
- Fix: AA guns (and aircraft guns) could fire into another world's projectile system while
  that one was being removed (the cause of the intermittent test failure).

## 0.12.4 (2026-11-30)

- **Stronger rudder in mouse aim** (Settings, or the Esc menu in flight): the instructor uses
  twice the rudder, so small sideways corrections happen more on the rudder and less by
  banking (a 5 deg aim step is taken about 20 % faster, still without wobble). It works
  online too.

## 0.12.3 (2026-11-30)

- Flight keys now **override** the mouse aim instead of switching it off: a held key takes
  over its own axis (pitch, roll or yaw) while the instructor keeps flying the others and the
  aim stays where you put it; on release the aircraft flies back to the aim. The earlier
  behaviour (keys take over the whole aircraft, the mouse looks around) is a choice in Settings.

## 0.12.2 (2026-11-30)

- Imported models: in battles only the first aircraft of each type showed its model; every
  copy does now.
- Imported propellers show their blurred spinning disc at speed instead of strobing
  blades, and national markings no longer flicker against the skin (OpenIL2 tools 0.3.0).
  Run Aircraft models → Import models again to get both.
- Free flight has its own page: pick the aircraft (by nation, sorted by year) and the map.
  In the air, Esc → Change aircraft. The number keys no longer switch aircraft, and the
  target drone (T) is the same type as yours.

## 0.12.1 (2026-11-30)

- Imported IL-2 models: about 70 aircraft (most Japanese and US Navy types, and others)
  were pink. Their skins sit in a different camouflage folder than the default. The
  importer (OpenIL2 tools 0.2.0) now tries every season and skips 1×1 placeholder
  textures.
- The importer now requests exactly the aircraft the game has, including three that are
  AI-only in some IL-2 versions (BI-6, D.XXI Danish and Dutch), so they get their models
  too. Run Aircraft models → Import models again to update.

## 0.12.0 (2026-11-30)

- **243 aircraft**: every flyable type of IL-2 Sturmovik 1946 (except the Mistel
  composite), from the I-15 and U-2 to the Me 262 and Me 163. Their flight data comes from
  approximate public figures, with each value's source noted; each is tuned to its
  published top speed. Bombers fly with their forward guns for now; turrets and bombs come
  later.
- Multi-engine aircraft, jet and rocket engines, and tricycle landing gear.
- 32 new gun types, from the ShKAS to the BK 7,5.
- Optional: the original aircraft models from your own IL-2 Sturmovik 1946 install (menu →
  Aircraft models). They stay on your computer and are never shared; nothing of IL-2 is
  shipped.
- Aircraft lists can be filtered by nation and are sorted by year.
- Bots climb only as steeply as their airspeed allows.

## 0.11.0 (2026-11-30)

- **Plane elo** replaces battle ratings: every aircraft has a plane elo from 0 to 100
  (Hurricane IIC 35, Spitfire Vb 40, Bf 109 F-4 40, Fw 190 A-4 45, P-51D 50). Official
  battles mix aircraft within 10 points; the official matchmaker moves each aircraft's
  plane elo by at most one point a day, following battle results.
- Official battles connect to the official server (77.42.18.89) by default.

## 0.10.0 (2026-11-29)

- **Official battles**: matchmaking by battle rating. Pick an aircraft and queue; battles
  mix aircraft up to 1.0 BR below the highest in them, and bots fill empty places after a
  minute. Every aircraft has a BR (Hurricane IIC 3.3, Spitfire Vb 3.7, Bf 109 F-4 3.7,
  Fw 190 A-4 4.0, P-51D 4.3). The official matchmaker adjusts BRs slowly from battle
  results (aircraft statistics only; players stay anonymous).
- The matchmaker (`matchmaker/`), matchmade battle servers and deployment files
  (`deploy/`, `docs/official-server.md`) for running the official server.
- The hangar shows each aircraft's BR.
- Network protocol 3: 0.10 can't play with 0.9 servers or clients.

## 0.9.1 (2026-11-29)

- Fix: the release builds ignored scene paths on the command line, so the dedicated
  server (and `--join` from a terminal) did not start. The game now reads its start
  options itself: `-- --dedicated`, `--host`, `--join=<addr>`, `--replay`, `--battle`,
  `--training`, `--free-flight` (see `docs/hosting.md`).
- Free flight: Esc opens the pause menu.
- The release build is now started and checked automatically before it is published.

## 0.9.0 (2026-11-29): first public test release

Realistic WWII air combat against bots or online.

**Flying and fighting**
- Five aircraft on a full aerodynamic model, tuned to published top-speed and climb
  figures: Spitfire Mk Vb, Hurricane Mk IIC, Bf 109 F-4, Fw 190 A-4, P-51D Mustang.
- Mouse aim with an instructor that flies where you point; take over with the keys at any
  time, or fly in direct mode. Gamepad and HOTAS support.
- Guns with real ballistics, convergence and tracers. Damage to wings, tail, controls,
  engine, fuel and pilot; fires and oil leaks.
- Landing gear, flaps, brakes; take off from the runway, or land on your airfield to repair,
  rearm and refuel.

**Battles**
- Two teams, one life per match, tickets, ground targets, airfield AA, enemy markers at close
  range, a battle area, a 25-minute clock and a results screen.
- Bots that attack, defend and avoid terrain, filling both teams.
- Two maps: Channel Coast and Alpine Valley.

**Multiplayer**
- Server-authoritative online play over ENet, tested with 200 ms latency and packet loss.
- Server browser: LAN discovery, favourites and an optional master server
  (`master/master_server.py`).
- Dedicated servers with `server.cfg`: map rotation, team size, rules, allowed aircraft,
  password, bans, and a console (kick, ban, say, next map, status).
- Chat, live scoreboard, spectating team mates after being shot down, and reconnecting
  within two minutes to get your aircraft back.
- Servers can offer their own aircraft and maps. Joining players download them, checked by
  hash and validated, and they never contain code.

**Everything else**
- Training, a welcome screen and a pause menu.
- Replays of every battle.
- Settings: video (vsync, anti-aliasing, resolution scale), units (metric or imperial),
  colour-blind team colours, key rebinding.
- Synthesised engine, gun and wind sounds; vapour trails and contrails.
- Content packs for new aircraft, maps and guns (`docs/modding.md`).

**Downloads**
- `plane_game_2-0.9.0-linux-x86_64.tar.gz`: the game for Linux (run `plane_game_2.x86_64`).
- `plane_game_2-0.9.0-windows-x86_64.zip`: the game for Windows (run `plane_game_2.exe`).
- `plane_game_2-server-0.9.0-linux-x86_64.tar.gz`: dedicated server for Linux
  (`docs/hosting.md`).
- `plane_game_2-0.9.0.pck`: the platform-independent game data (used by the Flathub build).
- `SHA256SUMS`: checksums.

Known limitations: online play has been tested on one machine with simulated network
conditions, not yet across the internet. Models and sounds are generated by code and are
placeholders for now. This game was developed with the help of an AI coding assistant
(`AI_DISCLOSURE.md`).
