# Hosting a server

Contrail servers are **server-authoritative**. The server simulates the whole battle,
including flight models, bots, damage and rules. Players send only their controls. Bots
fill the teams, and each joining player takes a bot's place. When a match ends, the results
stay up for a while, then the next map in the rotation starts.

## Quick start

```sh
# From the game folder (or with the exported headless server binary):
godot --headless --path . res://scenes/battle.tscn -- --dedicated --config=server.cfg
```

Copy `docs/server.example.cfg` to `server.cfg` and edit it; every key is explained there.
Without `--config`, the server uses the command-line options instead (`--dedicated=<port>
--map=<id> --bots=<per team> --skill=<0..1>`).

Players join through **Multiplayer → Join battle** (address and port), or with
`-- --join=<address>:<port> --name=<pilot> [--password=<pw>]`.

Open the UDP port (24680 by default) in your firewall/router.

## Custom content

Put content packs (see `docs/modding.md`) into the folder named in `[content] dir`.
Each subfolder is one pack. A joining player who is missing a pack, or has a different
version of it, downloads it from your server. Pack files are data only and are validated on
both sides, so packs can't run code on players' machines. Downloads are cached by hash in
the player's `user://content_cache/`.

- Limits: 32 MB and 256 files per pack. Downloads run at about 2 MB/s per player.
- Players can turn downloads off. They then can't join servers whose packs they don't have.
- A server running a different game version (a different `core` pack or network protocol)
  refuses the connection with a message.

## Where `user://` is

| Install | Folder |
|---|---|
| Run from source / export on Linux | `~/.local/share/godot/app_userdata/Contrail/` |
| Flatpak | `~/.var/app/<app id>/data/godot/app_userdata/Contrail/` |
| Windows | `%APPDATA%\Godot\app_userdata\Contrail\` |

Replays of every match on the server are saved in `user://replays/`.
