#!/usr/bin/env python3
"""Pretty-prints content JSON files: tab indent, short arrays on one line, floats rounded
to 7 significant digits (removes float32 noise like 0.379999995). Usage: format_json.py FILE..."""
import json, sys

def num(v):
    if isinstance(v, float):
        r = float(f"{v:.7g}")
        return repr(r)
    return json.dumps(v, ensure_ascii=False)

def fmt(v, ind=0):
    t = "\t"
    if isinstance(v, dict):
        if not v:
            return "{}"
        items = [f'{t*(ind+1)}{json.dumps(k, ensure_ascii=False)}: {fmt(x, ind+1)}' for k, x in v.items()]
        return "{\n" + ",\n".join(items) + "\n" + t*ind + "}"
    if isinstance(v, list):
        flat = all(not isinstance(x, (dict, list)) or (isinstance(x, list) and all(not isinstance(y, (dict, list)) for y in x)) for x in v)
        one = "[" + ", ".join(fmt(x, ind+1) for x in v) + "]"
        if flat and len(one) < 90:
            return one
        if all(isinstance(x, dict) and len(x) <= 6 and all(not isinstance(y, dict) for y in x.values()) for x in v):
            inner = [t*(ind+1) + "{" + ", ".join(f'{json.dumps(k)}: {fmt(y)}' for k, y in x.items()) + "}" for x in v]
            return "[\n" + ",\n".join(inner) + "\n" + t*ind + "]"
        return "[\n" + ",\n".join(t*(ind+1) + fmt(x, ind+1) for x in v) + "\n" + t*ind + "]"
    return num(v)

for path in sys.argv[1:]:
    with open(path) as f:
        data = json.load(f)
    with open(path, "w") as f:
        f.write(fmt(data) + "\n")
