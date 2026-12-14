#!/usr/bin/env python3
"""run.py [-o OUT] [--only a,b] <save file or folder>...

Runs every checker in checkers/ on each save (<tag>_save.lua in a folder) and writes, per world,
OUT/<world>/<checker>.json, the checker's map layers as PNG, and OUT/<world>/report.md; with several
worlds also OUT/index.md, one row per world.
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
    out += ["- " + w for w in world.warnings] + ([""] if world.warnings else [])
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


# The figures shown side by side in index.md: (checker, figure, short heading, True when lower is better).
INDEX = [("base_anywhere", "sparse spots (%)", "sparse spots %", True),
         ("biome_mix", "land with nothing useful (%)", "empty rooms %", True),
         ("rings", "deepest ring", "deepest ring", True),
         ("rings", "outermost landmarks", "outermost landmarks", None),
         ("wormholes", "wasted pairs", "wasted pairs", True),
         ("wormholes", "network shrinks trips by (%)", "wormholes shrink trips %", False),
         ("trips", "best area mean trip (tiles)", "best base mean trip", True),
         ("trips", "spread (last / best)", "base spread", True),
         ("biome_mix", "attractions missing", "missing", None)]


def index(summaries):
    """One row per world. The order is a draft rank: the mean of each world's rank on the figures that
    have a better direction. Equal values share a rank, a world missing a figure takes the worst rank
    for it, and a world with no figure at all is listed last as unranked. A viewing order, not a verdict."""
    names = sorted(summaries)
    score = {n: [] for n in names}
    for checker, figure, _, lower in INDEX:
        if lower is None:
            continue
        nums = {n: summaries[n].get(checker, {}).get(figure) for n in names}
        nums = {n: v for n, v in nums.items() if isinstance(v, (int, float)) and not isinstance(v, bool)}
        if len(nums) < 2:
            continue
        distinct = sorted(set(nums.values()), reverse=not lower)
        for n in names:
            score[n].append(distinct.index(nums[n]) if n in nums else len(distinct))
    has_data = {n: any(isinstance(v, (int, float)) for figs in summaries[n].values() for v in figs.values())
                for n in names}
    mean = {n: (sum(v) / len(v) if v else 0.0) for n, v in score.items()}
    ranked = sorted((n for n in names if has_data[n]), key=lambda n: (mean[n], n))
    unranked = [n for n in names if not has_data[n]]
    out = ["# Worlds", "", "Best draft rank first. Each world's folder has its report and maps.", "",
           "| world | " + " | ".join(h for _, _, h, _ in INDEX) + " |", "|---|" + "---:|" * len(INDEX)]
    for n in ranked + unranked:
        cells = [cell(summaries[n].get(c, {}).get(f, "")) for c, f, _, _ in INDEX]
        out.append("| [%s](%s/report.md)%s | " % (n, n, "" if has_data[n] else " (unranked)") + " | ".join(cells) + " |")
    return "\n".join(out) + "\n"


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
    only = set(filter(None, args.only.split(",")))
    mods = discover(only)
    unknown = only - {m.__name__.split(".")[-1] for m in mods}
    if unknown:
        sys.exit("no such checker: %s (have: %s)" % (", ".join(sorted(unknown)),
                                                     ", ".join(m.__name__.split(".")[-1] for m in discover())))
    cat = catalog.load()
    failed = False
    summaries = {}
    for path in paths:
        world = worldmod.load(path)
        base, k = world.name, 2
        while world.name in summaries:      # two saves with the same name: keep both
            world.name = "%s-%d" % (base, k)
            k += 1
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
        summaries[world.name] = {m.__name__.split(".")[-1]: r.get("figures", {}) for m, r in results}
        print("%s: %s" % (world.name, ", ".join(
            "%s %s" % (m.__name__.split(".")[-1], "FAILED" if "error" in r else "ok") for m, r in results) or "no checkers"))
    if len(summaries) > 1:
        open(os.path.join(args.out, "index.md"), "w").write(index(summaries))
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
