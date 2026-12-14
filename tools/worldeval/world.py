"""The shared picture of one generated world that every checker reads.

    from worldeval.world import load
    w = load("~/.cache/dsttest/out/1797013381_P3_1_save.lua")

Coordinates. A tile is (tx, ty); arrays are indexed [ty, tx]. An entity sits at world (x, z),
4 units per tile; World.tile(x, z) converts. Distances are in tiles unless a name says otherwise.
"""
import base64, heapq, json, math, os, subprocess
from dataclasses import dataclass, field

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
# Tile id ranges from the game's constants.lua (WORLD_TILES_* and LEGACY_WORLD_TILES_*).
LAND_RANGES = ((2, 127), (256, 10497))
NOT_LAND_RANGES = ((1, 1), (128, 200), (201, 247), (10498, 14594), (14595, 18691), (65535, 65535))
SQRT2 = math.sqrt(2)
JUMP_COST = 10            # tiles one wormhole jump counts as; it costs 15 sanity, the conversion is assumed
WORMHOLE_PREFABS = ("wormhole",)   # repeatable two-way links; one-shot and other mods' teleporters are not


@dataclass
class Node:
    """One topology node: a patch of land the generator made from one room."""
    index: int          # 1-based, the value in World.node_of
    id: str             # "Task:n:Room" as saved
    task: str           # "" for nodes without one
    room: str
    cent: tuple         # (x, z) world units
    area: int
    tags: list
    story_depth: int    # the order the task was added in, not a ring
    neighbours: set = field(default_factory=set)   # node indexes joined by a topology edge


