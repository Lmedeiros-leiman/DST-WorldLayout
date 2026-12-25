"""catalog.tsv as a lookup: what each prefab means to the checkers."""
import os
from dataclasses import dataclass

HERE = os.path.dirname(os.path.abspath(__file__))


@dataclass(frozen=True)
class Thing:
    prefab: str
    label: str      # several prefabs can share a label ("trees"); count kinds by label
    kind: str       # basic, renewable, creature, landmark, travel, ocean, ignore
    interest: int   # 0 none, 1 loose rule only, 2 strict rule too
    danger: int     # 0 to 3
    note: str = ""


class Catalog(dict):
    """prefab -> Thing"""

    def unknown(self, world):
        """prefabs in the world that the catalogue does not list, sorted"""
        return sorted(p for p in world.ents if p not in self)

    def labelled(self, world, kinds=None, min_interest=0, min_danger=0):
        """label -> [(tx, ty)] for every catalogued entity in the world that passes the filters"""
        out = {}
        for prefab, thing in self.items():
            if kinds and thing.kind not in kinds:
                continue
            if thing.interest < min_interest or thing.danger < min_danger or prefab not in world.ents:
                continue
            out.setdefault(thing.label, []).extend(world.ent_tiles(prefab))
        return out


def load(path=None):
    cat = Catalog()
    with open(path or os.path.join(HERE, "catalog.tsv")) as fh:
        for line in fh:
            if line.strip() and not line.startswith("#"):
                f = line.rstrip("\n").split("\t")
                cat[f[0]] = Thing(f[0], f[1], f[2], int(f[3]), int(f[4]), f[5] if len(f) > 5 else "")
    return cat
