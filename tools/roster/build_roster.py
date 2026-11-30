#!/usr/bin/env python3
"""Generates content/core/aircraft/<id>.json and content/core/guns/<id>.json for the roster in
aircraft_table.py (public figures) and guns.py. Geometry the public figures don't give (tail
areas and positions, propeller, gear, inertia) comes from rules of thumb (C). The drag area is
a first estimate here; run tools/tune_drag.gd afterwards (T).

Usage: python3 tools/roster/build_roster.py [--only id,id] (from the repository root)
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(__file__))
from aircraft_table import FAMILIES, ROSTER  # noqa: E402
from guns import GUNS, BUILTIN  # noqa: E402

ROOT = os.path.join(os.path.dirname(__file__), "..", "..")
AIR = os.path.join(ROOT, "content", "core", "aircraft")
GUN_DIR = os.path.join(ROOT, "content", "core", "guns")
HAND_MADE = {"spitfire_mk5", "bf109_f4", "p51d", "hurricane_2c", "fw190_a4"}
SRC = "B: approximate public figure (general aviation references). TODO-verify"
RULE = "C: rule of thumb from the dimensions (tools/roster/build_roster.py)"

BUILTIN_GUNS = {   # for firepower: damage + he, rpm
    "hispano_20": (28 + 22, 650), "browning_303": (5, 1150), "mg151_20": (18 + 38, 700),
    "mg17": (5, 1100), "m2_50": (14, 800), "mg_ff_m": (15 + 38, 540),
}


def gun_dps(guns):
    total = 0.0
    for g in guns:
        if g["gun"] in BUILTIN_GUNS:
            dmg, rpm = BUILTIN_GUNS[g["gun"]]
        else:
            t = GUNS[g["gun"]]
            dmg, rpm = t[7] + t[8], t[4]
        total += dmg * rpm / 60.0
    return total


def place_guns(spec_guns, d):
    """Turns "type:count:rounds:place" into positioned guns inside the airframe."""
    out = []
    counters = {}
    span, length, wing_y = d["span"], d["length"], d["wing_y"]
    for item in spec_guns.split():
        gid, count, rounds, place = item.split(":")
        count, rounds = int(count), int(rounds)
        for k in range(count):
            n = counters.get(place, 0)
            counters[place] = n + 1
            side = -1 if n % 2 == 0 else 1
            pair = n // 2
            if place == "nose":
                x = (pair * 0.18 + 0.12) * side if count > 1 else 0.0
                pos = [round(x, 2), round(-0.1 + 0.12 * pair, 2), round(-0.42 * length, 2)]
            elif place == "cowl":
                x = (0.22 + 0.12 * pair) * side if count > 1 else 0.0
                pos = [round(x, 2), 0.45, round(-0.24 * length, 2)]
            elif place == "wing":
                pos = [round((0.16 * span + 0.3 * pair) * side, 2), round(wing_y, 2), -0.2]
            else:   # wing_out
                pos = [round((0.26 * span + 0.3 * pair) * side, 2), round(wing_y + 0.02, 2), -0.2]
            pos[0] = max(-0.5 * span, min(0.5 * span, pos[0]))
            out.append({"gun": gid, "pos": pos, "rounds": rounds})
    return out


def isa_density(alt):
    t = 288.15 - 0.0065 * min(alt, 11000.0)
    rho = 1.225 * (t / 288.15) ** 4.256
    if alt > 11000.0:
        rho *= math.exp(-(alt - 11000.0) / 6341.6)
    return rho


def merge(family, over):
    d = dict(FAMILIES[family])
    d.update({k: v for k, v in over.items()})
    for k in list(d):
        if d[k] is None:
            del d[k]
    return d


def build(cls, aid, name, family, over):
    d = merge(family, over)
    role = d.get("role", "fighter")
    n = int(d.get("n", 1))
    kind = d.get("kind", "piston")
    span, length, area, mass = d["span"], d["length"], d["area"], float(d["mass"])
    biplane = d.get("biplane", False)
    radial = d.get("radial", False)
    wing = d.get("wing", "low")
    wing_y = {"low": -0.45, "mid": 0.0, "high": 0.85}[wing] if not biplane else 0.1
    d["wing_y"] = wing_y
    hp = float(d.get("hp", 0) or 0)
    # Fuselage.
    if n == 1:
        radius = (0.6 + 0.00012 * (hp - 1000)) if radial else (0.5 + 0.00006 * hp)
        radius = max(0.42, min(0.85, radius))
        if kind != "piston":
            radius = max(0.5, min(0.75, 0.065 * length))
    else:
        radius = max(0.6, min(1.6, 0.06 * length))
    s = {
        "id": aid, "display_name": name, "nation": d.get("nation", ""), "year": int(d.get("year", 1940)), "mass": mass,
        "gyration_radii": [0.38, 0.39, 0.25] if n == 1 else [0.36, 0.4, 0.29],
        "length": length, "wingspan": span, "wing_area": area,
        "wing_incidence_deg": 1.5, "wing_dihedral_deg": 5.0 if wing != "high" else 2.0, "wing_ac_z": 0.0,
        "wing_y": wing_y,
        "wing_cl0": 0.15 if not biplane else 0.2,
        "wing_cl_max": 1.5 if biplane else (1.3 if kind != "piston" else 1.4),
        "wing_cd0": 0.012 if biplane else (0.0085 if role in ("bomber", "attack", "heavy", "trainer") else 0.0078),
        "oswald": 0.7 if biplane else (0.85 if d.get("ellip") else 0.8),
        "flap_span_fraction": 0.45, "flap_cl": 0.6, "flap_cd": 0.1, "aileron_alpha_deg": 6.0,
        "htail_area": round(area * (0.2 if role in ("bomber", "heavy") else 0.18), 2),
        "htail_span": round(span * 0.33, 2), "htail_z": round(length * 0.5, 2), "htail_y": 0.2,
        "htail_incidence_deg": -0.5, "tail_downwash_factor": 0.6, "elevator_alpha_deg": 14.0,
        "vtail_area": round(area * 0.085, 2), "vtail_height": round(max(1.1, min(4.5, 0.16 * span)), 2),
        "vtail_z": round(length * 0.52, 2), "vtail_y": round(radius + 0.3, 2), "rudder_alpha_deg": 12.0,
        "fuselage_cda": 0.2, "mach_crit": d.get("mach_crit", 0.75 if kind == "jet" else (0.72 if kind == "rocket" else 0.7)),
        "control_lock_ias_kmh": {"jet": 850.0, "rocket": 900.0, "bomber": 520.0}.get(kind if kind != "piston" else role, 650.0),
        "control_rate": 10.0 if role in ("fighter", "jet", "rocket") else 6.0,
        "engine_kind": kind, "engine_count": n,
        "prop_efficiency": 0.82, "prop_static_speed": 40.0,
        "prop_diameter": round(max(2.2, min(4.3, 2.2 + hp / 1000.0)), 2) if kind == "piston" else 1.0,
        "prop_torque_factor": 0.0,
        "g_limit": {"fighter": 8.0, "jet": 7.0, "rocket": 7.0, "heavy": 6.5, "attack": 6.5, "trainer": 5.0, "bomber": 3.5}[role],
        "negative_g_limit": 3.0 if role != "bomber" else 1.5,
        "max_rates": {"fighter": [1.3, 0.8, 3.0], "jet": [1.1, 0.6, 2.6], "rocket": [1.2, 0.6, 3.0], "heavy": [0.9, 0.5, 1.8],
                      "attack": [1.0, 0.6, 2.0], "trainer": [0.8, 0.5, 1.5], "bomber": [0.5, 0.3, 0.9]}[role],
        "alpha_limit_deg": 13.0,
        "main_gear_track": round(max(1.6, min(8.0, span * 0.2)), 2),
        "main_gear_z": round(0.08 * length, 2) if d.get("tricycle") else round(-0.07 * length, 2),
        "nose_gear": bool(d.get("tricycle", False)),
        "convergence": 300.0,
        "wing_taper": 0.5, "elliptical_wing": bool(d.get("ellip", False)),
        "fuselage_radius": round(radius, 2), "fuselage_height_ratio": 1.2,
        "canopy_z": 0.0 if role in ("fighter", "jet", "rocket", "trainer") else round(-0.3 * length, 2),
        "prop_blades": int(d.get("blades", 4 if hp >= 1700 else 3)) if kind == "piston" else 0,
        "paint": d.get("paint", "#6d7060"),
        "plane_elo": 40, "il2_class": cls,
        "ref_top_speed_kmh": float(d["vmax"]), "ref_top_speed_alt_m": float(d["valt"]),
        "ref_climb_ms": float(d["climb"]), "ref_sources": "Approximate public figures; see _about and _notes.",
    }
    stall = math.sqrt(2 * mass * 9.81 / (1.225 * area * s["wing_cl_max"]))
    s["tuned_airspeed"] = round(max(40.0, min(220.0, stall * 1.7)), 1)
    # Engines.
    if n == 1:
        s["engine_z"] = round(-0.3 * length, 2) if kind == "piston" else round(0.3 * length, 2)
        s["engine_span"] = 0.0
    else:
        s["engine_z"] = round(-0.12 * length, 2)
        s["engine_span"] = round(span * (0.36 if n == 2 else 0.62), 2)
    wep = d.get("wep")
    if kind == "piston" and d.get("mil_table"):
        # Two-speed / two-stage superchargers: full tables (B, approximate public power charts).
        s["power_mil"] = [[float(a), float(h)] for a, h in d["mil_table"]]
        s["power_wep"] = [[float(a), float(h)] for a, h in d.get("wep_table", [])]
    elif kind == "piston":
        alt = float(d.get("hp_alt", 0))
        s["power_mil"] = [[0.0, round(hp * 0.92, 1)], [alt, hp]] if alt > 0 else [[0.0, hp]]
        if wep:
            walt = float(d.get("wep_alt", 0))
            s["power_wep"] = [[0.0, round(wep * 0.95, 1)], [walt, float(wep)]] if walt > 0 else [[0.0, float(wep)]]
        else:
            s["power_wep"] = []
    else:
        s["power_mil"] = [[0.0, float(d["thrust"])]]
        s["power_wep"] = []
    s["ref_top_speed_throttle"] = 1.1 if (kind == "piston" and wep) else 1.0
    # A first drag-area estimate from the power balance at the reference speed (refined by tune_drag).
    v = s["ref_top_speed_kmh"] / 3.6
    rho = isa_density(s["ref_top_speed_alt_m"])
    q = 0.5 * rho * v * v
    if kind == "piston":
        if d.get("mil_table"):
            hp = max(h for _, h in d["mil_table"])
        p_total = n * hp * 745.7 * (1.0 if s["ref_top_speed_alt_m"] <= float(d.get("hp_alt", 0)) else max(0.3, 1.132 * rho / isa_density(float(d.get("hp_alt", 0))) - 0.132))
        thrust = 0.82 * p_total / math.sqrt(v * v + 1600.0)
    else:
        thrust = n * float(d["thrust"]) * 9.81 * ((rho / 1.225) ** 0.8 if kind == "jet" else 1.0)
    induced = (mass * 9.81) ** 2 / (q * math.pi * span * span * s["oswald"])
    cda = (thrust - induced) / q - s["wing_cd0"] * area - 0.012 * area * 0.45
    s["fuselage_cda"] = round(max(0.05, min(4.5, cda)), 3)
    s["guns"] = place_guns(d.get("guns", ""), d)
    # Plane elo seed (same terms as tools/seed_elo.gd, from the public figures).
    wl = mass / area
    elo = 40 + 0.10 * (s["ref_top_speed_kmh"] - 600) + 1.0 * (s["ref_climb_ms"] - 15) + 0.0015 * (gun_dps(s["guns"]) - 1200) - 0.03 * (wl - 170)
    elo += {"jet": 12, "rocket": 8, "bomber": -4}.get(role, 0)
    if biplane:
        elo -= 6
    s["plane_elo"] = int(max(1, min(100, round(elo))))
    notes = {k: SRC for k in ("mass", "length", "wingspan", "wing_area", "power_mil", "power_wep", "ref_top_speed_kmh",
                               "ref_top_speed_alt_m", "ref_climb_ms", "guns", "engine_count")}
    for k in ("htail_area", "htail_span", "htail_z", "vtail_area", "vtail_height", "vtail_z", "prop_diameter",
              "main_gear_track", "main_gear_z", "fuselage_radius", "engine_z", "engine_span", "wing_cl_max", "wing_cd0",
              "oswald", "g_limit", "max_rates", "tuned_airspeed", "control_lock_ias_kmh", "mach_crit"):
        notes[k] = RULE
    notes["fuselage_cda"] = "T: tools/tune_drag.gd vs the reference top speed"
    notes["plane_elo"] = "C: seed from the public figures (speed, climb, wing loading, firepower), tools/roster/build_roster.py"
    notes["il2_class"] = "name of the matching IL-2 1946 class, for imported models only"
    if kind != "piston":
        notes["power_mil"] = "B: static thrust per engine in kgf (approximate public figure). TODO-verify"
    if biplane:
        notes["wing_area"] = SRC + "; a biplane's total wing area, flown as one wing (C)"
    about = "%s (%s, %d). Generated from tools/roster/aircraft_table.py: public figures (B, approximate) plus rules of thumb (C) and drag tuned to the reference top speed (T). Not taken from any game's data." % (name, d.get("nation", ""), d.get("year", 0))
    out = {"_about": about}
    out.update(s)
    out["_notes"] = notes
    return out


def gun_file(gid):
    name, group, cal, mv, rpm, mass, cd, dmg, he, tracer, note = GUNS[gid]
    return {"_about": "%s. %s; drag and damage are estimates (C)." % (name, note), "name": name, "group": group,
            "caliber": cal, "muzzle_velocity": mv, "rpm": rpm, "mass": mass, "cd": cd, "damage": dmg, "he": he,
            "tracer_every": tracer}


def main():
    only = None
    if "--only" in sys.argv:
        only = set(sys.argv[sys.argv.index("--only") + 1].split(","))
    used = set()
    written = 0
    ids = set()
    for cls, aid, name, family, over in ROSTER:
        if aid in ids:
            raise SystemExit("duplicate id " + aid)
        ids.add(aid)
        if aid in HAND_MADE or (only and aid not in only):
            continue
        spec = build(cls, aid, name, family, over)
        for g in spec["guns"]:
            if g["gun"] not in BUILTIN and g["gun"] not in GUNS:
                raise SystemExit("%s: unknown gun %s" % (aid, g["gun"]))
            used.add(g["gun"])
        path = os.path.join(AIR, aid + ".json")
        old = None
        if os.path.exists(path):
            with open(path) as f:
                old = json.load(f)
            # Keep an already tuned drag area.
            if old.get("_tuned"):
                spec["fuselage_cda"] = old["fuselage_cda"]
                spec["_tuned"] = True
        with open(path, "w") as f:
            json.dump(spec, f)
        written += 1
    for gid in sorted(used - BUILTIN):
        with open(os.path.join(GUN_DIR, gid + ".json"), "w") as f:
            json.dump(gun_file(gid), f)
    print("wrote %d aircraft, %d gun types" % (written, len(used - BUILTIN)))


if __name__ == "__main__":
    main()