@dataclass
class World:
    name: str
    width: int
    height: int
    tiles: np.ndarray         # [h, w] uint16 tile ids
    tile_ids: dict            # tile name -> id, as saved ("GRASS": 6)
    node_of: np.ndarray       # [h, w] node index on land tiles, 0 on water and where there is no node
    nodes: list               # Node, nodes[i].index == i + 1
    ents: dict                # prefab -> float array [n, 2] of world (x, z)
    wormholes: list           # [((x, z), (x, z))], each pair once
    roads: list               # each a list of (x, z) world points along one road
    seed: int = 0
    mods: list = field(default_factory=list)   # enabled mod folder names
    warnings: list = field(default_factory=list)   # things load() could not read as the game would
    _cache: dict = field(default_factory=dict, repr=False)

    # ---- coordinates -------------------------------------------------------------------------
    def tile(self, x, z):
        """world (x, z) -> (tx, ty), clamped to the map"""
        tx = int(math.floor(x / 4 + self.width / 2 + 0.5))
        ty = int(math.floor(z / 4 + self.height / 2 + 0.5))
        return min(max(tx, 0), self.width - 1), min(max(ty, 0), self.height - 1)

    def point(self, tx, ty):
        """tile centre -> world (x, z)"""
        return (tx - self.width / 2) * 4, (ty - self.height / 2) * 4

    def ent_tiles(self, prefab):
        """[(tx, ty)] of every entity of that prefab"""
        return [self.tile(x, z) for x, z in self.ents.get(prefab, ())]

    def tile_name(self, tile_id):
        if "names" not in self._cache:
            self._cache["names"] = {v: k for k, v in self.tile_ids.items()}
        return self._cache["names"].get(int(tile_id), "?")

    # ---- land --------------------------------------------------------------------------------
    @property
    def land(self):
        """[h, w] bool: ground a player can walk on"""
        if "land" not in self._cache:
            t = self.tiles
            land = np.zeros(t.shape, dtype=bool)
            for lo, hi in LAND_RANGES:
                land |= (t >= lo) & (t <= hi)
            for tid in self.mod_tiles.values():
                land |= t == tid
            self._cache["land"] = land
        return self._cache["land"]

    @property
    def mod_tiles(self):
        """name -> id of saved tiles outside every range the game defines, taken as land.
        A mod can register such tiles (Island Adventures' sea is 10500 and up); OCEAN_* names are water
        and are left out."""
        known = LAND_RANGES + NOT_LAND_RANGES
        return {name: tid for name, tid in self.tile_ids.items()
                if not any(lo <= tid <= hi for lo, hi in known) and not name.startswith("OCEAN_")}

    @property
    def land_parts(self):
        """([h, w] int labels, sizes): 8-connected land masses, label 0 is water, 1 the largest"""
        if "parts" not in self._cache:
            land, h, w = self.land, self.height, self.width
            lab = np.zeros((h, w), dtype=np.int32)
            sizes = []
            for sy, sx in zip(*np.nonzero(land)):
                if lab[sy, sx]:
                    continue
                n = len(sizes) + 1
                lab[sy, sx] = n
                stack, count = [(sy, sx)], 0
                while stack:
                    y, x = stack.pop()
                    count += 1
                    for ny in (y - 1, y, y + 1):
                        for nx in (x - 1, x, x + 1):
                            if 0 <= ny < h and 0 <= nx < w and land[ny, nx] and not lab[ny, nx]:
                                lab[ny, nx] = n
                                stack.append((ny, nx))
                sizes.append(count)
            order = sorted(range(len(sizes)), key=lambda i: -sizes[i])
            remap = np.zeros(len(sizes) + 1, dtype=np.int32)
            for new, old in enumerate(order):
                remap[old + 1] = new + 1
            self._cache["parts"] = (remap[lab], [0] + [sizes[i] for i in order])
        return self._cache["parts"]

    @property
    def mainland(self):
        """[h, w] bool: the largest land mass"""
        return self.land_parts[0] == 1

    # ---- topology ----------------------------------------------------------------------------
    def node_at(self, x, z):
        """the Node under world (x, z), or None"""
        tx, ty = self.tile(x, z)
        i = int(self.node_of[ty, tx])
        return self.nodes[i - 1] if i else None

    @property
    def tasks(self):
        """task name -> [Node]"""
        if "tasks" not in self._cache:
            out = {}
            for n in self.nodes:
                out.setdefault(n.task, []).append(n)
            self._cache["tasks"] = out
        return self._cache["tasks"]

    @property
    def task_links(self):
        """task name -> set of task names it shares a topology edge with"""
        if "links" not in self._cache:
            out = {t: set() for t in self.tasks}
            for n in self.nodes:
                for j in n.neighbours:
                    other = self.nodes[j - 1].task
                    if other != n.task:
                        out[n.task].add(other)
            self._cache["links"] = out
        return self._cache["links"]

    @property
    def spawn(self):
        """world (x, z) of the spawn portal, or None"""
        for prefab in ("multiplayer_portal", "spawnpoint_master"):
            if len(self.ents.get(prefab, ())):
                return tuple(self.ents[prefab][0])
        return None

    # ---- walking -----------------------------------------------------------------------------
    def wormhole_tiles(self):
        """[((tx, ty), (tx, ty))]: each pair's ends on land (an end saved on a water tile moves to the land
        beside it); pairs with an end nowhere near land are left out"""
        out = []
        for a, b in self.wormholes:
            ends = []
            for x, z in (a, b):
                tx, ty = self.tile(x, z)
                ends.append((tx, ty) if self.land[ty, tx] else self.nearest_land(tx, ty))
            if ends[0] and ends[1]:
                out.append((ends[0], ends[1]))
        return out

    def walk(self, sources, wormholes=False, wormhole_cost=JUMP_COST, limit=math.inf):
        """Walking distance in tiles from the nearest source to every tile.

        sources: iterable of (tx, ty). Moves are the 8 neighbours over land (1, or sqrt 2 diagonally).
        wormholes=True adds every wormhole pair as a jump costing wormhole_cost tiles (JUMP_COST by default).
        limit stops the search past that distance (faster). Returns [h, w] float, inf where no path.
        """
        h, w, land = self.height, self.width, self.land
        dist = np.full(h * w, math.inf)
        flat = land.ravel()
        jumps = {}
        if wormholes:
            for (ax, ay), (bx, by) in self.wormhole_tiles():
                jumps.setdefault(ay * w + ax, []).append(by * w + bx)
                jumps.setdefault(by * w + bx, []).append(ay * w + ax)
        heap = []
        for tx, ty in sources:
            if 0 <= tx < w and 0 <= ty < h:
                i = ty * w + tx
                if dist[i] > 0:
                    dist[i] = 0.0
                    heap.append((0.0, i))
        heapq.heapify(heap)
        steps = ((-1, -1, SQRT2), (0, -1, 1.0), (1, -1, SQRT2), (-1, 0, 1.0), (1, 0, 1.0),
                 (-1, 1, SQRT2), (0, 1, 1.0), (1, 1, SQRT2))
        while heap:
            d, i = heapq.heappop(heap)
            if d > dist[i] or d > limit:
                continue
            y, x = divmod(i, w)
            for dx, dy, c in steps:
                nx, ny = x + dx, y + dy
                if 0 <= nx < w and 0 <= ny < h:
                    j = ny * w + nx
                    if flat[j] and d + c < dist[j]:
                        dist[j] = d + c
                        heapq.heappush(heap, (d + c, j))
            for j in jumps.get(i, ()):
                if d + wormhole_cost < dist[j]:
                    dist[j] = d + wormhole_cost
                    heapq.heappush(heap, (d + wormhole_cost, j))
        if limit < math.inf:
            dist[dist > limit] = math.inf
        return dist.reshape(h, w)

    def nearest_land(self, tx, ty, reach=6):
        """the land tile closest to (tx, ty) within reach tiles, or None (for things placed on water's edge)"""
        best, at = None, None
        for y in range(max(0, ty - reach), min(self.height, ty + reach + 1)):
            for x in range(max(0, tx - reach), min(self.width, tx + reach + 1)):
                if self.land[y, x]:
                    d = (x - tx) ** 2 + (y - ty) ** 2
                    if best is None or d < best:
                        best, at = d, (x, y)
        return at


