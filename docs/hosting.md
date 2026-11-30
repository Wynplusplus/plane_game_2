# Hosting a server

Plane Game 2 servers are **server-authoritative**. The server simulates the whole battle,
including flight models, bots, damage and rules. Players send only their controls. Bots
fill the teams, and each joining player takes a bot's place. When a match ends, the results
stay up for a while, then the next map in the rotation starts.

## Quick start

```sh
# Release server build (plane_game_2-server-<version>-linux-x86_64.tar.gz):
./plane_game_2-server.x86_64 -- --dedicated --config=server.cfg
# From source:
godot --headless --path . -- --dedicated --config=server.cfg
```

Copy `docs/server.example.cfg` to `server.cfg` and edit it; every key is explained there.
Without `--config`, the server uses the command-line options instead (`--dedicated=<port>
--map=<id> --bots=<per team> --skill=<0..1>`).

Players join through **Multiplayer → Join battle** (address and port), or with
`./plane_game_2.x86_64 -- --join=<address>:<port> --name=<pilot> [--password=<pw>]`.

Open the UDP ports in your firewall/router: the game port (24680 by default) and the
**status port** (game port + 1), which answers server-browser queries (name, map,
players, ping). Players on your LAN find the server automatically.

## Console

A dedicated server started from a terminal reads commands on standard input:
`status`, `kick <name|id>`, `ban <name|id>` (by address, saved to `ban_file`),
`unban <address>`, `say <text>`, `next` (end the match now), `map <id>` (end it and play
that map next), `help`, `quit`. The host of a listen server can type the same commands in
chat with a leading `/` (for example `/kick Joe`). Use `--no-console` when running without
a terminal.

## Server list (master server)

`master/master_server.py` is the small service behind the in-game internet list (Python 3
standard library only): `python3 master/master_server.py --port 8080`. Servers with
`public=true` and `master_url` set announce themselves every 30 s. The master then queries
their status port and lists them only if they answer. Entries expire after 90 s. Players
enter the master URL in the multiplayer menu. Tests: `cd master && python3 -m unittest`.

## Custom content

Put content packs (see `docs/modding.md`) into the folder named in `[content] dir`.
Each subfolder is one pack. A joining player who is missing a pack, or has a different
version of it, downloads it from your server. Pack files are data only and are validated on
both sides, so packs can't run code on players' machines. Downloads are cached by hash in
the player's `user://content_cache/`.

- Limits: 32 MB and 1024 files per pack. Downloads run at about 2 MB/s per player.
- Players can turn downloads off. They then can't join servers whose packs they don't have.
- A server running a different game version (a different `core` pack or network protocol)
  refuses the connection with a message.

## Where `user://` is

| Install | Folder |
|---|---|
| Run from source / export on Linux | `~/.local/share/godot/app_userdata/Plane Game 2/` |
| Flatpak | `~/.var/app/<app id>/data/godot/app_userdata/Plane Game 2/` |
| Windows | `%APPDATA%\Godot\app_userdata\Plane Game 2\` |

Replays of every match on the server are saved in `user://replays/`.
