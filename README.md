# World Layout

A Don't Starve Together server mod, named "Good World Gen tweaks" in game. Players download nothing. It changes world generation only, so it acts when a world is generated; existing saves keep their layout.

## What it does

**Ocean pieces near land.** Vanilla places Moon Quay, Pearl's island, Crab King, the Giant Whirlpool, the Waterlogged forests and the salt ponds on the first free square of deep ocean it finds, usually near the map's edge. This mod moves the same pieces, same counts, into the water players cross:

- Moon Quay, Pearl, Crab King and the Whirlpool go into bays and channels next to the mainland.
- **Giant Whirlpool near Lunar Island** (option): the Whirlpool takes the best bay whose square has at most 8 tiles of water between it and Lunar Island's coast (Meteor or Pebble Beach turf). With no such spot, or no Lunar Island, it falls back to the usual bay.
- Moon Quay keeps 12 tiles of water from any land, so it can't be seen from the shore, and its docks can't reach land.
- Pearl's island keeps 10 tiles of water around it, so Wagstaff's Celestial Scion arena has room.
- Salt ponds go on the crossing between the mainland and another land mass (such as Lunar Island) when the crossing is wide enough, otherwise into coastal bays. Waterlogged forests go into coastal bays: a forest needs a clear square about 46 tiles wide, wider than any crossing measured (28 to 34 tiles).
- **One giant Waterlogged forest** (option): the forests are placed side by side and joined with waterlog turf. If the first forest's bay has no room for the others next to it, the plan is redone with that bay excluded (up to 4 times). The joining turf has no trees, so the forest's emptiest spots (every plant 4+ tiles from a Knobbly tree, 8+ from a Great Tree trunk) get kelp patches of 3 to 5 plants, 8 tiles apart.
- Waterlogged and salt turf near the coast is written back after the game's ocean fill, which would otherwise punch holes in it.

**Things in the open ocean** (option). With those pieces moved next to land, the open sea is emptier. The mod fills its emptiest stretches (at least 18 tiles from land, the map's edge, the ship graveyard, any set piece and any landmark, 36 tiles apart, up to 14 plus the small forests below) with vanilla pieces: ocean monuments (a sunken chest among sea stacks), abandoned boats (a wreck with a treasure chest and fishing gear), salt ponds and barnacle patches (Klei's `waterplant1`/`waterplant2` layouts, which ship with the game but no vanilla room uses). The emptiest spots go first to small Waterlogged forests (option, 3 by default, on top of the 14; vanilla's smaller `Waterlogged2`/`3`/`4` layouts), so besides the giant forest a few minor ones sit out in the open sea. Pieces go out biggest first (small forests, then salt ponds, then the smaller pieces), so a chest or a wreck never takes room a bigger piece needed. The first small forest takes the emptiest spot; each next one takes the empty spot farthest from the others, so they scatter over the map. The extras go in after vanilla's ocean blend, so the water under each one is put back as it was (no square patch of another depth), and the water around a small forest's or salt pond's turf gets shallows like vanilla's: coastal at its edge, swell a few tiles out, with a wandering edge.

A piece that doesn't fit, or fails to place, is left to vanilla. A world whose ocean doesn't have a piece (the classic task set) doesn't get it.

**Hidden from the server browser** (option): the mod leaves itself out of the mod list in the server listing.

## Options

| Option | Default | |
|---|---|---|
| `ocean_pieces` | on | Ocean pieces near land |
| `giant_waterlogged` | on | Join the Waterlogged forests into one (needs `ocean_pieces`) |
| `whirlpool_lunar` | on | Put the Giant Whirlpool in the water around Lunar Island (needs `ocean_pieces`) |
| `minor_waterlogged` | 3 | Small Waterlogged forests in the open sea, 0 to 4 (needs `ocean_extras`) |
| `ocean_extras` | on | Fill the emptiest open ocean with vanilla pieces (works with `ocean_pieces` off too) |
| `hide_from_server_list` | on | Leave the mod out of the server browser's mod list |
| `debug_map` | off | Print the tile map to the server log (for the tests) |

## Release

| To | Run |
|---|---|
| Test | `test/gen.sh` then `test/check.py` (needs a local dedicated server; see [test/](test)) |
| Build an upload | `tools/pack.sh`, upload `build/world-layout/` with `preview.png` as the Workshop preview, then `tools/pack.sh --record test` (or `live`) |

Workshop item ids are in `workshop.ids`, every upload in `releases.txt`.

## More

[RESEARCH.md](RESEARCH.md) has what the game scripts show, the measurements behind each rule, open questions, and a log of observed worlds. [test/](test) generates worlds on a local dedicated server and checks them.
