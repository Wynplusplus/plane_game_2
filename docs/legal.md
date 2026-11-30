# Legal notes

- **Originality.** Plane Game 2 is an original game in the realistic air combat genre. It does not
  ship any other game's art, models, sounds, maps, UI layout or data files. Aircraft are real
  historical types; their numbers come from public references (`content/core/aircraft/*.json`,
  with a confidence tag per value), never from another game's data.
- **Models from the player's IL-2 Sturmovik 1946 install (optional).** A player who owns
  IL-2 Sturmovik 1946 can show its aircraft models instead of the built-in placeholders:
  - **Nothing is shipped.** No IL-2 file, model, texture or data is in this repository or
    in any release. Releases use the procedural placeholder models.
  - **The game data comes from the player's own copy.** The import reads the player's own
    legally bought install, through the separate OpenIL2 exporter (`il2 export-aircraft`,
    GPL, Wynplusplus/open1946_enhanced). The exporter is downloaded on request and checked
    against a pinned SHA-256.
  - **The output stays on the player's computer**, in `user://il2_models/`. It is only used
    for drawing and is never sent to other players, servers or the matchmaker.
  - **The flight model is not taken from IL-2.** Flight, damage and matchmaking use only
    Plane Game 2's own data, so imported models change nothing in a battle.
  - **The IL-2 name** appears only to identify where the import comes from, and in each
    aircraft's `il2_class` field, a class name used to match an imported model.
- **Mouse-aim instructor.** US 9,011,152 may cover a mouse-aim control scheme where an
  autopilot flies toward a camera-controlled aim point (noted in an earlier project; not a
  legal opinion). Fine for private use. Before any public release in the US, decide how to
  handle it. The feature is isolated in `control/instructor_assist.gd` and
  `control/mouse_aim_rig.gd`; direct control (M key) works without it.
