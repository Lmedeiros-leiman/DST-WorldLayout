# World Layout

A Don't Starve Together server mod, named "Good World Gen tweaks" in game. Players download nothing. It changes world generation, so it acts when a world is generated and existing saves keep their layout; the one thing it does while the game runs is shut a wormhole during the Scion fight (below).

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

**Wormhole areas** (option). Vanilla drops 8 wormholes into random biomes and links them two by two in the order they were made, so where a wormhole leads is luck: most worlds have one place where several of them meet, or none. The mod replaces them, however many the world had, with 12 wormholes in four areas of the mainland. Every area has three wormholes, one to each of the other areas, so from any of the four you reach any other in one jump.

- The first area is the safe spot nearest the spawn portal. The other three go where they cut the most walking to the places players travel to (Pig King, the Oasis, Dragonfly, the Moon Stone and so on), at least 70 walking tiles apart (50, then 35, on a small mainland).
- An area isn't marked and has no visible centre. Its three wormholes sit at uneven distances (6 to 14, 16 to 30 and 30 to 46 walking tiles from a point nobody sees; up to 16 tiles wider when nothing better fits), at least 14 tiles from any other wormhole.
- Each of the three looks for a different biome (the game's own regions: the Pig King's forest, the Oasis desert and so on) on turf of a different colour, or failing that just a different biome, and for a spot inland, 6 tiles from water or at least 3. A mainland is thin, half of it lies within 5 tiles of water, so that can't always be had: when no other biome is in reach, two of the three share one and then stand 30 tiles apart if there is room. When all three would still share a biome, the outermost goes to the nearest other one, up to 110 walking tiles from the centre.
- Two areas shouldn't run into one place with six wormholes: a wormhole keeps 45 tiles from the wormholes of the other areas, or 30, when that still leaves it a spot of the kind above. A different biome comes before this, so on a narrow mainland two areas can still meet.
- No wormhole within 15 walking tiles of a spider den, a hound mound, a MacTusk camp, a chess piece, a goose nest and the like, none within 20 tiles of a MacTusk camp even across water (the hunting party roams 10 tiles from the camp and goes after players 10 tiles from itself), none within 18 tiles of a meteor field's centre (showers reach 17), and none within 5 tiles of a tallbird nest.
- A wormhole goes on a free tile with land on every side, at least 2 tiles from a road or trail. Trees, grass, rocks and other common things in the 3 by 3 tiles around it are removed; anything else within two tiles rules the spot out.
- **Rare island wormhole** (option, one world in 100): one of the six pairs keeps one end and has the other on Moon Quay (on the island itself, never a dock), on Pearl's island or on the main Lunar Island. The three islands are equally likely. Nothing on the island is removed for it: it takes an empty tile. It also keeps off the spots the game builds on later, so nothing ends up standing on top of it: on Pearl's island the Celestial Scion, its lever, Wagstaff's workstation, junk piles and fence, the spots the drones stand on and the arena's wall; on Moon Quay the house, bee box, drying racks and lure plant patch Pearl brings when she moves there.
- **Wormhole shuts in the Scion fight** (option, on): Wagstaff's Celestial Scion fight is built on Pearl's old island and holds its players inside a barrier until the boss is beaten or the fight resets. The game keeps blink staffs, Wortox and the like from crossing that barrier, but not wormholes, and an island wormhole on Pearl's island stands inside the arena. So while the barrier is up, a wormhole inside the arena or within a tile of its wall closes (it plays its closing animation, offers no Jump In, as when nobody is near, and takes no items), and so does the wormhole it leads to: nobody jumps out and nobody pops in. Winona can't pick it on her map either, and a map jump already on its way there is refused: the player hops back out with no sanity lost, but the rose residue is used up. A jump already started fails and the player hops back out, with no sanity lost. Both ends open again when the barrier comes down, also after a server restart mid-fight. Only wormholes are touched, never the caves' tentacle pillars, and in a world with no wormhole near the arena it does nothing.

**Goose nests spread out** (option). The game drops a Moose/Goose nest into each of several biomes, and some worlds also get a breeding ground with four nests in one room, so some ends of the map have two or three nests, or a nest beside a MacTusk camp, and others have nothing. A nest with another nest or a MacTusk camp within 40 tiles is moved to the land farthest from every landmark, camp and other nest: a reason to go back there each spring. A part of the map that has a landmark (the Oasis, Dragonfly, the Pig King) already has its reason, so it doesn't need a goose; a wormhole or a cave entrance is a way to travel, not a reason, and doesn't count. When suitable land more than 70 walking tiles from every landmark, camp and nest is still left after that, up to two more nests move there: the ones standing closest (within 35 tiles) to a landmark, a camp or another nest, one without a pond first. A moved nest only goes onto grass, forest or deciduous turf in a biome that is at least a tenth such turf, so never into a desert or a swamp nor onto the grass around the Oasis, 40 tiles from every other nest and camp (30, then 20, when there is no such place), 15 from a wormhole, 2 from a road and out of reach of meteor showers. Of two nests the one with a pond beside it stays; a moved nest that had a pond leaves it and its berry bushes behind. The game puts a goose on half of the nests each spring (rounded up), so not every nest is visited every year.