def _grid(b64, w, h):
    raw = base64.b64decode(b64)
    return np.frombuffer(raw[len(raw) - w * h * 2:], dtype="<u2").reshape(h, w).copy()


def from_json(d, name=""):
    w, h = d["width"], d["height"]
    nodes = []
    for i, n in enumerate(d["nodes"]):
        ident = d["ids"][i]
        parts = ident.split(":")
        task, room = (parts[0], parts[-1]) if len(parts) > 2 else ("", ident)
        cent = tuple(n["cent"]) if n.get("cent") else (n.get("x", 0), n.get("y", 0))
        nodes.append(Node(i + 1, ident, task, room, cent, int(n.get("area") or 0), list(n.get("tags") or []),
                          int(d["story_depths"][i]) if i < len(d["story_depths"]) else -1))
    warnings, bad_edges = [], 0
    for edge in d["edges"]:
        a, b = (list(edge) + [None, None])[:2] if isinstance(edge, list) else (None, None)
        if isinstance(a, int) and isinstance(b, int) and 1 <= a <= len(nodes) and 1 <= b <= len(nodes):
            if a != b:
                nodes[a - 1].neighbours.add(b)
                nodes[b - 1].neighbours.add(a)
        else:
            bad_edges += 1
    if bad_edges:
        warnings.append("%d of %d topology edges name a node that is not in the save; rings may be incomplete."
                        % (bad_edges, len(d["edges"])))
    ents, by_id, outside = {}, {}, 0
    def on_map(r):   # the same rounding as World.tile, without the clamp
        return (r[0] is not None and r[1] is not None and 0 <= math.floor(r[0] / 4 + w / 2 + 0.5) < w
                and 0 <= math.floor(r[1] / 4 + h / 2 + 0.5) < h)

    for prefab, rows in d["ents"].items():
        inside = [r for r in rows if on_map(r)]
        outside += len(rows) - len(inside)
        if not inside:
            continue
        ents[prefab] = np.array([[r[0], r[1]] for r in inside], dtype=float).reshape(-1, 2)
        if prefab in WORMHOLE_PREFABS:
            for r in inside:
                if r[2]:
                    by_id[r[2]] = (r[0], r[1], r[3])
    if outside:
        warnings.append("%d entities lie outside the map or have no position and were left out." % outside)
    pairs, done = [], set()
    for ident, (x, z, target) in sorted(by_id.items()):
        if target and target in by_id and ident not in done and target not in done:
            done.update((ident, target))
            pairs.append(((x, z), by_id[target][:2]))
    roads = [[tuple(p) for p in r[1:]] for r in d.get("roads", []) if isinstance(r, list)]
    world = World(name, w, h, _grid(d["tiles"], w, h), dict(d["world_tile_map"]),
                  _grid(d["nodeidtilemap"], w, h).astype(np.int32), nodes, ents, pairs, roads,
                  int(d.get("seed") or 0), list(d.get("mods") or []), warnings)
    names = {tid: name for name, tid in world.tile_ids.items()}
    known = LAND_RANGES + NOT_LAND_RANGES
    odd = sorted(names.get(int(tid), "id %d" % tid) for tid in np.unique(world.tiles)
                 if not any(lo <= tid <= hi for lo, hi in known))
    if odd:
        warnings.append("Tiles outside the game's ranges, read as water when named OCEAN_* or unnamed and as land "
                        "otherwise: " + ", ".join(odd))
    # The saved map also gives each node the water around it. A node here is its land only, so that
    # "the tiles of a room" never counts sea.
    world.node_of[~world.land] = 0
    return world


