# Content packs (aircraft, maps, guns)

Plane Game 2 loads its aircraft, maps and extra gun types from **content packs**: folders of
JSON files (plus optional PNG heightmaps). They hold data only. A pack can't contain or run
code, so a server can hand its packs to every player who joins.

## Where packs live

| Folder | What |
|---|---|
| `res://content/core/` | The built-in pack (shipped with the game). |
| `user://content/<pack>/` | Your own packs. On Linux this is `~/.local/share/godot/app_userdata/Plane Game 2/content/`; with the Flatpak, look under `~/.var/app/<app id>/data/`. |
| `user://content_cache/<hash>/` | Packs downloaded from servers (managed by the game). |

Packs load at start, `core` first. Everything is checked on load. A file with a mistake is
skipped, and the problem is printed (`content: <pack>/<file>: <field>: <problem>`); the rest
of the pack still loads.

## Layout

```
mypack/
  pack.json              {"id": "mypack", "name": "My pack", "version": "1", "author": "...", "description": "...", "format": 1}
  aircraft/<id>.json     one aircraft each; the file name must equal its "id"
  guns/<id>.json         extra gun types (the id is the file name)
  maps/<id>.json         one map each; the file name must equal its "id"
  maps/<name>.png        optional heightmap used by a map
```

Ids are identifiers: letters, digits and `_`. They must be unique across all loaded packs.
Limits: 1024 files, 32 MB per pack, 512 KB per JSON file, and heightmaps of up to 1025×1025
pixels.

Keys that start with `_` are comments: `"_about"` for a description, and `"_notes"` for a
note per field. Use `_notes` to say where each number comes from:
**A** published figure, **B** derived from published figures, **C** estimate,
**T** tuned to meet a reference.

## Aircraft

The easiest start is a copy of a core aircraft (`content/core/aircraft/*.json`). Change the
`id`, `display_name` and the numbers. Every field of `AircraftSpec`
(`aircraft/aircraft_spec.gd`) can be set. Fields you leave out keep their defaults. Unknown
fields are errors. Allowed ranges are in `AircraftSpec.LIMITS`.

- Units are SI unless the name says otherwise (`_deg`, `_kmh`).
- Axes: −Z forward, +Y up, +X right, with the origin at the centre of gravity.
- `power_mil` / `power_wep`: `[[altitude_m, hp], ...]`, altitude rising, up to 16 points.
- `guns`: `[{"gun": "<gun id>", "pos": [x, y, z], "rounds": n}, ...]`, up to 16 guns.
  Gun ids are the built-in ones (`hispano_20`, `browning_303`, `mg151_20`, `mg17`, `m2_50`)
  or any gun type from a loaded pack (core adds `mg_ff_m`).
- `paint`: `"#rrggbb"`. The model is built from the numbers (`ModelBuilder`).
- `engine_count` (1–6) and `engine_span` (m between the outer engines), and `engine_kind`
  (`piston`, `jet` or `rocket`). For jets and rockets the power tables hold static thrust
  in kgf per engine instead of hp.
- `nose_gear`: tricycle gear. The main wheels go behind the CG (`main_gear_z` > 0).
- `nation`, `year`: used to sort and filter the aircraft lists.
- `plane_elo` (0–100): the matchmaking value. Rough scale: biplanes 5–15, early war 15–35,
  mid war 35–60, late war 60–85, jets 85–100.
- `il2_class`: optional, the matching IL-2 1946 class name. Models the player imported from
  their own install are then shown for this aircraft.
- `ref_*`: the reference performance. Run `tools/tune_drag.gd -- <id>` to get the
  `fuselage_cda` that gives the reference top speed, and `tools/perf_report.gd -- <id>` to
  see speed and climb at several altitudes.

## Guns

```json
{"name": "MG FF/M 20 mm", "group": "cannon", "caliber": 20, "muzzle_velocity": 700, "rpm": 540,
 "mass": 0.092, "cd": 0.4, "damage": 15, "he": 38, "tracer_every": 3}
```

`group` is `mg` or `cannon` (the two triggers). `damage` scales with the square of the impact
speed; `he` does not. The ranges are in `Guns.FIELD_LIMITS`.

## Maps

See `content/core/maps/coast.json` and `valley.json`. All sections are optional except
`id` and two airfields (one per team). The field reference is in `world/map_spec.gd`.

- `size` (8–48 km, square, centred on the origin) and `grid` (64–512 cells). The terrain
  mesh, the collision and the instructor's terrain look-ahead all use the same grid.
- `terrain`: noise hills (`seed`, `frequency`, `octaves`, `hill_height`, `hill_exponent`,
  `base_offset`, `detail_*`), an optional `valley_axis` (`"x"` or `"z"`) with
  `valley_width` and `valley_floor`, **or** a grey PNG `heightmap` stretched over the map from
  `heightmap_min` (black) to `heightmap_max` (white). 16-bit PNGs are read at 8-bit precision,
  so use `detail_height` for fine relief.
- `sea`: `coast` is one of `none`, `north`, `south`, `west`, `east`. The sea lies on that
  side; `from`/`to` (fractions of the size) set where the coast starts and ends. Terrain
  below 0 m is water.
- `airfields`: `[{"team", "x", "z", "height", "heading_deg", "length", "width", "aa_guns",
  "aa_radius"}]`. A heading of 0° points north (−Z) and 90° east. The ground around each
  field is flattened to `height`.
- `ground_units`: groups of trucks, tanks and pillboxes near each side's front
  (`groups_per_team`, `front` as a fraction of the way between the fields, `spread`), plus
  hand-placed units: `"placed": [{"team": 0, "type": "tank", "x": 100, "z": -2000}]`.
- `sky`: clouds, cloud base and top, sun elevation and azimuth, fog.
- `spawn`: air-start distance from the field and altitude, and the battle-area margin.

## Trying it

Put the pack in `user://content/`, then start the game. New aircraft show up in the hangar
and new maps in battle setup. Problems are printed to the console. Tests for the format are
in `tests/test_content.gd`.
