"""Gun types for the roster: public figures (A/B) for calibre, muzzle velocity, rate of fire and
projectile mass; drag and damage are estimates (C) on the same scale as combat/guns.gd
(damage ~ kinetic share, he ~ explosive filler)."""

# id: (name, group, calibre mm, muzzle m/s, rpm, projectile kg, cd, damage, he, tracer_every, note)
GUNS = {
    # Soviet
    "shkas":      ("ShKAS 7.62 mm", "mg", 7.62, 825, 1800, 0.0096, 0.30, 4.5, 0, 5, "A: ShKAS, 1800 rpm, 825 m/s, 9.6 g"),
    "pv1":        ("PV-1 7.62 mm", "mg", 7.62, 825, 750, 0.0096, 0.30, 4.5, 0, 5, "A: PV-1 (air-cooled Maxim), ~750 rpm synchronised"),
    "ubs":        ("UBS 12.7 mm", "mg", 12.7, 850, 1000, 0.048, 0.30, 14, 2, 4, "A: UB, ~1000 rpm (synchronised less), 850 m/s, 48 g"),
    "shvak":      ("ShVAK 20 mm", "cannon", 20.0, 790, 750, 0.096, 0.38, 18, 24, 3, "A: ShVAK, 700-800 rpm, 790 m/s, 96 g"),
    "b20":        ("B-20 20 mm", "cannon", 20.0, 800, 800, 0.096, 0.38, 18, 24, 3, "A: Berezin B-20, ~800 rpm"),
    "vya23":      ("VYa-23 23 mm", "cannon", 23.0, 905, 600, 0.200, 0.38, 34, 30, 3, "A: VYa-23, ~600 rpm, 905 m/s, 200 g"),
    "ns37":       ("NS-37 37 mm", "cannon", 37.0, 900, 250, 0.735, 0.40, 90, 60, 2, "A: NS-37, ~250 rpm, 900 m/s, 735 g"),
    "ns45":       ("NS-45 45 mm", "cannon", 45.0, 780, 260, 1.065, 0.42, 120, 90, 2, "A: NS-45, ~260 rpm, 780 m/s, 1.07 kg"),
    # German
    "mg15":       ("MG 15 7.92 mm", "mg", 7.92, 755, 1000, 0.0115, 0.30, 5, 0, 5, "A: MG 15 (flexible, nose)"),
    "mg131":      ("MG 131 13 mm", "mg", 13.0, 750, 900, 0.034, 0.32, 11, 4, 4, "A: MG 131, ~900 rpm, 750 m/s"),
    "mg151_15":   ("MG 151 15 mm", "mg", 15.0, 960, 700, 0.057, 0.32, 17, 3, 4, "A: MG 151/15, ~700 rpm, 960 m/s"),
    "mk108":      ("MK 108 30 mm", "cannon", 30.0, 505, 600, 0.330, 0.45, 25, 110, 3, "A: MK 108, ~600 rpm, 505 m/s, 330 g mine shell"),
    "mk103":      ("MK 103 30 mm", "cannon", 30.0, 860, 400, 0.330, 0.40, 50, 90, 3, "A: MK 103, ~400 rpm, 860 m/s"),
    "mk101":      ("MK 101 30 mm", "cannon", 30.0, 920, 250, 0.330, 0.40, 55, 80, 3, "A: MK 101, ~250 rpm"),
    "bk37":       ("BK 3,7 37 mm", "cannon", 37.0, 860, 160, 0.640, 0.40, 95, 40, 2, "A: BK 3,7 (Flak 18 derived), ~160 rpm"),
    "bk75":       ("BK 7,5 75 mm", "cannon", 75.0, 933, 40, 3.2, 0.40, 300, 150, 1, "A: BK 7,5 (Pak 40 derived), ~40 rpm"),
    # American
    "m1919":      ("M1919 .30", "mg", 7.62, 850, 1200, 0.0097, 0.30, 4.5, 0, 5, "A: AN/M2 .30, ~1200 rpm"),
    "m4_37":      ("M4 37 mm", "cannon", 37.0, 610, 150, 0.608, 0.42, 70, 50, 2, "A: M4, ~150 rpm, 610 m/s"),
    "an_m2_20":   ("AN/M2 20 mm", "cannon", 20.0, 840, 650, 0.130, 0.35, 27, 22, 3, "A: AN/M2 (licensed Hispano)"),
    # British
    "hispano_v":  ("Hispano Mk V 20 mm", "cannon", 20.0, 840, 750, 0.130, 0.35, 27, 22, 3, "A: Hispano Mk V, ~750 rpm, 840 m/s"),
    # Japanese
    "type97":     ("Type 97 7.7 mm", "mg", 7.7, 750, 900, 0.0118, 0.30, 5, 0, 5, "A: Type 97 (Navy), ~900 rpm"),
    "type89":     ("Type 89 7.7 mm", "mg", 7.7, 750, 900, 0.0118, 0.30, 5, 0, 5, "A: Type 89 (Army), ~900 rpm"),
    "type99_1":   ("Type 99-1 20 mm", "cannon", 20.0, 600, 520, 0.128, 0.40, 18, 22, 3, "A: Type 99 Mk 1, ~520 rpm, 600 m/s"),
    "type99_2":   ("Type 99-2 20 mm", "cannon", 20.0, 750, 490, 0.128, 0.38, 22, 22, 3, "A: Type 99 Mk 2, ~490 rpm, 750 m/s"),
    "type3_13":   ("Type 3 13.2 mm", "mg", 13.2, 790, 800, 0.052, 0.32, 15, 2, 4, "A: Type 3, ~800 rpm"),
    "ho103":      ("Ho-103 12.7 mm", "mg", 12.7, 780, 900, 0.036, 0.32, 11, 4, 4, "A: Ho-103, ~900 rpm, 780 m/s"),
    "ho5":        ("Ho-5 20 mm", "cannon", 20.0, 750, 850, 0.079, 0.38, 14, 18, 3, "A: Ho-5, ~850 rpm, 750 m/s"),
    "ho3":        ("Ho-3 20 mm", "cannon", 20.0, 820, 400, 0.162, 0.38, 28, 22, 3, "A: Ho-3, ~400 rpm"),
    "ho105":      ("Ho-105 30 mm", "cannon", 30.0, 700, 400, 0.260, 0.42, 40, 70, 3, "A: Ho-105, ~400 rpm, 700 m/s"),
    "ho203":      ("Ho-203 37 mm", "cannon", 37.0, 570, 120, 0.475, 0.42, 50, 60, 2, "A: Ho-203, ~120 rpm, 570 m/s"),
    # Italian and others
    "breda_12":   ("Breda-SAFAT 12.7 mm", "mg", 12.7, 765, 700, 0.036, 0.32, 11, 3, 4, "A: Breda-SAFAT 12.7, ~700 rpm"),
    "breda_7":    ("Breda-SAFAT 7.7 mm", "mg", 7.7, 730, 900, 0.0118, 0.30, 5, 0, 5, "A: Breda-SAFAT 7.7"),
    "fn_79":      ("FN-Browning 7.92 mm", "mg", 7.92, 830, 1100, 0.0118, 0.30, 5, 0, 5, "A: FN-Browning 7.92 (IAR 80, P.11c, B-534)"),
}
# Already in the game (combat/guns.gd / content/core/guns): hispano_20, browning_303, mg151_20, mg17, m2_50, mg_ff_m.
BUILTIN = {"hispano_20", "browning_303", "mg151_20", "mg17", "m2_50", "mg_ff_m"}
