#!/usr/bin/env python3
"""run.py [-o OUT] [--only a,b] <save file or folder>...

Runs every checker in checkers/ on each save (<tag>_save.lua in a folder) and writes, per world,
OUT/<world>/<checker>.json, the checker's map layers as PNG, and OUT/<world>/report.md.
OUT defaults to ./worldeval-out. Exits 1 if a checker raised.
"""
import argparse, glob, importlib, json, os, pkgutil, sys, traceback

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from worldeval import catalog, checkers, world as worldmod   # noqa: E402


def discover(only=None):
    mods = []
    for info in sorted(pkgutil.iter_modules(checkers.__path__), key=lambda i: i.name):
        if not info.name.startswith("_") and (not only or info.name in only):
            mods.append(importlib.import_module("worldeval.checkers." + info.name))
    return mods


def cell(v):
    if isinstance(v, float):
        return "%.1f" % v
    return str(v).replace("|", "/")


def report(world, results, cat):
    out = ["# %s" % world.name, "",
           "%d x %d tiles, seed %s, mods: %s" % (world.width, world.height, world.seed, ", ".join(world.mods) or "none"), ""]
    unknown = cat.unknown(world)
    if unknown:
        out += ["Not in the catalogue (%d): %s" % (len(unknown), ", ".join(unknown)), ""]
    for mod, res in results:
        out += ["## %s" % getattr(mod, "TITLE", mod.__name__.split(".")[-1]), ""]
        if "error" in res:
            out += ["Failed: `%s`" % res["error"], ""]
            continue
        if res.get("figures"):
            out += ["| | |", "|---|---:|"] + ["| %s | %s |" % (k, cell(v)) for k, v in res["figures"].items()] + [""]
        for name in res.get("layer_files", []):
            out += ["![%s](%s)" % (name, name), ""]
        rows, cols = res.get("rows") or [], res.get("columns") or []
        if rows:
            cols = cols or list(rows[0])
            out += ["| " + " | ".join(cols) + " |", "|" + "---|" * len(cols)]
            out += ["| " + " | ".join(cell(r.get(c, "")) for c in cols) + " |" for r in rows] + [""]
        out += ["- " + n for n in res.get("notes", [])] + ([""] if res.get("notes") else [])
    return "\n".join(out)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("saves", nargs="+")
    ap.add_argument("-o", "--out", default="worldeval-out")
    ap.add_argument("--only", default="")
    args = ap.parse_args()
    paths = []
    for p in args.saves:
        p = os.path.expanduser(p)
        paths += sorted(glob.glob(os.path.join(p, "*_save.lua"))) if os.path.isdir(p) else [p]
    mods = discover(set(filter(None, args.only.split(","))))
    cat = catalog.load()
    failed = False
    for path in paths:
        world = worldmod.load(path)
        folder = os.path.join(args.out, world.name)
        os.makedirs(folder, exist_ok=True)
        results = []
        for mod in mods:
            name = mod.__name__.split(".")[-1]
            try:
                res = dict(mod.check(world, cat))
                res["layer_files"] = []
                for layer, img in (res.pop("layers", None) or {}).items():
                    fn = "%s_%s.png" % (name, layer)
                    img.save(os.path.join(folder, fn))
                    res["layer_files"].append(fn)
            except Exception:
                failed = True
                res = {"error": traceback.format_exc().strip().splitlines()[-1]}
                traceback.print_exc()
            json.dump(res, open(os.path.join(folder, name + ".json"), "w"), indent=1, default=str)
            results.append((mod, res))
        open(os.path.join(folder, "report.md"), "w").write(report(world, results, cat) + "\n")
        print("%s: %s" % (world.name, ", ".join(
            "%s %s" % (m.__name__.split(".")[-1], "FAILED" if "error" in r else "ok") for m, r in results) or "no checkers"))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