**Swamp zones** (option). The game scatters the swamp's things evenly over all of it, so the edge of a swamp is as deadly as its middle and nothing draws a player further in. The mod puts the same things in three zones, by how far a tile is from the swamp's border:

- **Edge** (about the outer third of the swamp, at least 3 tiles deep): four in five of the marsh trees and spiky bushes. No tentacle, merm house or spider den is moved here.
- **Middle**: merm houses in groups of up to 4 and spider dens in groups of up to 3. Where there is a group of each, the spider group is put 6 to 9 tiles from the merm group, so the two share a border. A quarter of the tentacles and half the ponds are here too.
- **Centre**: the reeds, on the deepest tiles, with three quarters of the tentacles around them, one within 2 tiles of each reed where there is room. The other ponds.
- The last fifth of the trees and bushes stands thinly over the middle and the centre.
- The zones have no hard line between them. Within 2 tiles of where one zone ends and the next begins, a tile falls to either by chance, so the trees thin out inwards and the tentacles thicken over a band. One thing is fixed: the first 3 tiles from the border and the way through are always edge.
- These are first choices. In a cramped swamp a house or den takes the nearest free tile to its group, a spider group shares its merm group's ground, and a reed a tile further out. The distances from the border, the way through and the roads always hold.
- The layout follows the swamp's kind. A swamp with land on one side is a dead end and gets rings from its border inwards. A swamp with land on two or more sides is also the way from one to the other: the route from its widest side to each of the others counts as border too, along the swamp's road when one joins them and along the shortest walk when none does. Trees and bushes line that route, tentacles keep 3 tiles off it, merm houses and spider dens 6.
- Nothing is added or removed. Mushrooms, evergreens, pig heads and everything else in the swamp stays where it was. Roads stay clear for 2 tiles on each side.
- Set pieces stay as they are: the reed field ringed by tentacles, the skeleton in its ring of tentacles, the rotted base, sinkholes, Touch Stones. So does everything within 2 tiles of a set piece's own tentacle, reed, tree or pond and everything next to its bare ground, which can leave one of the game's tentacles standing at the swamp's edge.
- The swamp is all the marsh turf joined to the swamp biome's marsh. A swamp under 600 tiles, or too narrow for three zones, is left as the game made it, and so is any swamp when the plan fails or the world's roads can't be read.
- It runs before the wormholes and goose nests are planned, so those keep their distances from where the tentacles, merms and spiders end up.

**Tumbleweed spawners, at least 5** (option). The game scatters tumbleweed spawners over the Dragonfly's desert by chance, so a world can end up with 2 or with 16; each keeps 4 to 7 tumbleweeds rolling. A world with fewer than 5 gets more, up to 5. They go in the same kinds of desert room the game uses, never in the Dragonfly's own room, on bare land a tile from the water and 12 tiles from every other spawner where the desert has the room. The game's own spawners stay where they are. A world with no spawner at all gets none, and so does a world whose tumbleweed setting was changed from the default.

**Roads** (option). Each world gets one of three kinds of roads, picked by its seed: joined roads in half of the worlds, rings in 3 of 10, and the game's own roads untouched in 2 of 10. The option can also fix one kind for every world.

*Joined.* The game draws about 15 separate roads in about 8 pieces, and most of their ends stop in open ground. The mod keeps the roads that work and joins the rest:

- The pieces are joined across biome borders into one network where the land allows. Two pieces with only road-free ground between them (a killer bee field, a goose breeding ground, the Moon Stone's room) are joined by one road across it. No road ever enters the Oasis desert, so a part of the map that lies behind it keeps a network of its own: about half of the worlds end with one network and half with two.
- A road passes within about 6 tiles of the spawn portal. One passes within 8 tiles of a wormhole of each wormhole area, when there is open ground to it, and stays at least 1.5 tiles off every wormhole.
- Loops round a small patch of land (under 200 tiles) are cut and the worst zigzags straightened, so there is about a fifth less road than before.
- But for those crossings, no new road goes where the game puts none. None goes over water or docks.
- Trees, grass, rocks and other common things on a road are removed. A new road goes around anything else, such as a pond, a pig house or a set piece. A few of the game's own roads still run over such a thing where there is no way around.
- The swamp, the wormholes and the goose nests are planned after the roads and keep their distances from them.
- When the plan fails, the world keeps the game's roads and the log says why.

*Rings.* None of the game's roads are kept. The world gets 4 to 7 closed loops of wide road that join nothing, each along the edge of one whole biome, about 4 tiles inside it, in whatever shape the biome has. The biome the spawn portal stands in is tried first, and its loop bends in to pass the portal; the other loops go to the biggest biomes that have room for one, biggest first. A biome with a room the game keeps roads out of (the Moon Stone's, a killer bee field) gets its loop round the rest of it. A loop stays inside its biome, never crosses itself, keeps off the same ground as a joined road and stays at least 6 tiles from the other loops. A biome gets no loop when it is too small or too thin, when a loop could only go round a part of it, when the game keeps roads out of all of it (the Oasis desert), or when it is the swamp, whose zones need the ground along its edge. A small biome, like the clearing round the portal, counts as part of the neighbour around it. No road is led to the wormhole areas. When fewer than two biomes can hold a loop, the world keeps the game's roads.

