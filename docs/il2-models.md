# Showing the original IL-2 Sturmovik 1946 aircraft models

Plane Game 2 comes with simple built-in aircraft models. If you own **IL-2 Sturmovik 1946**,
the game can show the original aircraft models and skins from your own copy instead.

- **Your files stay on your computer.** The models are read from your installed copy and
  never shared with other players, servers or anyone else. Plane Game 2 itself contains no
  IL-2 files.
- **Battles don't change.** Flight, damage and online battles work exactly as before; the
  models are only a different look.

## What you need

- IL-2 Sturmovik 1946 installed, version 4.13 or later, bought on GOG or Steam. It must be
  installed, not just in your library. Through Heroic on Linux is fine.
- Plane Game 2 0.12.3 or later.
- About 200 MB of free disk space.
- An internet connection the first time. The game downloads the small importer program, about
  3 MB.

## Setup in the game (recommended)

1. Start Plane Game 2 and choose **Aircraft models** in the main menu.
2. Check the **IL-2 Sturmovik 1946 folder**. The game looks in the usual places:
   - Linux (Heroic): `~/Games/Heroic/IL-2 Sturmovik 1946`
   - Linux (Steam): `~/.local/share/Steam/steamapps/common/IL-2 Sturmovik 1946`
   - Windows (GOG): `C:\GOG Games\IL-2 Sturmovik 1946`
   - Windows (Steam): `C:\Program Files (x86)\Steam\steamapps\common\IL-2 Sturmovik 1946`

   If yours is somewhere else, type the path of the folder that contains `files.SFS`.
3. Click **Download the importer**. This fetches the OpenIL2 exporter (open source, GPL) from
   [its release page](https://github.com/Wynplusplus/open1946_enhanced/releases). The game
   checks its checksum before using it.
4. Click **Import models**. Importing all 243 aircraft takes about a minute, and the page
   shows progress.
5. Done. Every aircraft now uses its original model in the hangar, in battles and in free
   flight.

**Use imported models** on the same page switches between the original and built-in models at
any time. **Remove imported models** deletes them.

After updating Plane Game 2, click **Import models** once more. A newer version may come with an
improved importer (for example, the 0.12.x updates fixed pink skins, propellers and flickering
markings).

### Flatpak version

The Flatpak version can read your home folder, so it finds Heroic and Steam installs
automatically. If IL-2 is on another drive, give the game access to it, for example:

```sh
flatpak override --user --filesystem=/mnt/games:ro io.github.Wynplusplus.plane_game_2
```

## Manual setup (without the menu)

If you'd rather run the importer yourself:

1. Download `il2-linux-x86_64` or `il2-windows-x86_64.exe`, plus `SHA256SUMS`, from the
   [OpenIL2 tools release](https://github.com/Wynplusplus/open1946_enhanced/releases) that your
   Plane Game 2 version uses. The version is in `ui/model_import.gd`, `TOOL_VERSION`. Check the
   file against `SHA256SUMS`.
2. Run it on your install, writing into Plane Game 2's model folder:

   ```sh
   # Linux (Plane Game 2 run from a release or from source with Godot)
   ./il2-linux-x86_64 --root "$HOME/Games/Heroic/IL-2 Sturmovik 1946" export-aircraft \
       --out "$HOME/.local/share/godot/app_userdata/Plane Game 2/il2_models"
   ```

   ```bat
   rem Windows
   il2-windows-x86_64.exe --root "C:\GOG Games\IL-2 Sturmovik 1946" export-aircraft ^
       --out "%APPDATA%\Godot\app_userdata\Plane Game 2\il2_models"
   ```

   The model folder is in a different place for some ways of running the game:

   | Running Plane Game 2 | Model folder |
   |---|---|
   | Release build or source on Linux | `~/.local/share/godot/app_userdata/Plane Game 2/il2_models` |
   | Plane Game 2 Flatpak | `~/.var/app/io.github.Wynplusplus.plane_game_2/data/godot/app_userdata/Plane Game 2/il2_models` |
   | From source with the Godot Flatpak | `~/.var/app/org.godotengine.Godot/data/godot/app_userdata/Plane Game 2/il2_models` |
   | Windows | `%APPDATA%\Godot\app_userdata\Plane Game 2\il2_models` |

   Without `--class` options the exporter writes every flyable aircraft. The menu's
   import also includes the few aircraft that some IL-2 versions only have as AI planes.
3. Start Plane Game 2. The folder holds one `.glb` file per aircraft plus `index.json`, and the
   game picks them up automatically.

## Troubleshooting

| Problem | What to do |
|---|---|
| "No IL-2 Sturmovik 1946 install found" | Point the folder field at the folder that contains `files.SFS`. |
| Download fails | Check your internet connection. Or download the importer by hand (see above) and put it in the game's `tools` folder, next to `il2_models`. |
| "did not match its checksum" | The download was damaged or changed, so the game deleted it. Try again later. |
| Pink aircraft, flickering markings, strobing propellers | These came from older importers. Click **Import models** again. |
| An aircraft still shows the built-in model | Your IL-2 version may not have that aircraft, or the import was older than the aircraft list. Import again. |
| The game feels slow with imported models | They are more detailed than the built-in ones. Turn **Use imported models** off, or lower the 3D resolution in Settings. |

Still stuck? Open an issue on [GitHub](https://github.com/Wynplusplus/plane_game_2/issues). Say
which aircraft, your operating system and how you run the game. Don't attach IL-2 files.

## Why it works this way

IL-2 Sturmovik 1946's models and textures belong to its makers, so Plane Game 2 can't include
them. The importer reads your own installed copy, the same way a game's own model viewer would.
The exported files stay in your user folder. The importer is a separate open-source program
(OpenIL2, GPL), and Plane Game 2 only loads the standard glTF files it writes. Details:
[legal notes](legal.md).