def load(path):
    """Read a save file (<tag>_save.lua from test/gen.sh, or a server's save/session/<id>/<file>)."""
    path = os.path.expanduser(path)
    out = subprocess.run(["lua5.1", os.path.join(HERE, "save2json.lua"), path],
                         capture_output=True, text=True, check=True).stdout
    name = os.path.basename(path)
    if name.endswith("_save.lua"):
        name = name[:-len("_save.lua")]
    else:
        # a server's save/session/<id>/<file>: every server names these alike, so keep the folders that differ
        parts = [p for p in os.path.abspath(path).split(os.sep) if p and p not in ("save", "session")]
        name = "_".join(parts[-4:])
    return from_json(json.loads(out), name)


def synthetic(rows, ents=None, nodes=None, node_rows=None, wormholes=None):
    """A small world for tests. rows: strings, '#' land (GRASS), '.' ocean, other letters are land with
    that letter kept in World.letters. ents: prefab -> [(tx, ty)]. nodes: [(id, neighbours)] with ids like
    "Task:0:Room"; node_rows: strings of digits 1-9 (node index) or '.' per tile. wormholes: [((tx, ty), (tx, ty))]."""
    h, w = len(rows), len(rows[0])
    tiles = np.array([[201 if c == "." else 6 for c in r] for r in rows], dtype=np.uint16)
    node_of = np.zeros((h, w), dtype=np.int32)
    if node_rows:
        node_of = np.array([[0 if c == "." else int(c) for c in r] for r in node_rows], dtype=np.int32)
    ns = []
    for i, (ident, nb) in enumerate(nodes or []):
        parts = ident.split(":")
        task, room = (parts[0], parts[-1]) if len(parts) > 2 else ("", ident)
        ns.append(Node(i + 1, ident, task, room, (0, 0), int((node_of == i + 1).sum()), [], i, set(nb)))
    world = World("synthetic", w, h, tiles, {"GRASS": 6, "OCEAN_COASTAL": 201, "IMPASSABLE": 1}, node_of, ns, {}, [], [])
    world.ents = {p: np.array([world.point(tx, ty) for tx, ty in pts], dtype=float).reshape(-1, 2)
                  for p, pts in (ents or {}).items()}
    world.wormholes = [(world.point(*a), world.point(*b)) for a, b in (wormholes or [])]
    world.letters = rows
    return world
