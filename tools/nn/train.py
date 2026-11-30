#!/usr/bin/env python3
"""Trains the neural mouse-aim law (control/neural_law.gd) in the game's own physics.

    python3 -m venv tools/nn/.venv && tools/nn/.venv/bin/pip install numpy
    tools/nn/.venv/bin/python tools/nn/train.py [--workers 30] [--gens 200] [--resume]

1. The network is residual on the chase law (see control/neural_law.gd) and starts with a zero
   output layer, i.e. exactly the chase law.
2. Evolution strategies (OpenAI-ES, antithetic, rank-shaped): each generation flies every
   candidate network through the same random scenarios - aim steps from 1 to 150 degrees with a
   hold of several seconds after them, and moving aims, on a mix of aircraft, speeds and banks - and moves the weights towards lower
   cost: the integrated aim error (time to arrive), stick chatter, sideslip, bank and body
   rates once on target (settling), and failures.
3. Every 10 generations the mean network is flown through a fixed validation set (including
   aircraft it never trains on) next to the chase law; the best one is written to
   control/neural_law.json.

The workers are headless Godot processes (tools/nn/worker.gd) exchanging job files in
tools/nn/run/.
"""
import argparse, json, math, os, random, shutil, subprocess, sys, time
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RUN = os.path.join(ROOT, "tools", "nn", "run")
OUT = os.path.join(ROOT, "control", "neural_law.json")
LAYERS = [25, 32, 32, 3]
TRAIN_AC = ["spitfire_mk5", "bf109_f4", "fw190_a4", "p51d", "hurricane_2c", "i16_24", "a6m2", "f4u1a",
            "fw190d9", "yak3", "tempest5", "me262a1a", "b24d", "he111h6", "bf110c4", "ju87d3"]
HELD_OUT = ["la5fn", "p47d22", "g50", "p40e", "fw190a8", "yak9"]
JETS = {"me262a1a"}
HEAVY = {"b24d", "he111h6", "bf110c4", "ju87d3"}


def n_params(layers=LAYERS):
    return sum(layers[i] * layers[i + 1] + layers[i + 1] for i in range(len(layers) - 1))


def scenario(rng, aircraft):
    ac = rng.choice(aircraft)
    if ac in JETS:
        v = rng.uniform(140, 230)
    elif ac in HEAVY:
        v = rng.uniform(75, 140)
    else:
        v = rng.uniform(70, 170)
    sc = {"ac": ac, "v": round(v, 1), "alt": round(rng.uniform(1500, 4500)), "bank0": 0.0, "phi2": 0.0, "rate": 0.0}
    if rng.random() < 0.4:
        sc["bank0"] = round(rng.uniform(-50, 50), 1)
    if rng.random() < 0.7:
        step = math.exp(rng.uniform(math.log(1.0), math.log(150.0)))
        sc.update(kind="step", step=round(step, 2), phi=round(rng.uniform(0, 360), 1), T=round(min(10.0, 5.0 + step / 25.0), 2))
    else:
        sc.update(kind="track", step=round(rng.uniform(0, 8), 2), phi=round(rng.uniform(0, 360), 1),
                  phi2=round(rng.uniform(0, 360), 1), rate=round(rng.uniform(2, 8) if ac in HEAVY else rng.uniform(3, 20), 1), T=5.0)
    return sc


class Pool:
    def __init__(self, n):
        shutil.rmtree(RUN, ignore_errors=True)
        os.makedirs(RUN)
        self.n = n
        self.seq = [0] * n
        self.procs = []
        for k in range(n):
            self.procs.append(subprocess.Popen(
                ["flatpak", "run", "org.godotengine.Godot", "--headless", "--path", ROOT, "--fixed-fps", "120",
                 "-s", "res://tools/nn/worker.gd", "--", "--dir=" + RUN, "--id=%d" % k],
                stdout=subprocess.DEVNULL, stderr=open(os.path.join(RUN, "w%d.log" % k), "w")))

    def run(self, mode, episodes, params=None, extra=None):
        """Splits the episodes over the workers; returns their results in order."""
        pf = None
        if params is not None:
            pf = os.path.join(RUN, "params.f32")
            np.asarray(params, dtype=np.float32).tofile(pf)
        chunks = [episodes[k::self.n] for k in range(self.n)]
        idx = [list(range(len(episodes)))[k::self.n] for k in range(self.n)]
        for k in range(self.n):
            job = {"mode": mode, "episodes": chunks[k], "layers": LAYERS}
            if pf:
                job["params_file"] = pf
            if extra:
                job.update(extra(k))
            path = os.path.join(RUN, "w%d_%d.job" % (k, self.seq[k]))
            with open(path + ".tmp", "w") as f:
                json.dump(job, f)
            os.rename(path + ".tmp", path)
        out = [None] * len(episodes)
        for k in range(self.n):
            res = os.path.join(RUN, "w%d_%d.res" % (k, self.seq[k]))
            t0 = time.time()
            while not os.path.exists(res):
                if self.procs[k].poll() is not None:
                    sys.exit("worker %d died, see %s" % (k, os.path.join(RUN, "w%d.log" % k)))
                if time.time() - t0 > 900:
                    sys.exit("worker %d timed out" % k)
                time.sleep(0.02)
            with open(res) as f:
                r = json.load(f)
            for i, v in zip(idx[k], r):
                out[i] = v
            os.remove(res)
            os.remove(os.path.join(RUN, "w%d_%d.job" % (k, self.seq[k])))
            self.seq[k] += 1
        return out

    def close(self):
        for k in range(self.n):
            path = os.path.join(RUN, "w%d_%d.job" % (k, self.seq[k]))
            with open(path, "w") as f:
                json.dump({"mode": "quit"}, f)
        for p in self.procs:
            try:
                p.wait(timeout=20)
            except subprocess.TimeoutExpired:
                p.kill()


