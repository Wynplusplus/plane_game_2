# Releasing

1. Set the version in `project.godot` (`config/version`). Add a release entry to
   `packaging/flathub/io.github.Wynplusplus.Contrail.metainfo.xml`, and a section at the
   top of `PROGRESS.md` (it becomes the release notes).
2. Run `tools/test.sh` and `cd master && python3 -m unittest`.
3. Commit, then tag and push: `git tag v0.9.0 && git push origin v0.9.0`.
4. The **Release** workflow checks that the tag matches the version, runs the tests,
   exports Linux, Windows, the Linux dedicated server and the game `.pck`, and publishes a
   GitHub release with `SHA256SUMS`.

## Flathub

The Flathub build uses Godot's BaseApp (`org.godotengine.godot.BaseApp`, engine only)
plus the `.pck` from the GitHub release. Files: `packaging/flathub/`.

Before the first submission:

- **App id.** Flathub requires the id to match the code host: `io.github.Wynplusplus.Contrail`
  needs the repository at `github.com/Wynplusplus/Contrail`. GitHub redirects the old
  `plane_game_2` URL after a rename; update the URLs in the metainfo and manifest.
  Alternatively pick an id that matches the current name.
- **BaseApp branch and runtime** in the manifest must match Godot 4.7.2. Check the branches
  of https://github.com/flathub/org.godotengine.godot.BaseApp.
- Put the release `.pck`'s URL and SHA-256 into the manifest.
- Test locally:
  `flatpak-builder --user --install --force-clean build-dir packaging/flathub/io.github.Wynplusplus.Contrail.yml`,
  then `flatpak run io.github.Wynplusplus.Contrail`, and
  `flatpak run --command=flatpak-builder-lint org.flatpak.Builder manifest packaging/flathub/io.github.Wynplusplus.Contrail.yml`.
- Submit by following https://docs.flathub.org/docs/for-app-authors/submission (a pull
  request to `flathub/flathub` with the manifest and its files).

For later releases, update the `.pck` URL and checksum in the Flathub repository's
manifest. Flathub's bot can do this automatically with `x-checker-data`.
