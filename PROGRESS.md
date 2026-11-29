# Progress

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