# --- the network in numpy (same layout as NeuralLaw.forward) ----------------------------------

def unpack(theta):
    ws, o = [], 0
    for i in range(len(LAYERS) - 1):
        a, b = LAYERS[i], LAYERS[i + 1]
        W = theta[o:o + a * b].reshape(b, a); o += a * b
        bb = theta[o:o + b]; o += b
        ws.append((W, bb))
    return ws


def pack(ws):
    return np.concatenate([np.concatenate([W.ravel(), b]) for W, b in ws])


def init(rng):
    """Random hidden layers, zero output layer: the residual starts as exactly the chase law."""
    ws = []
    for i in range(len(LAYERS) - 1):
        a, b = LAYERS[i], LAYERS[i + 1]
        last = i == len(LAYERS) - 2
        ws.append((np.zeros((b, a)) if last else rng.normal(0, 1 / math.sqrt(a), (b, a)), np.zeros(b)))
    return pack(ws)


def summarise(res):
    cost = float(np.mean([r["cost"] for r in res]))
    fails = sum(r["fail"] > 0 for r in res)
    return cost, fails


def save(theta, info):
    with open(OUT, "w") as f:
        json.dump({"layers": LAYERS, "params": [round(float(x), 6) for x in theta], "info": info}, f, separators=(",", ":"))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--workers", type=int, default=30)
    ap.add_argument("--gens", type=int, default=200)
    ap.add_argument("--pop", type=int, default=48)
    ap.add_argument("--scen", type=int, default=24)
    ap.add_argument("--sigma", type=float, default=0.02)
    ap.add_argument("--lr", type=float, default=0.01)
    ap.add_argument("--resume", action="store_true", help="start from control/neural_law.json")
    a = ap.parse_args()
    rng = np.random.default_rng(1)
    pool = Pool(a.workers)
    try:
        val_rng = random.Random(1946)
        val = [scenario(val_rng, TRAIN_AC + HELD_OUT) for _ in range(96)]
        held = [i for i, s in enumerate(val) if s["ac"] in HELD_OUT]
        chase = pool.run("eval", [{"cand": -1, "sc": s} for s in val])
        c_cost, c_fail = summarise(chase)
        print("chase law on validation: cost %.3f, fails %d (held-out aircraft %.3f)" % (c_cost, c_fail, np.mean([chase[i]["cost"] for i in held])), flush=True)
        if a.resume:
            with open(OUT) as f:
                theta = np.array(json.load(f)["params"], dtype=np.float64)
        else:
            theta = init(rng)
        best = None
        m = np.zeros_like(theta)
        v = np.zeros_like(theta)
        half = a.pop // 2
        pyrng = random.Random(42)
        for gen in range(a.gens + 1):
            if gen % 10 == 0:
                r = pool.run("eval", [{"cand": 0, "sc": s} for s in val], params=theta[None, :])
                cost, fails = summarise(r)
                hc = np.mean([r[i]["cost"] for i in held])
                print("gen %d validation: cost %.3f (chase %.3f), fails %d, held-out %.3f" % (gen, cost, c_cost, fails, hc), flush=True)
                if best is None or cost < best[0]:
                    best = (cost, gen)
                    save(theta, {"validation_cost": round(cost, 4), "chase_validation_cost": round(c_cost, 4),
                                 "generation": gen, "fails": fails, "trained_on": TRAIN_AC, "held_out": HELD_OUT})
            if gen == a.gens:
                break
            scens = [scenario(pyrng, TRAIN_AC) for _ in range(a.scen)]
            eps_noise = rng.normal(0, 1, (half, len(theta)))
            cands = np.concatenate([theta + a.sigma * eps_noise, theta - a.sigma * eps_noise])
            episodes = [{"cand": c, "sc": s} for c in range(len(cands)) for s in scens]
            t0 = time.time()
            res = pool.run("eval", episodes, params=cands)
            costs = np.array([r["cost"] for r in res]).reshape(len(cands), len(scens))
            # Rank per scenario (scenarios differ in scale), then average.
            ranks = costs.argsort(0).argsort(0) / (len(cands) - 1) - 0.5
            util = -ranks.mean(1)
            g = (util[:half] - util[half:]) @ eps_noise / (half * a.sigma)
            g -= 0.002 * theta
            m = 0.9 * m + 0.1 * g
            v = 0.999 * v + 0.001 * g * g
            theta = theta + a.lr * (m / (1 - 0.9 ** (gen + 1))) / (np.sqrt(v / (1 - 0.999 ** (gen + 1))) + 1e-8)
            if gen % 2 == 0:
                print("gen %d: population cost %.3f (best %.3f), %.1f s" % (gen, costs.mean(), costs.mean(1).min(), time.time() - t0), flush=True)
        print("best validation cost %.3f at generation %d (chase law %.3f) -> %s" % (best[0], best[1], c_cost, OUT), flush=True)
    finally:
        pool.close()


if __name__ == "__main__":
    main()