*With Uncompromising Mode.* That mod keeps roads out of its Hooded Forest, and so does this one where the forest is an edge of the land. Where the forest lies between two parts of the land (land on two or more sides of it, counted as for the swamp), the roads take it as any ground: a joined road goes through it and a branch leads to the Moon Stone inside; in a rings world it can get a loop like any big biome. Its ferns on a road are removed, its giant trees are gone around.

*The game's own.* Nothing about the roads is changed.

Three more road styles are in the code but have no option yet: `spine` (one main road through the mainland with short branches), `ring` (a loop round the middle with spokes) and `sparse` (portal, Pig King and the nearest landmarks). A file that runs before `land.lua` can pick one by setting `ROAD_STYLE`.

A piece that doesn't fit, or fails to place, is left to vanilla. A world whose ocean doesn't have a piece (the classic task set) doesn't get it. When the wormhole areas don't fit (too little land, no room for a wormhole), the world keeps the game's own 8 wormholes. Caves are untouched.

**Rare MacTusk overpopulation** (option, one world in 100). A meme world: every MacTusk camp the game made on the mainland becomes a village of five, so a world with 3 camps has 15 and a world with 1 has 5. The four new camps stand 2 to 4 tiles from the game's camp and 2 tiles from each other: an igloo is a tile and a half wide, so they stand shoulder to shoulder with room to walk between. Each takes an empty tile of open ground, never a set piece's, that can be walked to from the camp, 2 tiles from water, and nothing is removed for it. Clear ground is taken first, then ground with trees or other things beside it; beside a road a camp may stand a tile off the road, and one with no room that close goes up to 8 tiles out. A camp with no such tile at all gets fewer than four, and the log says how many. Each camp sends out its own hunting party in winter, so a village means five parties in one place. The camps are added before the wormholes and goose nests are placed, so those keep their distance from the new camps too. Only the camp itself is copied, not what a mod puts in the camp's room.

## Options

| Option | Default | |
|---|---|---|
| `ocean_pieces` | on | Ocean pieces near land |
| `giant_waterlogged` | on | Join the Waterlogged forests into one (needs `ocean_pieces`) |
| `whirlpool_lunar` | on | Put the Giant Whirlpool in the water around Lunar Island (needs `ocean_pieces`) |
| `minor_waterlogged` | 3 | Small Waterlogged forests in the open sea, 0 to 4 (needs `ocean_extras`) |
| `ocean_extras` | on | Fill the emptiest open ocean with vanilla pieces (works with `ocean_pieces` off too) |
| `wormhole_areas` | on | 12 wormholes in four linked areas instead of the game's 8 |
| `island_wormhole` | 1 in 100 | One wormhole leads to an ocean island: never, 1 world in 100, or always (needs `wormhole_areas`) |
| `arena_wormhole` | on | While the Scion fight's barrier is up, shut any wormhole in or next to the arena, and the one it leads to (acts while the game runs, on old saves too) |
| `spread_nests` | on | Move goose nests that have another nest or a MacTusk camp within 40 tiles, and up to two more, to the parts of the mainland with no landmark, camp or nest |
| `tusk_overpopulation` | 1 in 100 | Every MacTusk camp on the mainland becomes a village of five camps: never, 1 world in 100, or always |
| `swamp_zones` | on | Rearrange the swamp's own things into an edge of trees and bushes, a middle of merm and spider groups and a centre of tentacles and reeds |
| `tumbleweed_min` | 5 | A world with fewer tumbleweed spawners than this gets more, in the Dragonfly's desert: the game's count, 4, 5, 6 or 8 |
| `roads` | one of three | `mix`: joined (50 worlds in 100), rings (30) or the game's own roads (20), picked by the world's seed. Or one of `joined`, `rings`, off (the game's own) for every world |
| `debug_map` | off | Print the tile map to the server log (for the tests) |

## Release

| To | Run |
|---|---|
| Test | `test/gen.sh` then `test/check.py` (needs a local dedicated server; see [test/](test)). `lua5.1 test/land_offline.lua <save>` runs the land placement (roads, swamp zones, the MacTusk meme, wormholes, nests) on a saved world without the game and checks the result (the island wormhole against the game's own scripts, when their folder is there); `lua5.1 test/arena_wormhole_offline.lua` checks the Scion fight wormhole with the game's own teleporter and arena code |
| Build an upload | `tools/pack.sh`, upload `build/world-layout/` with `preview.png` as the Workshop preview, then `tools/pack.sh --record test` (or `live`) |

Workshop item ids are in `workshop.ids`, every upload in `releases.txt`.

## More

[RESEARCH.md](RESEARCH.md) has what the game scripts show, the measurements behind each rule, open questions, and a log of observed worlds. [test/](test) generates worlds on a local dedicated server and checks them.
