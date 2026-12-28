# World layout research

Rolling notes on getting consistently good world layouts for multiplayer servers. Add observations from play to the log at the bottom; move anything settled into the sections above it.

## The problem

A "bad world" is one where the useful parts of the map are too far apart:

- **Whole-map donut.** The overworld forms one big ring around an impassable middle. Players base on one half and have to walk around to reach the other half. Boats help across small gaps, but rowing the whole radius is not a fix.
- **Dead filler.** Interesting biomes sit far from each other, and the land between them is plain grass or forest with no landmarks.
- **Ocean setpieces in the far corners.** Moon Quay, Pearl's island, the Giant Whirlpool and Frostjaw's ice arena can end up at the map's edge, a long boat trip from the mainland. They should sit a short trip off the mainland coast.

The goal: every world has a few hot spots where several useful biomes, setpieces or ocean features sit close together, so most base spots have something worth having nearby.

Donuts are fine when they're local. Forest and savanna ringing each other is OK. It's better when the hole is only a thin river, or when something useful sits inside the ring (Pearl's island, waterlogged forest, salt formations).

## What the game scripts show

Source: the game's `scripts/` (read from the [taichunmin mirror](https://github.com/taichunmin/dont-starve-together-game-scripts)). Recheck against the installed server's `scripts.zip` after game updates.

- **The `loop` setting adds one blank between a region's first and last task.** At the end of `Story:GenerateNodesForRegion` in `map/storygen.lua`, the game calls `SeperateStoryByBlanks(entranceNode, finalNode)`, which adds one impassable blank node linked to both. `map/forest_map.lua` maps `loop` to `loop_percent`: `never` 0, `default` nil (which falls back to a 50% chance), `always` 1.0. It runs once per region: the mainland, and also Lunar Island (`AddRegionsToMainland` calls the same function), so `"never"` removes it there too. In 19 medium worlds with `loop = "always"`, none had a whole-map ring, though most had small enclosed lakes (see "Loops with landmarks inside"). I didn't compare against `never`, so which lakes come from the blank is open.
- **Local donuts are separate.** Tasks with `make_loop` loop inside themselves (`task_node:MakeLoop()`), and `island_percent` can cut single tasks off with blanks. `loop = "never"` doesn't touch either. It removes one graph operation; it doesn't guarantee the final coastline can never wrap into a ring by chance.
- **`branching`** picks which earlier task a new task hangs off. The forest's `layout_mode` (`map/locations.lua`) is `LinkNodesByKeys` (`map/storygen.lua`), where `default` and `random` both pick a random eligible parent, `most` the one added earliest, `least` the one added latest, `never` the end of the chain (one long line). Round-robin applies only to `RestrictNodesByKey` (Lunar Island). `story_depth` is insertion order, not distance from spawn, so `most` is not guaranteed to cluster things near the start. Worth testing, not worth assuming.
- **`world_size`** sets the minimum map dimension: small 50, medium 400, default (large) 425, huge 450. Medium is about 6% shorter per side than default, about 11% less area.
- **Retry hook for rerolling.** `worldgen_main.lua` calls `forest_map.Generate(...)` up to 5 times while it returns `nil`, then gives up and world generation fails. `forest_map` is a module table (`return { Generate = Generate, ... }`) and mods load before generation (`ModManager:LoadMods(true)`), so a worldgen mod can wrap `Generate`. Not tested yet.

## Vanilla settings that help

These take effect only when a world is generated; existing saves keep their layout.

- **Forest: `loop = "never"`.** Removes the blank between the first and last task, on the mainland and Lunar Island. Local loops stay. With `always`, 19 medium worlds had no whole-map ring, so this setting may matter less than first thought; `never` and `default` weren't measured side by side.
- **Caves: keep `loop` at vanilla.** Caves run edge to edge by design, and the Lazy Explorer covers the distance once players reach the Ruins.
- **Caves: more basic resources.** One step up, `default` to `often`, for `grass`, `sapling`, `trees`, `mushtree`, `flower_cave` and `berrybush`. `often` multiplies those prefabs' world-gen spawn amount by 1.5 (`MULTIPLY` in `map/forest_map.lua`). Each setting covers a prefab group (`TRANSLATE_TO_PREFABS`): `grass` includes grass gekkos, `sapling` includes twiggy trees and loose twigs, `trees` is evergreens, sparse evergreens, birchnut and marsh trees, `mushtree` is all mushroom trees including moon ones, `flower_cave` is the single, double and triple light flowers.

Uncompromising Mode (2039181790) doesn't set `loop` or add blanks (checked in its `modworldgenmain.lua`, December 2026). Other world-gen mods not checked.

## Ocean setpieces near the mainland

Read from the live dedicated server's `scripts.zip` (build 765779, December 2026). The mirror above is older: it predates the Giant Whirlpool and the small Moon Quay.

### Where vanilla puts them

Moon Quay, Pearl's island and the Giant Whirlpool are placed at world generation, in the same call:

- `map/rooms/forest/terrain_ocean.lua`: the `OceanRough` room lists them in `countstaticlayouts`: `HermitcrabIsland` 1, `MonkeyIsland` 1 when `WorldSim:GetWorldSize() >= 425` (default and huge worlds), `MonkeyIslandSmall` 1 below that (medium and small worlds, if the final tile map keeps the requested side; `WorldSim:ConvertToTileMap` runs in between and I haven't checked a generated world), `OceanWhirlBigPortal` 1. The same room's `required_prefabs` lists `hermithouse_construction1`, `monkeyqueen` and `oceanwhirlbigportal`, so a generation that fails to place any of them panics and returns `nil` (`map/forest_map.lua`, the required prefab check near the end of `Generate`).
- `map/forest_map.lua`: after the land is final, `Ocean_ConvertImpassibleToWater` turns the void into ocean tiles, then `PopulateOcean` runs each ocean room in order (`OceanCoastalShore`, `OceanCoastal`, `OceanSwell`, `OceanRough`, `OceanHazardous`). For a room with `countstaticlayouts`, `PopulateWaterType` calls the global `Ocean_PlaceSetPieces(set_pieces, add_fn, obj_layout, populating_tile, ...)` with `populating_tile = WORLD_TILES.OCEAN_ROUGH`.
- `map/ocean_gen.lua`: `Ocean_PlaceSetPieces` shuffles the pieces and places each with `PlaceOceanLayout`, which calls `findLayoutPositions(size, OCEAN_WATERFALL_MAX_DIST + 2, OCEAN_ROUGH, 1, min_dist)`. That scans rows from a random start tile and takes the first square where every tile (the layout plus `min_dist_from_land` around it) is unreserved `OCEAN_ROUGH`. It stays 16 tiles off the map border (`OCEAN_WATERFALL_MAX_DIST` is 14). Distance to land is never scored.
- Rough ocean is what's left after the blend in `Ocean_ConvertImpassibleToWater`: tiles that aren't near land, aren't in a noise swell patch (`do_noise` turns open void into swell where its noise passes 0.55), and aren't ship graveyard. On a square map the biggest rough areas are the corners and edges. Nothing pulls the pieces toward land, so a corner is a likely outcome.
- How far out rough starts: `do_groundfill` paints coastal tiles 1, 9, 17 and 25 tiles off the coast (`fillOffset` 8, `fillDepth` 4), and the blur (`sigma` 3, threshold 0.05) keeps swell beyond that. A one-dimensional model of the blur puts the first rough tile about 29 tiles off a straight coast. The blur itself is C++, so this is an estimate until measured on a generated world.
- Footprints: `GetLayoutSize` is the layout's tile side, and the checked square adds `min_dist_from_land` on each side. Moon Quay's layout file is 36 tiles (46 checked, margin 5 from the default in `map/ocean_gen_config.lua`) and the small one 27 (37), but the game loads the small one under both names (see "Shallows around the islands"), Pearl's island 20 (20, margin 0 in `map/layouts.lua`), the Giant Whirlpool 10 (20, margin 5 in `map/layouts.lua`). Crab King is the `OceanSwell` room's piece, so it already sits closer in.
- Each of the three adds a topology node (`add_topology`, room ids `StaticLayoutIsland:HermitcrabIsland`, `StaticLayoutIsland:MonkeyIsland`, `StaticLayoutIsland:OceanWhirlBigPortal`). `Ocean_PlaceSetPieces` returns the number tried, not the number placed, but the topology's `ids` list grows by one per placed piece, which is how a wrapper can tell.

Frostjaw is different: `components/sharkboimanager.lua` builds the ice arena while the world runs, not at generation.

- On `worldmapsetsize`, and again each time an arena's cooldown ends (`TUNING.SHARKBOI_ARENA_COOLDOWN_DAYS`, 20 days, counted from when the last Frostjaw entity is removed, which is probably when he leaves after trading rather than when the fight ends), `FindAndPlaceOceanArenaOverTime` asks `Map:GetGoodOceanArenaPoints()` (`components/map.lua`). Those come from a grid scan every 50 tiles: a point counts when a 13 by 13 tile square around it is all ocean, no player is within 35 units, and nothing tagged as a structure or blocker is near. The cache stops at 50 to 100 points.
- If that first `TryToPlaceOceanArena` call finds no point, nothing calls it again until the next load (no arena means no cooldown, so no relocation either). Vanilla has the same gap.
- `TryToPlaceOceanArena` sorts the points with `self.SortByOceanDepth_DeepestFirst`: deepest tile first (`TUNING.ANCHOR_DEPTH_TIMES`, hazardous 10, rough 8, swell 6, coastal 2), then closest to the map center. So the arena goes to the ship graveyard if any grid point lands in one, else to the rough point nearest the center. Rough means far from land again.
- Both the sort and `self.CustomAllowTest_OceanArena` (which always returns `true`) are fields on the component, so `AddComponentPostInit("sharkboimanager", ...)` can replace them without touching vanilla files.
- Because it runs live, a fix applies to existing saves too: at the next relocation, or right away when no arena exists yet. An arena that already exists stays until its cooldown ends.

Uncompromising Mode (2039181790) touches the `OceanSwell` and `OceanRough` rooms only through `countprefabs` (siren setpieces) and `distributeprefabs`. It doesn't change `countstaticlayouts`, `Ocean_PlaceSetPieces` or `sharkboimanager`, and it doesn't set `loop`.

### Plan: place them near the mainland

This part doesn't need rerolls. It's cheap and runs inside the one generation.

World generation (Moon Quay, Pearl, Giant Whirlpool):

1. In `modworldgenmain.lua`, wrap `GLOBAL.Ocean_PlaceSetPieces`. When `populating_tile` is `OCEAN_ROUGH`, copy `set_pieces` (it's the room's own table, reused if `Generate` retries), take the target pieces out of the copy, and pass the rest to the original. `forest_map` is required before mods load (`worldgen_main.lua`), and both callers look the global up at call time, so the wrap takes effect.
2. Find the mainland: the largest 4-connected group of land tiles (`IsLandTile(WorldSim:GetTile(x, y))`). Lunar Island and other islands don't count. Then an 8-connected (chessboard) breadth-first distance from the mainland over every tile, so a square's corners aren't counted as farther than its edges. About 160,000 tiles on a medium map, once per generation.
3. Evaluate each target's vanilla count (`MonkeyIsland` and `MonkeyIslandSmall` are both keys, with count functions that return 1 or 0 by world size). Skip zeros; never pass a literal 1.
4. Place each remaining piece with the original `Ocean_PlaceSetPieces({[name] = count}, ...)`, but first call `Ocean_SetWorldForOceanGen(proxy)`. Every tile read, reservation and node-id write in that path goes through the `world` that function sets, and the same object goes into `ReserveAndPlaceLayout`. The proxy forwards every method to `WorldSim`, except `IsTileReserved`, which also reports `true` for tiles farther than D from the mainland. Its `__index` must return `nil` for methods `WorldSim` lacks (`object_layout.lua` tests `world.MakeSafeFromDisconnect` for truthiness). Restore `WorldSim` afterwards.
5. D bounds the far edge of the checked square, not the near edge, because every tile of the square has to pass. So D per piece is: the nearest unreserved rough tile's distance from the mainland (read off the distance map, not guessed) + the checked square's side + slack. With rough starting about 29 tiles out, that's about 75 for Moon Quay, 66 for the small one and 49 for Pearl and the Whirlpool. Widen the slack in steps until the piece lands; detect landing by the topology `ids` count. A failed try changes nothing (`PlaceOceanLayout` reserves and writes only after it finds a spot). If the widest band fails, place it the vanilla way, never fail generation over it. The required prefab check would panic otherwise.
6. Log each piece's final distance to the mainland.

Frostjaw: in `AddComponentPostInit("sharkboimanager", ...)`, replace `SortByOceanDepth_DeepestFirst` with a sort by distance to the mainland coast, nearest first. The sort, `CustomAllowTest_OceanArena` and `TryToPlaceOceanArena` are all read through `self` at call time. The 50-tile grid is coarse (the nearest grid point can still be 25 or more tiles off), so better to also override `TryToPlaceOceanArena` with its own candidate points from a finer scan along the coast. It still has to pass `Map:CheckForBadThingsInOceanArena`, so the arena never lands on boats or structures. Near-coast points fail that check more often (players nearby), so the override has to reschedule itself on failure or fall back to the vanilla points.

Open questions:

- What D feels right in play. The nearest legal spot for Moon Quay is its whole width plus the rough band's start off the coast, so even the closest placement is a real boat trip, just not a corner one.
- Closer than the rough band: the proxy could also report `OCEAN_SWELL` as `OCEAN_ROUGH` from `GetTile`, which lets a piece sit in the swell band (still `min_dist_from_land` off any land). Untested: `ReserveAndPlaceLayout` and the layout masks read tiles through the same proxy, so the lie has to stay inside the `findLayoutPositions` scan.
- Should the pieces keep apart (each on a different stretch of coast) or cluster as a hot spot? The Giant Whirlpool swallows boats, so it shouldn't sit on the route to Moon Quay or Pearl.
- Should Frostjaw also avoid the Giant Whirlpool and the other islands? `CheckForBadThingsInOceanArena` only looks for entities near the point, not islands.
- One server option per piece, plus D, per the "every feature has a server option" rule.

## Hiding the mod from the server browser

Removed before the first upload (2026-12-13). With it on, a client joining a local server crashed: `forest_network` deserialization errors, then `uiclock.lua:257` (invalid number of time segs), seen once on Dec 13 and twice on Dec 10. Suspected cause, not confirmed by an A/B join: the master names server mods from the enabled list (which the wrapper edits), the client from `TheNet:GetServerModNames()`, and every networked entity carries one `net_smallbytearray` per server mod, so a missing mod would shift decoding. The mod is now an ordinary visible Workshop mod. The `modmain.lua` of that time was removed with the option; the one it has now only does the Scion fight wormholes ("Scion fight" below). What follows is the record of how the option worked.

The engine builds the lobby listing's `mods_info` by calling the global `GetEnabledModsModInfoDetails()` (`scripts/mods.lua`) from C++, after `modmain.lua` has run. `modmain.lua` wraps it and drops its own entry when `hide_from_server_list` is on.

Tested on a local dedicated server, build 765779, with a second mod as a control, by logging the body the server POSTs to `lobby-v2.klei.com/lobby/write`:

- Option on: `mods_info` lists only the control mod, and the mod's folder name and title appear nowhere in the body.
- Option off: `mods_info` lists both.

Not hidden: the server log, and Klei's metrics event (`dst.metrics.klei.com`), which lists every loaded mod folder. Players see neither. Not checked: the in-game player list's mod line (`TheNet:GetServerModsDescription()`), which the client reads from the server; it most likely comes from the same listing. Also not checked: a server where this is the only mod probably still flags itself as modded (`AreServerModsEnabled()` isn't wrapped) with an empty mod list.

## Loops with landmarks inside

Idea: allow the `loop` setting, and when the mainland encloses water, put a landmark in it. Big hole: Moon Quay or Pearl's island. Small hole: Waterlogged, a salt pond or Frostjaw's arena.

### What `loop` does

`loop = "always"` doesn't build a ring. In `Story:GenerateNodesForRegion` (`map/storygen.lua`), when the region's entrance task and final task differ, `SeperateStoryByBlanks` adds one blank node and links it to both. The C++ layout then decides where that blank cell lands. In 19 medium worlds with `loop = "always"` (build 765779, no other mods), none had a whole-map ring.

### Measured holes

Method: a prototype `modworldgenmain.lua` ([prototypes/hole-placement](prototypes/hole-placement), with the map renderer) on a local dedicated server. It wraps `Ocean_PlaceSetPieces`. At the prefill call (`populating_tile` is `IMPASSABLE`, before the void becomes ocean), every void tile that a flood fill from the map border can't reach is part of a hole. For each hole it logs the tile count and the largest square of hole tiles. That square is what limits placement, because `findLayoutPositions` needs a full square of the layout side plus `2 × min_dist_from_land`.

Largest square per hole of 20 tiles or more, across all 19 worlds (the final attempts also had 158 smaller pockets, squares 1 to 3):

| Square side (tiles) | Holes |
|---|---|
| 2 to 5 | 37 |
| 6 to 9 | 17 |
| 10 to 11 | 4 |
| 13 to 19 | 0 |
| 20 or more | 2 (27 and 42) |

Worlds where at least one hole fits a piece (checked square in brackets):

- Moon Quay (46): 0 of 19. Small Moon Quay (37): 1 of 19.
- Pearl's island (20, its margin is 0): 2 of 19.
- Waterlogged4 or BrinePool1 (25 and 24, margin 5): 2 of 19.
- Frostjaw's arena (13; `CheckForBadThingsInOceanArena` needs a 13 by 13 square of ocean): 2 of 19.
- Any hole of 20 tiles or more: 17 of 19.

So a world usually has a few small enclosed lakes, 2 to 11 tiles wide, and about one world in ten has one big enough for Pearl. With vanilla margins, small lakes fit no vanilla setpiece and not the Frostjaw arena either.

The final map side also varied: 400, 411, 416 and 428 for `world_size = "medium"`. The 428 world gets the full Moon Quay, because the room's count functions compare `WorldSim:GetWorldSize()` with 425 after `ConvertToTileMap`.

### Placement test

Same prototype, at the prefill call, before vanilla places its own prefill pieces. It takes holes largest square first and places the first piece that fits, in this priority order: `MonkeyIsland`, `MonkeyIslandSmall`, `HermitcrabIsland`, `Waterlogged1` to `4`, `BrinePool2`, `3`, `1`. (So Pearl beats a Waterlogged forest that would also fit.) It calls the original `Ocean_PlaceSetPieces` with a proxy world whose `IsTileReserved` also reports tiles outside that hole as reserved, and it detects success by counting `ReserveTile` calls through the proxy. Pieces placed this way come out of vanilla's own lists: the prefill counts drop, and the `OceanRough` call no longer gets `HermitcrabIsland` or the Moon Quay. Each piece is moved, never added.

Result in the second batch of 9 worlds (the first 10 ran detection only, including the square-42 world): one hole qualified (square 27), and Pearl's island went into it, a lake next to the spawn point. The save had exactly one `hermithouse_construction1`. Moon Quay and the Giant Whirlpool stayed at their vanilla spots, and that generation needed no retry (no required-prefab panic). The other 8 worlds had only small holes and placed nothing. One of those 8 also placed Pearl (square 29) in an earlier attempt that vanilla then threw away for an unrelated required-prefab panic (`balatro_machine`, a land setpiece), so a lake world can still be lost to the vanilla retry. Only the Pearl branch has run; the Moon Quay, Waterlogged and salt pond branches are untested.

Learned on the way:

- `modworldgenmain.lua` also runs in the main sim, where `Ocean_PlaceSetPieces` doesn't exist. Strict mode errors on the bare global, and `rawget` isn't in the mod environment, so look it up with `GLOBAL.rawget(GLOBAL, "Ocean_PlaceSetPieces")` and return early when it's `nil`.
- `io.open` is sandboxed in world gen (`invalid filepath` for an absolute path), so debug output has to go through `print`.

Open:

- Small lakes need something smaller than a vanilla setpiece: loose `saltstack`s, a smaller margin (the `ocean_gen_config.lua` comment warns that margins under the 4-tile square fill let the coastal fill stomp the piece), or a Frostjaw arena check smaller than 13 by 13.
- Frostjaw runs live, so its part means recomputing enclosed water on the live map and preferring those points. Not tested.
- Pearl's tasks need fishing and boats; a lake has only coastal tiles. Not checked in play.
- One world in ten is a thin result. Rerolling until a world has a big hole would cost about 25 seconds per try on a laptop for a medium world.

## Pieces in bays and channels

Closed holes are rare and small, but almost every world has bays and channels: water with land on several sides, often between two land masses. Players cross that water anyway. Vanilla never uses it for these pieces, because it only places them on rough ocean, which starts far from every coast.

Score: for each void tile at the prefill call, cast 16 rays up to 40 tiles and count the share that hit land (land blobs of 500 tiles or more, so small islands don't count). 1.0 means fully enclosed, about 0.5 means a deep bay or a channel, 0 means open sea. Then each piece takes the free square (layout side plus margin, 16 tiles off the border, 6 tiles from other pieces) with the highest mean score, in this order: Moon Quay, Pearl's island, Crab King, the Giant Whirlpool, then the vanilla counts of Waterlogged forests (3) and salt ponds (8): small ponds (side 14) alternating with forests, then the ponds of side 20 and 22. Rules on top:

- Moon Quay, Crab King and the Whirlpool must be in water connected to the open ocean (they're boat content). Pearl may sit in a lake.
- Moon Quay keeps 12 tiles of water on every side, so it can't be seen from any shore: `PLAYER_CAMERA_SEE_DISTANCE` is 40 units, 10 tiles (`constants.lua`, "the screen diagonal" at the maximum default zoom). Its docks can't close the gap: `MonkeyIsland_GenerateDocks` (`map/monkeyisland_worldgen.lua`) lays dock tiles only inside the layout's `monkeyisland_docksafearea`, the island's square minus a 1-tile border (34 tiles for the full island, 25 for the small one), and only on ocean tiles. The layout is the full island when the map side is 425 or more, as in vanilla.
- Pearl's island keeps 10 tiles of water on every side for Wagstaff's Celestial Scion arena. `components/wagpunk_arena_manager.lua` turfs 76 tile spots with `WAGSTAFF_FLOOR`, measured from the tile of the island's bee box (`TILESPOTS`, x from -10 to 3, z from -12 to 1, rotated with the island). The bee box sits about 5 tiles from the layout's edge, so the floor and the arena's collision wall reach 8 tiles past the 20-tile island on one side. 10 leaves 2 tiles of sea between the floor and any land. Vanilla gets away with margin 0 because Pearl always lands in open sea. The margin applies to all four sides because the island's rotation isn't known when its square is picked; a port that picks the rotation could use a one-sided margin and win back the deeper bays.
- Crab King gets 8 tiles of fight room on each side; without it, it always took a 10-tile inland pond. The Whirlpool's pull radius is 14 units, 3.5 tiles (`OCEANWHIRLBIGPORTAL_RADIUS`), inside its vanilla margin of 5.
- The Whirlpool keeps at least 30 tiles from Moon Quay and Pearl, since it swallows boats.
- Waterlogged forests and salt ponds go "in the way" first: on the crossing between the mainland and another big land mass (in the 8 worlds I listed, exactly one other land mass of 2,000 to 2,800 tiles; in the 3 I measured it sat 28 to 34 tiles off the mainland. Most likely Lunar Island, not confirmed from the topology). Crossing score: for the 8 opposite-direction ray pairs (up to 80 tiles), the share whose first land hits are two different land masses. A square counts as a crossing at a mean of 0.12 or more. The strait is narrower than a full Waterlogged forest with its margin, so the forest tries all its vanilla variants (sides 30, 25, 20, 15) and takes the one with the highest crossing score. Crossing pieces keep 10 tiles apart. When no crossing square is left, the piece falls back to the bay score.

Tested offline only ([prototypes/hole-placement/bays.py](prototypes/hole-placement/bays.py)) on the 19 saved prefill maps: it draws the proposed squares, it doesn't generate worlds. Every piece found a spot in all 19 worlds. Bay scores: Moon Quay 0.29 to 0.45 (the mouth of a bay: close, but 12 tiles out), Pearl 0.37 to 0.74, Crab King 0.57 to 0.89, the Whirlpool 0.64 to 0.98. On the crossings: 1 to 6 pieces per world (5 worlds had 1, 5 had 2, 6 had 3, 2 had 4, 1 had 6); 17 of the 57 Waterlogged forests and 30 of the 152 salt ponds. The rest went to coastal bays. Vanilla put most of those far offshore. I looked at the drawn maps for 8 of the 19.

Next: port the scorer to `modworldgenmain.lua`, place each piece through the proxy world with every tile outside its chosen square reported as reserved, and generate worlds to check required prefabs, Moon Quay's docks and Crab King's fight in a bay. Crab King normally comes from the `OceanSwell` room after the void becomes ocean; placing it at prefill is untested. Piece order decides which kind gets the strait: with the forests first, 34 forests and 11 ponds reached it; with small ponds first, about 18 and 32.

## Implementation: `modworldgenmain.lua`

The bay and crossing placement runs in the mod. It hooks three globals that `map/forest_map.lua` calls in order: `Ocean_PlaceSetPieces` (the prefill call, before the void becomes ocean), `Ocean_ConvertImpassibleToWater`, then `PopulateOcean`.

1. **Prefill call.** Score the pre-ocean tile grid: land blobs of 500 tiles or more, void reachable from the border, and for 8 directions the first big land blob along the ray (one sweep per direction). Bay score: share of directions with land within 40 tiles. Crossing score: share of the 4 opposite pairs whose first hits are different land masses, rays up to 80 tiles. Plan a square for every piece (summed-area tables). Place the prefill pieces (Waterlogged forests, salt ponds) now, with the original `Ocean_PlaceSetPieces`, through a world proxy that reports every tile outside the planned square as reserved, and a layout loader that sets the layout's own `min_dist_from_land` to 0 (the planned square already carries the margin). Reserve the squares of the room pieces. Join forests side by side with waterlog turf. Hand vanilla the prefill counts minus what was placed; each count is read once.
2. **After the ocean conversion.** Its ground fill writes `OCEAN_COASTAL` on an 8-tile lattice up to 25 tiles from every shore, over any non-land tile, so it punches holes in waterlog and brine turf. The mod saves that turf at the prefill call and writes it back here.
3. **`PopulateOcean`.** Moon Quay, Pearl's island, Crab King and the Whirlpool come from the ocean rooms. The mod reads each room's count for them once, places one of each planned piece into its square first, on ocean no room has populated yet, then runs vanilla with a copy of the room list that has those taken out. If a piece can't go into its square, vanilla's own placement runs right there, while the ocean is still empty. Afterwards the mod removes props the room passes dropped on those pieces (kelp, driftwood, sea stacks; their random spawns skip reservations): only entities added after the piece, standing on a tile its layout reserved. Vanilla set pieces can't use reserved tiles, so their entities stay, even when they sit right next to a piece. A world whose rooms don't list a piece, such as the classic task set, gets none, as in vanilla. Nothing is reserved in WorldSim for a room piece before its room is read (WorldSim can't undo a reservation); the vanilla remainder of the prefill call is kept out of those squares through a proxy instead.

4. **Ocean extras** (option `ocean_extras`), at the end of `PopulateOcean`. A chessboard distance map from land, the void ring at the map's border, ship graveyard, waterlog and brine tiles, every tile a set piece reserved (the hook records reservations from vanilla's and the mod's set-piece placements, so random props' reservations can be told apart and ignored inside the extra's square), and big landmarks (`monkeyqueen`, `hermithouse_construction1`, `crabking_spawner`, `oceanwhirlbigportal`, `watertree_pillar`, `saltstack`, `sunkenchest`, `boat`; scattered kelp and barnacles don't count). Farthest-point picks, at least 18 tiles from all of those and 40 from each other, up to 10, each a random vanilla piece: `OceanMonument` (sunken chest), `AbandonedBoat1`/`2` (wreck, treasure chest), `BrinePool1`/`3`, or Klei's unused `waterplant1`/`waterplant2` layouts (barnacles; registered by the mod as `GWGT_Waterplant1`/`2`). Random props on the chosen square are removed after the extra places: only the prefabs vanilla's ocean rooms scatter (`distributeprefabs` in `map/rooms/forest/terrain_ocean.lua`), and spawners among them only when more than 3 of that prefab exist; other mods' markers stay. Counting the border void matters: without it the emptiest spots are always the map's corners. Test worlds got 10 each, spread through the open sea between the coast and the edge. Later: up to 14 extras plus the small forests, 36 tiles apart; the first picks go to `minor_waterlogged` small forests (`Waterlogged3` weight 2, `Waterlogged4` 1, `Waterlogged2` 1). 8 worlds across all four test clusters: 3 minor forests each, 7 to 17 extras in total, Great Tree trunks = 9 + the minor forests' trunks, Waterlogged areas = 1 + minor forests. Then: all picks are drawn up front and placed biggest first (small forests, then by layout side), and each small forest after the first takes the empty tile farthest (chessboard) from the ones placed. 8 worlds: smallest gap between two small forests 182 to 333 tiles (37 to 274 before); one world filled up after 8 pieces (3 forests, 5 salt ponds). Water under the extras: every layout paints its own ground (`static_layout.lua` GROUND_TYPES: monument and wreck squares swell and rough, barnacles some swell, forests a coastal ring around waterlog), and extras go in after the blend, so wrecks showed as swell squares in rough water (70 to 80% swell inside, 67 to 78% rough around) and small forests as a hard coastal ring in deep water. Now the plain water the layout painted is put back, and the water within ~5 tiles of the new waterlog or brine turf is made shallower (never deeper) by distance plus smooth value noise (coastal up to 2, swell up to 3.5, noise +-1.5 over 4-tile cells). Measured around vanilla's blended prefill forests: coastal 87% one tile out, then mixed swell/coastal/rough, background from about 6. After: wrecks and monuments match the water around them; around small forests coastal 95% at 1, 55% at 2, then mostly swell to 4, background from 5.

Waterlogged forests stay `Waterlogged1`, the vanilla prefill layout with 3 Great Tree Trunks each; `Waterlogged2` to `4` have fewer.

Vanilla quirks it has to work around:

- `findLayoutPositions` skips `size + 1` tiles past a square whose right-hand corners fail. With a single legal position the scan can jump over it, so each piece gets 2 tiles of slack around its square, and the plan adds them to the margin.
- The same scan walks x modulo the usable width. A jump across the wrap lands at the left edge plus the overflow, so a square must start at least its own width plus the slack right of the left edge (x 16). y steps one row at a time.
- Whirlpool near Lunar Island (option `whirlpool_lunar`): the analysis adds a chessboard distance map from Meteor and Pebble Beach tiles, which at the prefill call only Lunar Island has (2,800 to 4,200 tiles in test worlds). The Whirlpool first searches squares containing a tile at most 9 steps from that land (at most 8 tiles of water between them), scored by the bay score, with its usual rules (open sea, 30 tiles from Moon Quay and Pearl). A first try required the whole square within 24 tiles, 4-connected: no world passed it. A second rule (every tile within side + 8) let a square sit 11 steps off; the rule now checks the nearest tile directly. Lunar placements keep the bay's 6-tile gap to later pieces.
- Giant forest replan: the first forest takes the best bay, and in 5 of 21 test worlds that bay had no room next to it, so the second forest started apart and the world ended with two forests. When any later forest isn't placed as "giant" or finds no square, the plan reruns with the first forest kept out of its square (up to 4 times) and keeps a plan with fewer forests apart and no more failed pieces. The next 8 worlds: all one forest, 4 of them through a replan. The planner stays greedy: in a synthetic channel with room for exactly three forests, both seeds it tries can rule out the only arrangement that fits, and a forest is left to vanilla. No generated world (16 since the replan) split; `test/check.py` fails any world where the forests aren't one area while the option is on (it reads the options line the mod logs).
- Kelp in the giant forest: after the rooms run, waterlog tiles (joining turf or a forest's own, wherever it's empty) with every plant at least 4 tiles from any `oceantree` and from land, and 8 from a `watertree_pillar` (canopy radius 28 units), get patches of 3 to 5 `bullkelp_plant` (farthest-point, 8 apart, unreserved tiles only, so never inside a forest layout). 60 to 90 plants in 17 to 28 patches per test world.
- `ReserveAndPlaceLayout` writes tiles at `position + column`, one tile past the square `PlaceOceanLayout` reserves. The plan adds 1 more tile to every margin, and forests joining the giant one keep 3 tiles between cores.
- The Waterlogged layouts ring their turf with coastal tiles of their own, so the forest bridge also repaints those inside each forest's square. Outside the squares it stays 4 tiles off land.
- The turf restore also undoes the blend's erosion at the outer edge of waterlog and brine turf, not only the ground-fill holes, so those edges keep the layout's shape. Cosmetic.
- `modworldgenmain.lua` also runs in the main sim, where `Ocean_PlaceSetPieces` doesn't exist; the file returns early there. The mod environment has no `next` or `rawget`; use `GLOBAL`.

Analysis and placement take 4 to 7 seconds per generation attempt on a laptop (x86, native).

### Test results

Local dedicated server, build 765779, `world_size = "medium"`, `loop = "never"`, [test/](test) scripts; at the time `check.py` asserted one each of `monkeyqueen`, `hermithouse_construction1`, `oceanwhirlbigportal` and `crabking_spawner`, 9 `watertree_pillar`, and docks 12 tiles or more from land.

- 9 worlds after the round-2 fixes (3 with Uncompromising Mode): all pass. Docks 15 to 18 tiles from land that existed before placement, Moon Quay's queen 25 to 31, Pearl's house 19 to 23, Crab King 15 to 18. The three forests formed one waterlog area of 2,500 to 3,170 tiles in 8; in 1 the third stood apart.
- Every room piece forced to fail its planned square: vanilla's fallback placed all four and the world generated on the first attempt.
- Classic task set: none of the four room pieces, as in vanilla.
- Retries (`PANIC: missing required prefab`) all named land pieces: vanilla `junk_pile_big`, `sculpture_bishop`, `statueglommer`, `balatro_machine`, `charlie_stage_post`, `terrariumchest`, and with Uncompromising Mode its `riceplantspawnerlarge` (layout `ricepatchlarge1` in its `densericepatch` room) and `wixie_clock` (land puzzle rooms). Vanilla runs without this mod fail on the same vanilla ones; `forest_map` populates all land (`PopulateVoronoi`) before any ocean step this mod hooks.

Not tested yet: a generated world played in game (Moon Quay's docks walkable, pirates, Crab King's fight in a bay, Pearl's Scion arena), ARM under box64 timing, and the caves shard (it has no ocean; the hooks do nothing there).

## Shallows around the islands: `modworldgenmain.lua`

Option `island_shallows`, on by default, needs `ocean_pieces`. Read from build 768999.

### What the game does

- Order in `map/forest_map.lua`: the prefill pieces go onto the void (:887), `Ocean_ConvertImpassibleToWater` turns the void into water (:895), `PopulateOcean` runs the ocean rooms (:896), `MonkeyIsland_GenerateDocks` lays the docks (:897), the bunch spawners run (:932).
- The conversion (`map/ocean_gen.lua:186`, numbers from `map/ocean_gen_config.lua`) runs these steps:
  - Square fill (:210). Every tile that isn't land, lies within 4 tiles of land (`shallowRadius`) and has void or water 4 tiles away becomes coastal.
  - Ground fill (:193). From each land tile, coastal tiles on a lattice 8 tiles apart, 4 deep (`fillOffset`, `fillDepth`): lines 1, 9, 17 and 25 tiles off the coast.
  - Noise (:224). The void left over becomes swell where the noise passes 0.55, rough elsewhere, hazardous in the ship graveyard.
  - Blend (:264). `WorldSim:GenerateBlendedMap(15, 3.0, data.ellevels, 1.0)` blurs a height picture of the tiles: coastal 0.9, swell 0.4, rough and hazardous 0, anything not listed (land, waterlog, brine) 1.0. A water tile becomes coastal above 0.45, swell above 0.05, rough or hazardous below. Waterlog and brine stay.
  - Shoreline (:412) and the void ring at the border (:324), which also writes 2 rough tiles inside the ring, up to 16 tiles from the map's edge.
- The square fill and the blend are why natural coasts grade. Over 12 test worlds, by tiles from land the game shaded itself: coastal 100% at 1 to 5, 80% at 6 to 10, 44% at 11 to 15, 18% at 16 to 20, 2% at 21 to 30 (swell 49%, rough 49% there).
- Room pieces come later. `PopulateWaterType` (:708) places a room's `countstaticlayouts` (:726) and then scatters its props, room by room. Nothing shades the water again, so Moon Quay, Pearl's island, Crab King and the Whirlpool keep the water their layouts draw, in vanilla too. Vanilla puts them in rough water at the map's edge, where a ring of shallows in deep water reads as an island far out. Next to the mainland the same ring cuts across the mainland's own shading.
- What the layouts draw (dumped from `map/static_layouts`): `hermitcrab_01` is 20 by 20, with 72 shore tiles and 140 coastal tiles around the land. `monkeyisland_01_small` is 27 by 27, a coastal disc around a 13-tile island. `crabking` is 10 by 10, a rounded square of swell. `oceanwhirlbigportal` is 10 by 10, hazardous.
- Moon Quay is always the small layout. `map/layouts.lua:100` builds one `monkey_island_add_data` table and hands it to both `StaticLayout.Get` calls (:1123, :1124), and `map/static_layout.lua:43` fills the table it is given (`local layout = additionalProps or {}`). Both names end up the same table, holding the layout read last. Measured: a world 453 tiles wide, the log says `MonkeyIsland`, the disc in the save is 27 tiles wide.

### What the water type changes in play

- What the rooms scatter (`map/rooms/forest/terrain_ocean.lua`). Shore: wobster den spawners. Coastal: kelp, driftwood, message bottles, otter dens. Swell: sea stacks, shoals, wrecks and monuments, Crab King. Rough: sea stacks, barnacle spawners, Pearl, Moon Quay, the Whirlpool. Hazardous: debris. The spawners' bunches (`map/bunches.lua`, run at `forest_map.lua:932`) check the tile type again.
- Fish: `prefabs/oceanfishdef.lua:1030` lists the schools by tile and season. `components/schoolspawner.lua:249` rolls gnarwails and sharks only on swell and rough.
- Depth: `tiledefs.lua` gives each water an `ocean_depth` (coastal, shore, waterlog and brine shallow, swell basic, rough deep, hazardous very deep). Anchors take 2, 6, 8 or 10 (`TUNING.ANCHOR_DEPTH_TIMES`, `tuning.lua:4616`, `components/anchor.lua:101`), and the winch uses the same depths. Frostjaw's arena prefers the deepest water (`components/sharkboimanager.lua:717`).
- Drowning: on shallow tiles (`tilegroups.lua:70`) a player pays a third of the penalty and drops fewer items (`components/drownable.lua:345`, :412).
- Waves, ambient sound and sea birds follow the tile (`components/wavemanager.lua:184`, `components/ambientsound.lua:77`, `components/birdspawner.lua:28`).
- Not tied to the water type: where a dock can be built (`components/map.lua:473`), Moon Quay's dock generator (`map/monkeyisland_worldgen.lua`, any ocean tile in the safe area), Crab King's ice, the pirate raids, message bottle treasure.

So shallower water around an island means kelp and driftwood instead of sea stacks there, short anchor times, coastal fish, no gnarwails or sharks from schools at the island's edge, and the mild drowning penalty.

### The rule

The mod runs the game's blend again with the islands in it.

1. Before the blend. `do_blend` is the only reader of `data.ellevels`, so the mod hands the conversion a stand-in config table whose `__index` copies the water around each planned island square the first time that field is read. At that moment the fills and the noise are done and the blur is not.
2. After the conversion the mod copies the same windows again. That is the game's result.
3. In `PopulateOcean`, after the mod has placed its room pieces and before any room scatters a prop, `shade_islands` writes the first copy back over the water around the islands (land stays), adds the coastal tiles the island's land would have started (ports of the square fill and the ground fill), calls the game's own `GenerateBlendedMap`, puts every tile back, and cuts the blurred levels with the game's two thresholds.
4. A tile only gets shallower than the game left it. The plain water the island's own layout drew is the exception: it follows the same rule as the rest, so the disc and the ring stop being a separate shape. Land, shore tiles, waterlog, brine, the tiles of Crab King and the Whirlpool (placed after the conversion too) and everything within 16 tiles of the map's border stay as they are.

The rooms then scatter onto the water as it ends up, the docks come after that, and the bunch spawners after those, as in the game. The rule draws no random number. It took 0.06 to 0.17 s a generation attempt on a medium world (4 measured).

With the windows restored to the first copy and no island added, the blend gives back the game's own result. A temporary self-check compared the two in 16 generation attempts, over 14,327 to 16,816 plain water tiles each: 0 tiles differed in 10 attempts, and 45 to 178 in 6. The differing tiles were rough where the blend says swell or coastal. Where the check logged their place (5 of the 6) all lay within 11 tiles of the map's edge, which is the rough ring the game writes beside the border void after the blend. That is why the rule keeps 16 tiles off the border.

If anything is missing (another mod replaced the conversion, the blend never read its levels, a window holds void) the mod logs it and leaves the water alone.

### Crab King's pool (2026-12-24)

His layout paints a 10 by 10 patch of swell with the corners cut, and a ring of sea stacks inside it. The game places him from the swell room, where the patch doesn't show. Next to land he sits in coastal water: in 10 of 12 test worlds the patch touched swell on one side already, in 2 it stood alone (seed 113 with swell 5 tiles off, seed 111 in a closed lagoon).

`soften_pool` runs with the same option, after the room pieces are placed and before the islands are shaded:

1. A tile is in the pool when its distance to his spawner plus the extras' value noise (1.5 tiles either way) is at most 5. Coastal tiles in the pool turn to swell. The layout's painted tiles outside it go back to the water that was there. So the middle 3.5 tiles are always his swell, and the edge wanders.
2. The nearest swell or rough tile outside the pool within 14 tiles of him that a straight line can reach gets a channel: coastal tiles within 2.5 tiles of the line to it (the same noise added) turn to swell, except within 2 tiles of land and on another set piece's tiles. A line is open when every tile under it is deeper water already or coastal water the channel may turn; a target behind land or another piece is passed over for the next nearest. If none is open the log says so.
3. The tiles of his square that are plain water again are handed to the island shading, which otherwise keeps off his whole square.

The fight never reads the water type: `prefabs/crabking.lua` only calls `IsOceanAtPoint`. It draws no random number.

Results on the server, option on: seed 113 put 9 tiles back, turned 6 to swell and dug 21 for the channel; seed 107 6, 0 and 4; seed 110 0, 4 and 0; seed 101 2, 8 and 0; seed 111 (the lagoon) 13, 0 and 0, so it stays a pond with a rounder edge. The islands' numbers in those five worlds are the same as before. Option off, seeds 107 and 113: the saves equal the earlier ones but for the session id.

### Dropped

- Placing the two islands at the prefill call, so the game shades them itself. The rooms' counts are only handed over in `PopulateOcean`, a room piece placed early can't fall back to vanilla's placement, and the layout's coastal disc would still stand as a clean ring.
- A rule by distance and noise, as the ocean extras use around their turf. It draws rings and knows nothing of the mainland's shallows or the sea's swell patches.
- A proxy around WorldSim for the whole conversion to catch the blend call: about 10 million extra Lua calls a world.
- A Gaussian blur in Lua. The game's own call does the job once the tiles are put back for a moment.
- Shading the Whirlpool, or turning Crab King's pool coastal. Their layouts draw hazardous water and swell on purpose (the Whirlpool is a hole, Crab King is a boss of the open sea).

### Test results

Local dedicated server, build 768999, medium world, `loop = "never"`, defaults. A helper mod ([test/seedmod](test/seedmod)) sets `SEED` before `worldgen_main.lua` reads it, so one seed gives one world: seed 101 twice with the code before this change gave saves with the same tiles and the same 13,498 entities.

- Option off against the code before this change, seeds 101 to 108: the 8 pairs of save files are the same but for the session id (and the mod folder's name), two of them through 2 and 3 generation attempts. The same holds for one world with the option on and `ocean_pieces` off, where the option does nothing.
- Option on against off, seeds 101 to 113, 12 worlds each. Water by tiles from the island's own ground, off then on:

  | | 1 to 5 | 6 to 10 | 11 to 15 | 16 to 20 |
  |---|---|---|---|---|
  | Moon Quay, coastal (docks counted with it) | 93% → 100% | 38% → 77% | 18% → 58% | 34% → 53% |
  | Moon Quay, rough or hazardous | 3% → 0% | 20% → 0% | 21% → 0% | 18% → 4% |
  | Pearl, coastal | 61% → 100% | 26% → 86% | 43% → 74% | 51% → 64% |
  | Pearl, rough or hazardous | 10% → 0% | 20% → 0% | 16% → 0% | 14% → 7% |

  The rest is swell. Crab King's rings did not change (coastal 18% and 17% at 1 to 5, 69% and 66% at 6 to 10). Rough water within 4 tiles of an island's ground: 0 to 66 tiles a world off, 0 in all 12 on.
- Shape, over 72 rays from each island's middle, by where the shallows end past the island's ground (median, then the middle 8 rays in 10): Moon Quay 8 tiles (7 to 10) off, 10 (7 to 22) on. Pearl 4 (3 to 6) off, 11 (7 to 28) on. Rays whose shallows run into other land without a break, a world: Moon Quay 4 of 72 off and 26 on, Pearl 8 and 41.
- A world changes 1,758 to 2,908 tiles around the two islands, and redraws 0 to 81 of the islands' own water tiles.
- The 9 seeds whose first attempt succeeded both ways are the same world up to the shading. In each: one `monkeyqueen`, `hermithouse_construction1`, `crabking_spawner` and `oceanwhirlbigportal`, at the same spot as with the option off, with the islands' own things (16 kinds checked); the only tiles that differ are water to another water (2,521 to 5,598) and dock against water; all four pieces reachable by sea from the open ocean; the water between each piece and other land the same (Moon Quay 17 to 24 tiles, Pearl 15 to 17, Crab King 14 to 15, Whirlpool 11 to 12).
- What follows the shading draws from the same random stream on other water, so it comes out as another draw: the rooms' props, the docks with their huts, flags and cannons (66 to 132 dock tiles on, 70 to 125 off), the ocean extras. Means over the 9 worlds, off then on: coastal tiles 30,986 → 32,607, swell 35,602 → 34,815, rough 31,928 → 31,137; kelp 295 → 302, driftwood 96 → 98, otter dens 31 → 32, wobster dens 21 → 21, sea stacks 1,067 → 1,045, barnacles 112 → 107, shoals 7.9 → 7.1.
- Props on water they don't belong on: no kelp, otter den, wobster den, bottle, shoal or spawner in any world. Driftwood 2.3 a world both ways. 2 sea stacks on coastal water in 9 worlds with the option on, both beside a salt pond the extras added, 38 and 167 tiles from the nearest island.
- The 3 seeds that needed a retry (104, 105, 112) are other worlds with the option on, because the retry starts from another random state. They count in the ring table and not in the pairs.
- `test/check.py` now measures the water around each island the mod placed, and fails a world with the option on that has rough water within 4 tiles of an island's ground or no `island shallows:` log line. All 24 worlds pass, with no Lua error.
- Uncompromising Mode (2039181790, a copy of the live server's test cluster, seeds 201 and 202, option on): 2 attempts each (vanilla's `junk_pile_big` and `sculpture_bishop`), no Lua error, `check.py` passes, coastal 100% at 1 to 5 tiles around both islands and 69% to 100% at 6 to 10. That mod's ocean things all come from the rooms, so after the shading: `siren_teaser_picker` 3 (1 on swell, 2 on rough) and `ums_biometable` 1 on coastal and 1 on swell in both worlds, the same as in 4 worlds made with that mod before this change. Its flotsam stood on swell, rough or hazardous water but for 6 pieces in the two worlds, all within 4 tiles of an ocean extra's trees or salt, 80 tiles or more from either island.

## Wormhole areas and goose nests: `land.lua`

The taskset places 8 `WormholeGrass` set pieces (a 2 by 2 layout holding one `wormhole_MARKER`) into random tasks. `Graph:SwapOutWormholeMarkers` (`map/network.lua`) links the markers two by two in list order. It runs from `Graph:GlobalPostPopulate`, at the very end of generation, after `PopulateOcean` and Moon Quay's docks, with the full entity table (`prefab` to a list of `{x, z}` in world units; tile = `floor(x / 4 + width / 2 + 0.5)`). `land.lua` wraps that function: it rewrites `entities["wormhole_MARKER"]` and the goose nest records, then calls the original. Each part is planned in full under `pcall` before anything changes; a part that fails leaves the game's own entities as they were.

What 12 vanilla worlds showed (medium, measured with `tools/worldeval` on the `world-eval` branch):

- Two or more wormhole ends leading to different places within 40 walking tiles of each other: none in 5 worlds, one such place in 6, two in 1.
- 4 worlds had 0 or 1 areas good for a base (safe, with destinations in reach).
- The same worlds with the four linked areas simulated (medians, vanilla then areas): land good for a base 14% then 32%; mean trip from the best base 40 then 31 tiles; farthest landmark from the spawn portal 204 then 113 tiles.

Rules and where the numbers come from:

- Walking distance: 8-connected land tiles of the mainland (the biggest land mass; the spawn portal must stand within 6 tiles of it, or the game's wormholes are kept), 1 per straight step, 1.5 per diagonal.
- A wormhole jump costs 15 sanity, so three wormholes of one area must lead to three different areas to be worth it; hence every pair of areas linked (6 pairs, 12 wormholes).
- A meteor shower reaches 67 units, 16.75 tiles, from its `meteorspawner`: `components/meteorshower.lua` adds up to 7 units to `METEOR_SHOWER_SPAWN_RADIUS` (60). The pass works on tiles, so it keeps 18 tiles from the spawner's tile. A tallbird defends 12 units around its nest (`TALLBIRD_DEFEND_DIST`), so wormholes keep 5 tiles from one.
- A MacTusk hunting party wanders 40 units (10 tiles) from its camp and goes after a player within 40 units of it (`brains/walrusbrain.lua`: `MAX_WANDER_DIST`, `MAX_PLAYER_STALK_DISTANCE`), so a wormhole keeps 20 tiles from a camp, in a straight line. Before this rule a generated world had a wormhole 8 tiles from a camp.
- `map/network` is loaded only when generation starts, after the mods, so `land.lua` requires it before reading `Graph`.
- The caves shard uses the same function with `wormholeprefab = "tentacle_pillar"`; `land.lua` only acts when it is `"wormhole"`.
- The plan uses its own random stream (seeded from the world's `SEED`) and never calls the game's `math.random`. The rest of generation can still differ from a world without the option: `forest_map.lua` later shuffles the entity lists of prefabs whose world setting is below the default, and the pass has removed trees, grass and the like from the spots it used.
- Roads and trails are lines drawn over the turf (`WorldSim:DrawRoads`), not a turf: none of the 102 to 142 road points of three saves stood on `ROAD` turf. The game reads them back with `WorldSim:GetRoad(index, join_islands)` (road count, weight, x and y of the points in tiles) when it saves the map, and saves only roads of at least 3 to 5 points. `land.lua` reads the same lists, skips roads of fewer than 3 points, and keeps 2 tiles on each side of the straight line between two points (10 to 15 tiles apart on average, up to 20; the drawn road curves between them, and which curve the game draws wasn't checked). In game it read 132 to 160 points where the saves of the same worlds hold about 100: roads of 3 or 4 points can still be dropped at saving. If the read fails, the pass logs an error and places without regard to roads. Before this rule, a generated world had wormholes 0.1 and 0.6 tiles from a road; after it, the nearest in two worlds were 2.7 and 4.6.
- At the hook, prefabs changed by world settings aren't resolved yet (`GlobalPostPopulate` resolves them after linking the wormholes): extra chess pieces are still `worldgen_chesspieces`, which the danger list names.
- Goose nests: one `MooseNest` set piece (a nest with a pond 5 units from it, and berry bushes) in each of 6 to 8 tasks; 6 of the first 12 worlds also had the optional `MooseBreedingTask`, whose room `MooseGooseBreedingGrounds` holds 4 `moose_nesting_ground` together (11 or 12 nests in total). The set pieces alone often end up close: on the first 12 saves the 40-tile rule moves 0 to 4 nests that have a pond, besides the breeding ground's. A pond within 6 units marks a set-piece nest; of two nests it is the one that stays. A first version moved only the breeding ground's nests and left the set pieces, which kept pairs of nests at one end of the map and none at others (owner's note, 2026-12-21).
- What counts as a reason to go somewhere, for the nests: a landmark, a MacTusk camp, another nest. The owner's call (2026-12-21): an end of the map with the Oasis or Dragonfly and no goose is fine. Wormholes and cave entrances don't count (they are ways to travel), but a moved nest keeps 15 tiles from a wormhole. When no nest is crowded nothing moved, and 3 of the first 12 worlds kept goose ground 80 or more walking tiles from every landmark, camp and nest; so up to two more nests, the ones with a landmark, camp or nest closest by (within 35 tiles), move to such land when it is more than 70 walking tiles from everything. With that the emptiest goose ground of the 12 worlds went from 59 to 114 walking tiles (as the game placed the nests) to 46 to 88; the 88 is a strip of forest in a savanna, where nests don't go.
- A moved nest's biome must be at least a tenth goose ground (grass, forest, deciduous). Measured share per biome on the 12 worlds: Badlands, Squeltch and Mole Colony Rocks 0%; Lightning Bluff (the Oasis desert) 2 to 5%; Great Plains 6 to 32%; The hunters 18 to 28%; Kill the spiders 29 to 39%; Dig that rock 58 to 73%; every forest and grassland 65% or more. Without it a nest could land on the grass around the Oasis lake.
- `components/moosespawner.lua` puts a goose on `ceil(nests * MOOSE_DENSITY)` nests each spring, and `MOOSE_DENSITY` is 0.5: half of the nests are visited in a given year.
- Rare island wormhole spots: a tile of the island's own turf with nothing on it and the island on all four sides, with the fewest things around it; nothing is cleared there. Moon Quay: `MONKEY_GROUND` only. Pearl: the land mass of her house, 5 tiles or more from it. Lunar Island: the biggest land mass off the mainland with Meteor or Pebble Beach turf, 8 tiles from dangers.
- The island wormhole and what the game builds later. Two of the three islands get built on late in a world, on spots fixed in the game's scripts. On some of them the game first clears the spot (`ClearSpotForRequiredPrefabAtXZ`, `componentutil.lua`, which calls `DestroyEntity` in `physics.lua` with no fallback): trees, rocks, plants and creatures go, but a wormhole can't be worked, picked or killed, so it stays and the new thing is put on top of it.
  - Pearl's island, the Scion's arena (`components/wagpunk_arena_manager.lua`, `ARENA_ENTITIES`; the wall is `WAGPUNK_ARENA_COLLISION_DATA` in `componentutil.lua`): the Scion at the arena's centre (radius 3.5, an obstacle), the lever and Wagstaff's workstation, six drone spots, four junk piles and twenty fence pieces (these two are skipped when anything stands on their spot, so a wormhole would leave a hole in the set piece), and the wall.
  - Moon Quay, Pearl's new home (`components/hermitcrab_relocation_manager.lua`, `PEARLSETPIECE_MONKEYISLAND`): her house (radius 3), bee box and six drying racks (1.5), and the mark her lure plants grow at. Her fishing marks are out in the water and the island's centre mark is invisible; both are left out.
  - Both tables are counted from the centre of a tile (Pearl's bee box, Moon Quay's portal) and turned one of eight ways, which the game reads from the angle between two things of the set piece (`hermitcrab_marker` to the bee box, the queen to the portal). `land.lua` holds a copy of the spots, turns them the same way, and leaves out every tile whose centre is within 6 units (a tile and a half) of the edge of any of them; the wall counts as the line through its posts. So an island wormhole on Pearl's island is clearly inside the arena or clearly outside, never under the wall.
  - The floor the players lay (`TILESPOTS`) goes on water (`wagpunk_floor_kit` deploys like a dock), and the wormhole has land on four sides, so those spots need nothing.
  - Measured on 32 saved worlds with the island wormhole forced. With the rule switched off, the wormhole stood within 6 units of Pearl's future home in 87 of 120 Moon Quay runs (nearest 1 unit; the emptiest ground on Moon Quay is where the game puts her), and on Pearl's island it was 6 or 8 units from the nearest arena thing, the wall, in all 122 runs. With the rule: 7.4 units or more on Moon Quay, 8.2 on Pearl's island, and no island ran out of room. The rule takes 88 land tiles on Pearl's island and 39 to 46 on Moon Quay.

### Where the three ends of an area go

First version: each end a random spot of its distance band. Measured on the first 12 saves, 3 seeds each (144 areas), biome taken as the task of the room under the end:

| | first version | now |
|---|---|---|
| areas with their ends in three biomes | 9 | 96 |
| in two | 95 | 45 |
| in one | 40 | 3 |
| pairs of ends of one area in the same biome | 215 | 54 |
| of those, nearer than 25 tiles to each other | 88 | 7 |
| ends within 3 tiles of water | 31% | 4% |
| ends within 5 tiles of water | 55% | 7% |

The land itself: half of all mainland tiles lie within 5 tiles of water and 30% within 3 (median 6), so random spots are coastal as often as not. Turf doesn't tell biomes apart: the Oasis desert is `DESERT_DIRT` and `DIRT` in patches, and the Pig King's task has deciduous and grass rooms. The biome is the task: every room is a graph node named `task:number:room`, and `WorldSim:GetPointsForSite(id)` gives a room's tiles (the game populates rooms with it). In game the rooms list about 75% of the mainland tiles (set pieces took the rest); the others take their neighbours' biome. Now the nearest end is chosen first and the two farther ones each look for, in this order: another biome on turf of another colour, 6 tiles inland; the same 3 inland; another biome 6 inland; another biome 3 inland; the same biome 6 inland and 30 tiles from the area's other ends in it; the same 3 inland and 30 apart; the same 3 inland; anything. Each is tried in the band, then in the band widened by 8 and by 16 tiles, before the next.

Review of 2026-12-21 (two reviewers and the owner's answers): two areas could run into one place (a generated world had ends of two areas 23 tiles apart beside the Pig King), an end stood 8 tiles from a MacTusk camp, and "three biomes" by task was often two colours on the map. Since then an end also keeps 45 tiles, or 30, from the ends of the other areas when a spot of the wanted kind allows it: the four "another biome" kinds are tried at 45, at 30 and with no such distance, and only then the "same biome" kinds, at 45, at 30 and without. Another biome comes before the distance because the owner's complaint about one-biome areas was the firmer one. Same 12 saves, 3 seeds each:

| | before | now |
|---|---|---|
| areas with their ends in three biomes (by task) | 96 | 96 |
| areas with their ends on three colours of turf | 62 | 77 |
| on one colour | 8 | 5 |
| ends (of 432) nearer than 30 tiles to an end of another area | 56 | 34 |
| nearer than 45 | 105 | 56 |
| layouts (of 36) with any under 30 | 19 | 11 |
| ends within 20 tiles of a MacTusk camp | 18 | 0 |
| ends within 3 tiles of water | 6% | 9% |

Tried and dropped: centres 110 or 90 walking tiles apart instead of 70. It lengthened the shortest pair (median 105 to 127 tiles) but cut the three-biome areas from 96 to 80 (89 at 90 tiles) for little gain in distance between areas (34 ends under 30 tiles to 30). Putting the distance between areas before another biome gave 26 ends under 30 and 75 three-biome areas. The Moon Stone often stands near a MacTusk camp, so its nearest wormhole moved out (median 32 to 40 tiles); the Pig King, the Oasis and Dragonfly kept theirs (medians 14, 17 and 23 tiles).

### Test results

- `test/land_offline.lua` on 23 saved worlds (one of them an Uncompromising Mode world, one a small world), five option sets each (defaults; island wormhole forced, two seeds; island and nests off; wormhole areas off): 115 runs pass (135 on 27 saves after the biome and nest changes of 2026-12-21, 155 on 31 after the review of the same day). It checks 6 pairs; every two areas linked exactly once; every end with land on four sides and off the docks; ends 14 tiles apart (the island end excepted), 1.5 tiles from every saved road line, more than 67 units from every meteor spawner and 16 from every tallbird nest; the two ends of a pair 30 apart; nothing sharing a wormhole's tile; the island wormhole present when forced and absent when off; when the game's wormholes are kept, the same markers with the same coordinates in the same order; nests on land, a moved nest at least 20 tiles from every other nest and every MacTusk camp, no nest that stayed within 40 tiles of a camp or of another that stayed (unless the pass said it had no room), off the roads, off wormholes, out of meteor reach, and on grass, forest or deciduous turf; no error line in the log. On the first 12 worlds 0 to 8 nests move, and afterwards no nest that stayed has another nest or a camp within 40 tiles. One of the first 12 worlds needed a second choice of areas (no room for three ends around the first); none fell back to the game's wormholes. Since the review of 2026-12-21 it also checks every mainland end more than 20 tiles from every MacTusk camp, a moved nest 15 tiles from every wormhole, and a moved nest's biome at least 7% goose ground (the pass asks for 10%, counted over the mainland only). Since 2026-12-22 it also checks every wormhole at least 6 units from everything the game builds on the islands later, and that the tiles the pass kept free (it lists them when `debug_map` is on) are the ones around those spots and no others. The spots are not `land.lua`'s copy: the test runs the game's `wagpunk_arena_manager.lua` and `hermitcrab_relocation_manager.lua` against stand-ins and lets them turn their own tables, and reads the wall from `componentutil.lua`. 192 runs pass on 32 saves (defaults; the island forced with three seeds, one for each island; island and nests off; areas off), 97 of them with an island wormhole, and the saves hold all eight ways each of the two set pieces can be turned.
- The checks were tried against planted faults, and each fails the run: an error in the wormhole plan, in the nest plan and in the road read; two pairs' ends swapped (areas linked twice); a kept marker's coordinates changed; the road rule removed (15 of 18 saves); the meteor reach back at 15 tiles (3 of 63 runs); the MacTusk distance off (36 of 93 runs); the nest-to-wormhole distance off (7 of 93); the goose-ground share off (12 of 93); the island rule off (87 of 192 runs with the island forced, all on Moon Quay); and in the copy of the game's spots, Moon Quay turned one step wrong, a drone spot, a drying rack and a wall moved (8 of 8 runs each), two turns swapped (4 of 8, the worlds turned those ways). With no areas possible the game's markers come out untouched.
- 15 worlds generated on the local dedicated server (build 765779): medium and small with defaults and medium with the island wormhole forced; after the road rule two more medium with defaults and one with the island forced; after the round-2 fixes one more of each; after the round-3 nits one with defaults; after the biome and nest changes two with defaults and two with the island forced (16 biomes read in each); after the review of 2026-12-21 one with defaults and one with the island forced (2.9 s each; nearest MacTusk camp to an end 30 and 22 tiles, nearest end of another area 45 and 30). The pass ran on every generation attempt (1.6 to 2.9 s each, x86), the saves hold 12 wormholes in 6 pairs on free land tiles, the forced ones have an end on Lunar Island, on Moon Quay's own ground and on Pearl's island. No Lua error. Their retries (`PANIC: missing required prefab`) named `charlie_stage_post`, `statueglommer` and `junk_pile_big`, as vanilla's do. A world from before the road rule had wormholes 0.1 and 0.6 tiles from a saved road line; after it, the nearest in two worlds were 2.7 and 4.6.

Not tested yet: played in game (jumping through each pair, the Moon Quay and Pearl ends), a world generated on the server with Uncompromising Mode, ARM under box64 timing. The offline test prints each area's biomes and the nest counts but doesn't check the biome and inland preferences or the distance between areas (they are preferences), the two-tile clearance around an end, or that a nest fills empty land when one is there.

### Scion fight: the island wormhole shuts (`modmain.lua`)

Wagstaff's Celestial Scion fight is meant to hold its players in its arena, and a Pearl's island wormhole stands in that arena. What the scripts of build 765779 show (`scripts/`, paths below):

- **Where the arena is.** `components/wagpunk_arena_manager.lua` builds it where Pearl's island was, once Pearl has moved (states `SPARKARK`, `PEARLMAP`, `PEARLMOVE`, `TURF`, `CONSTRUCT`, `LEVER`, `BOSS`, `BOSSCOOLDOWN`, lines 83-92). Everything is measured from the tile of the island's `beebox_hermit` and turned with the layout (`ApplyRotationTransformation_Pearl`): the centre is `ARENA_CENTER_X/Z` = (-3.5, -5.5) tiles from it (lines 94-95), where `TURF` spawns `wagpunk_floor_marker` (line 1119). The marker gives `components/wagpunk_floor_helper.lua` the arena's place (`TryToSetMarker`). Its shape is three rectangles around the centre: 7 by 5 tiles, 5 by 7 and 6 by 6, half-widths (`SIZE_WIDE`, `SIZE_SKINNY`, `SIZE_SQUARE`, `IsXZWithThicknessInArena_Calculation`). So the arena reaches 28 units from its centre one way and 20 the other, 24 at the corners. The floor kit turns only ocean tiles inside it into `WAGSTAFF_FLOOR` (`prefabs/wagpunk_floor_kit.lua`, `CLIENT_CanDeployKit`); the island's land inside it stays land.
- **Where the island wormhole stands.** In the two generated worlds that put it on Pearl's island (`1797860375_W1_1`, `1797875787_W1_1`), the arena worked out from the save (bee box tile, angle from `hermitcrab_marker` to the bee box, the rotation above) has the wormhole 6.5 units inside its wall, 22 from the centre. The spots the manager clears for its own entities (`ClearSpotForRequiredPrefabAtXZ`: lever, workstation, robot, drone spots) were 13 or more units from it in both. Since 2026-12-22 the island wormhole keeps 6 units off all of them, and off the wall, by rule (the island wormhole notes under "Wormhole areas and goose nests").
- **When the fight is on.** The barrier is up exactly in state `BOSS`: `UpdateNetvars` sets `wagpunk_floor_helper.barrier_active` to `state == BOSS` and pushes `ms_wagpunk_barrier_isactive` (true or false) on the world each time that changes (lines 1472-1488); `SetState` calls it (line 838). `BOSS` begins when the lever is pulled (line 1155) and ends when the boss dies, a reset sends it back to `LEVER` (lines 1168-1209), or the robot turns off (`ms_wagboss_robot_turnoff`, line 1861; `SGwagboss_robot.lua` pushes it), which is where a fight with every player dead or gone ends (`ResetRobotBoss`, `doreset`, `WAGPUNK_ARENA_WAGBOSS_ROBOT_DESPAWN_GRACE_TIME` 5 minutes). `Map:IsWagPunkArenaBarrierUp`, `Map:IsPointInWagPunkArena`, `Map:IsXZWithThicknessInWagPunkArena` and `Map:GetWagPunkArenaCenterXZ` read the helper (`components/map.lua`, lines 1495-1555). The helper lives on `forest_network` only (`prefabs/forest_network.lua`), so caves never see the event.
- **After a load mid-fight.** The state is saved (`OnSave`, `data.state`); the barrier flag isn't. On load `OnLoad` sets the state, and `UpdateNetvars` waits a frame for the world's network, then raises the flag and pushes the event (the helper starts with it false). The floor marker also waits a frame before giving the arena its place (`prefabs/wagpunk_floor_kit.lua`, `UpdateNetvars` of the marker), and the manager's request comes first (`gamelogic.lua`: world data is loaded before the entities), so the event can come while the arena has no place yet. `modmain.lua` then looks again each frame, up to 30.
- **The game doesn't stop wormholes.** Crossing the barrier is checked by `IsTeleportingPermittedFromPointToPoint` (`componentutil.lua` line 1390: false when the barrier is up and the two points are on different sides) for blink staffs, Wortox, Wanda's pocket watches, town portals, vault orbs and more, but `ACTIONS.JUMPIN.fn` (`actions.lua` line 2982) asks only `teleporter:IsActive()`, and `Teleporter:Activate`/`Teleport` (`components/teleporter.lua`) check nothing about the arena. The manager notes the gap itself: "Known issue list: Wanda revive, Winona revive, Winona teleport, Meat Effigy" (line 1452), and moves players in and out of the fight's count each second instead (`OnUpdate`).
- **What a wormhole can do on its own.** `Teleporter:SetEnabled(false)` makes `IsActive()` false, which drops the `teleporter` tag (the `onavailable` setter). Without the tag no Jump In is offered (`componentactions.lua`, `teleporter`), `onnear` in `prefabs/wormhole.lua` doesn't open it, `ACTIONS.JUMPIN.fn` and `JUMPIN_MAP.fn` send the player back to idle, and `Activate` returns false before `onActivate` (the 15 sanity) runs, so a jump already in the air ends in `jumpout` at the wormhole (`SGwilson.lua`, `jumpin`). The other end must shut too: a jump checks only the wormhole jumped into, and `Teleport` puts the player at the target whatever its state. `SGwormhole.lua` has `idle`, `opening`, `open` and `closing`; `closing` plays the close animation and ends in `idle`. `enabled` isn't saved (`Teleporter:OnSave`), so a load starts with every wormhole open.
- **Winona.** With `winona_charlie_2`, a wormhole she has inspected lets her jump from the map (`JUMPIN_MAP`, `DoCharlieResidueMapAction` in `actions.lua`): the entrance must be active, but the exit is any entity tagged `wormhole` near the point she picked, enabled or not. So a shut wormhole also loses its `wormhole` tag. Nothing else reads that tag (it is set in `prefabs/wormhole.lua`). With no tagged exit near the point she jumps and lands at her own wormhole, for 15 sanity. What the map offers is decided earlier and by something else: `ACTIONS_MAP_REMAP[ACTIONS.ACTIVATE.code]` (`actions.lua`) looks within 20 units of the point for an icon tagged `wormholetrackericon`, the `hiddenglobalicon` each wormhole makes a frame after it spawns. The client runs that to show the action, and the server runs it again when the client asks for it (`PlayerController:OnMapAction`, `GetMapActions`), so without the tag on the server's icon the request does nothing, whatever the client shows.
- **Items.** A wormhole is also a trader: `onaccept` in `prefabs/wormhole.lua` drops the item and calls `Activate` with it, which does nothing on a disabled teleporter, so the item would stay on the ground. `Trader:Disable` (`components/trader.lua`) makes `AbleToAccept` false, which `ACTIONS.GIVE.fn` asks first, and drops the tags `trader` and `alltrader` that offer Give.
- Tentacle pillars use the same teleporter component, but they are `tentacle_pillar`, not tagged `wormhole`, and stand in the caves.

What `modmain.lua` does with that: on `ms_wagpunk_barrier_isactive` with the barrier up, every `wormhole` within 42 units of the arena's centre that is inside the arena or within 4 units of its wall (a player walks to within `ARRIVE_STEP` 0.15 plus both physics radii, 1 for the wormhole and 0.5 for a player, about 1.7 units of a wormhole's centre to jump in: `components/locomotor.lua`) is shut together with its other end: `SetEnabled(false)`, the `wormhole` tag removed, its icon's `wormholetrackericon` tag removed, its trader disabled, `closing` played if it was open. What each of these was before is kept, and only what this file turned off is turned on again. A wormhole makes its icon a frame after it is made itself (`DoTaskInTime(0, CreateHiddenGlobalIcon)` in `prefabs/wormhole.lua`), so on a save loaded mid-fight it can be shut before it has one: the icon is looked for again each frame, up to 30 times. A wormhole that fails to open keeps its record, is tried again the next time the barrier is found down, and is shut again with that record if another fight starts first. A wormhole something else had already disabled stays disabled afterwards, but it loses the `wormhole` tag for the fight like the others (the map jump doesn't ask whether its exit is enabled), and its other end still shuts, because it still leads in. A map jump whose exit was picked just before the barrier went up still holds that exit when its animation ends, and `Teleporter:UseTemporaryExit` checks only the entrance; so `modmain.lua` wraps that function and refuses an exit it has shut, which sends the player to `jumpout` at the entrance (`SGwilson.lua`). Both came from the review of 2026-12-21. A player still walking to the entrance when the barrier goes up already has the map action, and the game then finds no exit and uses the entrance itself; so while any wormhole is shut the wrap also refuses a wormhole as its own exit. The residue is used up in both cases (`DecayCharlieResidueIfItExists` runs when the jump starts). The event handler, its retries, each reopening and the wrap's own check run in `pcall`: an error is logged once as `[WorldLayout] Scion fight: error: ...`, and a map jump then goes to the game's function. When the barrier comes down the wormholes this shut open again, and one with a player already beside it plays `opening` (otherwise only a player coming near opens it).

Alternatives considered: a wormhole that spits the player back out where they jumped in (`UseTemporaryExit` with itself) costs 15 sanity for nothing and looks like a bug; using `IsTeleportingPermittedFromPointToPoint` in the jump would let players jump in and land back where they started at the last frame, with the wormhole still open and inviting; keeping the island wormhole off Pearl's island at generation would drop a third of the islands from the feature and do nothing for worlds already made. Shutting uses only states and tags the wormhole already has, so clients need nothing.

Test results (2026-12-21): `test/arena_wormhole_offline.lua` loads `modmain.lua` with only the globals `mods.lua` (`CreateEnvironment`) gives a mod, the game's `class.lua`, `components/teleporter.lua` and `components/wagpunk_floor_helper.lua`, and stand-ins for the world, the map calls and the wormholes; its 19 checks pass. It caught nothing the first time because it let `modmain.lua` see all of Lua's globals; the server then failed on `next`, which mods don't get, and the test now gives only the mod globals (with `next` put back it fails). On the local dedicated server (build 765779, a W1 copy with a throwaway second mod that, after the world loaded, raised the barrier, gave the arena a place around the first wormhole a frame later and lowered the barrier): `modmain.lua` loaded, the two ends of that pair shut a frame after the barrier (tags `teleporter` and `wormhole` gone, `IsActive` false), the other 10 wormholes stayed active, both opened again when the barrier came down, and no Lua error.

Test results (2026-12-22), after adding the items, the map pick and the `pcall`s: the offline test, which now also loads the game's `components/trader.lua`, passes its 42 checks (34 before the review of this change, which added the late icon and the failed reopen), and each new behaviour, taken out of a copy of `modmain.lua`, fails at least one. On the local dedicated server (build 765779, a copy of a W1 world, the barrier and the arena's place set from the console): with the barrier up the first pair lost the tags `teleporter`, `wormhole`, `trader` and `alltrader` and the icon's `wormholetrackericon`, `Trader:AbleToAccept` was false, a search with the map's tags no longer found the two icons, `UseTemporaryExit` refused a shut exit and a wormhole as its own exit, and the other 10 wormholes stayed active. All of it came back when the barrier came down. With `Map:IsWagPunkArenaBarrierUp` taken away, two barrier events logged one error line and changed nothing.

Not tested with a client: that a player's map stops offering a shut wormhole. The tag is removed on the server and should reach clients like any other tag. A map that was already open keeps the wormhole's highlight until it is opened again (`MapScreen:UpdateStaticDecorations` doesn't look at the tag), and the wormhole's plain map icon stays.

Not seen in a real fight: the barrier going up and down with players, a player standing at the wormhole when it shuts, a Winona map jump to it. A player who jumped in just before the shut still arrives (the move happens at the jump), and the far wormhole opens for that arrival (`OnActivateByOther`) and closes a moment later once they walk away, but can't be jumped into in between.

## Swamp zones: `land.lua`

The swamp is the task `Squeltch` (`map/tasks/forest.lua`): rooms `Marsh` and `SlightlyMermySwamp`, background `BGMarsh`, all marsh turf. Each room scatters its marsh trees, spiky bushes, tentacles, reeds, ponds, merm houses and spider dens evenly (`distributeprefabs`), so a tentacle is as likely on the swamp's first tile as in its middle. `land.lua` moves those things into three zones before it plans wormholes and nests. It adds nothing and removes nothing.

What the game's scripts and 40 saved worlds showed:

- **What a room's list holds.** `PopulateWorld_AddEntity` (`map/graphnode.lua`) calls `WorldSim:ReserveTile` for every thing it places, and a set piece reserves its whole square (`ReserveSpace` in `map/object_layout.lua`). `WorldSim:GetPointsForSite` then no longer lists those tiles. So in the pass a mainland tile that no room lists and that holds nothing is a set piece's bare ground.
- **Where a thing stands on its tile.** A room's thing gets the tile's centre plus a random step of up to 1 unit each way, cut to 0.01. A set piece's thing stands where the layout says (`rand_offset = false`). A swamp thing more than 1.011 units off its tile's centre is therefore a set piece's.
- **Set pieces found in saved swamps**: `tenticle_reeds` (8 by 8 tiles, 76 tentacles around 55 reeds, in about 4 of 37 worlds), `skeleton_hunter_swamp` (19 tentacles), `trap_spoilfood` (2 ponds, 3 reeds, 3 marsh trees), mushroom rings, sinkholes, Touch Stones with pig heads, and Uncompromising Mode's `riceplantspawner`.
- **Marsh turf outside the task.** Other tasks hold marsh too ("Befriend the pigs" 208 tiles in one world, "Dig that rock" 34 to 56), Uncompromising Mode worlds have marsh blocks with no room at all, and some `Squeltch` tiles are dirt or wood floor under a set piece. The pass takes the swamp to be all the mainland marsh joined, tile by tile on four sides, to the marsh the `Squeltch` rooms list.
- **Kinds of swamp.** In the 40 saves, 28 swamps lie between two parts of the land and 12 are dead ends with land on one side.
- **Build 768999 changed the turf filter** (`map/terrain.lua`). Up to build 765779 it kept mushrooms off marsh turf and dirt, mole hills off rocky turf, and grass off dirt. So the swamp's `Marsh` room listed green and blue mushrooms and got none (39 of 44 saved swamps had no green mushroom; the rest had a mushroom ring), and the `MolesvilleRocky` room of the optional task "Mole Colony Rocks" got no mole hill in any of the 15 saved worlds that had it. From 768999 those are allowed. The mod doesn't move mushrooms; they stay where the room put them and take their tile.
- **Danger ranges** (`tuning.lua`): `TENTACLE_ATTACK_DIST` 4 units (1 tile), `MERM_TARGET_DIST` 10 units (2.5 tiles), `SPIDERDEN_CREEP_RADIUS` up to 9 units.

Rules:

- **Sides.** The tiles just outside the swamp, grouped by walking around it: two ways in within 30 walking tiles of each other are one side. A side counts with 3 tiles of border and 100 tiles of land behind it, which leaves out the patches of other turf inside a swamp.
- **The way through.** With two or more sides, from the widest side to the nearest tile of each other side: along the swamp's road when the two are joined by one (the road's whole width), else along the shortest walk through the swamp. A road counts with the 2 tiles kept clear on each side of it, so two roads within 4 tiles of each other count as joined, and the route may cut the inside of a bend by that much.
- **Depth.** Walking distance from the swamp's border and from the way through. The edge zone is the nearest 38% of the tiles and at least 3 tiles deep, the middle zone the next 30% and at least 2 tiles deep, the centre the rest. A swamp too narrow for that is left alone, as is one under 600 tiles. Roads don't count as border: an earlier version did that, and one swamp with 509 road tiles came out 56% edge.
- **Fuzzy borders.** A tile's zone goes by its depth plus a step of chance of up to 2 tiles either way (`ZONE_FUZZ`), drawn once per tile from the swamp's random stream. So a zone's border is a band 4 tiles wide in which the two zones mix, the nearer zone the likelier. The first 3 tiles stay edge whatever the chance says, and in most swamps the edge zone's line is exactly there, so that border is fuzzy on its inner side only and the edge zone comes out a little larger (39% of the tiles against 33% in one swamp, 53% against 47% in another). The reeds' bed is the deepest tiles by the same fuzzy depth. The log says how many tiles the chance put across a line.
- **What moves.** Marsh trees, spiky bushes, tentacles, reeds, mossy ponds, merm houses and spider dens on the swamp's tiles, unless they are within 2 tiles of an off-centre swamp thing or within 1 tile of bare ground. Everything else stays and its tile is taken. Roads keep 2 tiles clear on each side.
- **Where they go.** 80% of the trees and of the bushes to the edge zone, the rest thinly over the other two. Merm houses in groups of up to 4 and spider dens in groups of up to 3, around centres spread far from each other in the middle zone (a group may reach into the centre zone), each house or den within 3 tiles of its group's centre, 3 tiles from another house, den or pond and 6 walking tiles from the way through. A spider group's centre is 6 to 9 tiles from a merm group's: of the tiles at that distance, one with the most free tiles within 3 tiles once the houses stand. With more merm groups than spider groups, the spider groups take the merm groups with the most such room. Reeds on the deepest free tiles of the centre, 3 tiles to a reed. A tentacle within 2 tiles of each reed that has none, then 75% of the tentacles in the centre and 25% in the middle zone, none in the edge zone. Ponds by turns in the centre and the middle zone. All of these are first choices with a fallback: a house or den with no free tile within 3 tiles of its centre takes the nearest that keeps the gaps; a spider centre with no tile 6 to 9 tiles from its merm centre is the merm centre itself, so the dens then stand among the houses; a reed with no free tile on the bed takes one elsewhere in the centre, then in the middle zone; a tentacle with no free tile in its zone takes one in the other inner zone, never the edge zone; a tree or bush takes one in whichever zone has room. The distances from the border, the way through, the roads and between big things have no fallback: when they can't be kept the swamp is left alone.
- **Chance.** The swamp has its own random stream (the world's seed plus a constant), so turning the option on doesn't change which wormhole areas a seed gets, beyond what the moved tentacles, merms and spiders do to the danger map.
- **Failure.** The plan, every new position and the log lines are made under `pcall` before any record changes. An error, or a thing with no free tile, leaves the swamp as the game made it and says so in the log; so does a failed road read, since the plan would then put things on roads. If the entity index can't be rebuilt after the moves, the positions are put back.

Tried and dropped: keeping 2 tiles around an off-centre thing of any kind (pig heads, mushrooms and the like) left 45 to 206 of the game's things in place per swamp, many of them loose tentacles at the border, so only the swamp's own kinds and ponds count now. Packing a group's houses on the nearest free tiles made straight rows, so each takes a random free tile within reach.

### Test results

- `test/land_offline.lua` on 40 saved worlds, six option sets each (defaults; swamp zones off; a planted square of set-piece ground; the island wormhole forced; wormhole areas and nests off; another seed): 240 runs pass. On top of the wormhole and nest checks it works out the swamp, its border and the land around it on its own (not with `land.lua`'s code) and checks: the same count of each kind as before; every moved thing on the swamp's marsh, alone on its tile, within 1 unit of the tile's centre and 1.5 tiles off every road; no moved tentacle, merm house or den in the edge zone or within 2.8 tiles of the border or the way through; houses and dens 5.6 tiles off the way; ponds, houses and dens 3 tiles apart; 75% of the trees and bushes in the edge zone; the tentacles' median depth above the trees', the reeds' not below the tentacles'; 95% of the reeds with a tentacle within 3 tiles; 80% of the houses, and of the dens, with another within 8 tiles; a den within 12 tiles of a merm house; nothing moved, and nothing moved to, within 2 tiles of an off-centre swamp thing or 1 tile of planted ground. It also splits the land without the swamp into parts of 400 tiles or more that touch the swamp along 3 tiles: with two such parts the log must say "a way through" and the way must touch each. With the option off no swamp thing may move, and with it on a swamp the pass leaves alone fails the run (unless `swamp_left=1` says this world's swamp is one it can't do).
- Numbers from the 40 default runs: swamps of 1647 to 4891 tiles (median 3204); 28 with a way through and 12 dead ends, and the test's own count of the land's parts agrees on all 40; about 540 things moved per world; 1831 of 1833 reeds have a tentacle within 3 tiles; things left alone beside set pieces: none in 22 worlds, 1 to 39 in 14, 139 to 165 in the 4 with the big reed field. The land pass takes 2 to 3 s on a medium world, about 0.4 s of it the swamp.
- Planted faults, 8 worlds each, runs that fail: tentacles put in the edge zone 8; the tree share turned inwards 8; set-piece things moved 5 (the other 3 worlds have none); the gap between big things off 8; a step of 2 units off the tile's centre 8; no groups 8; things placed on taken tiles 7; the road rule off 8; a tentacle dropped 8; a 1-tile edge zone 8; planted ground ignored 8; the way through switched off, 28 of the 28 worlds that have one. Two checks are weak: the reed guard off fails 1 of 8 (the centre's tentacles cover most reeds anyway) and the houses' gap to the way off fails 2 of 8. From the review of 2026-12-22, one world each: an error while the positions are worked out, and one while the index is rebuilt, leave every swamp thing where it was with the wormholes and nests still planned; a failed road read leaves the swamp alone; the swamp step taken out fails the run.
- On the local dedicated server (build 765779), final code: two medium worlds with defaults, one small, and one with the live server's settings and Uncompromising Mode: 7 generation attempts, the swamp planned in each (2447 to 4320 tiles, all with a way through), no Lua error and no error line. Measured from the four saves with a separate script (swamp by turf, walking distance from its border): tentacles within 3 tiles of the border 0 of 130, 3 of 131, 8 of 213 and 2 of 135, against 72 of 182 and 88 of 279 in two saves made without the option; no merm house within 3 tiles; one spider den, in the Uncompromising Mode world; trees and bushes within 3 tiles of the border 71% to 82%, against 37% to 57%. The pass said it left 0, 18, 36 and 4 things alone beside set pieces in those worlds (0, 63, 92 and 22 bare tiles). Of the 22 tentacles, reeds and dens still within 3 tiles of the border, 19 stand within 3 tiles of a set piece's own thing (a sinkhole, marble sculptures, the rotted base's chest and pig head, an Uncompromising Mode rice patch), 2 more are the rotted base's neighbours a tile further out, and 1 tentacle has nothing near it in the save (a save doesn't keep the rooms' lists, so bare ground can't be read back from it). An earlier build generated three more worlds (8 attempts) the same way; its wider set-piece rule left 45 to 206 things alone.
- Fuzzy borders (2026-12-23, test server on build 768999): 252 runs pass on 42 saves, two of them made on the new build with mushrooms in the swamp. The chance puts 10% to 18% of a swamp's tiles across a zone's line (median 13%). The edge zone grows from a median 37% of the tiles to 42%, in the widest case from 57% to 66%. Every reed has a tentacle within 3 tiles (1912 of 1912), and the nearest moved tentacle, house or den to the border or the way is still 2.8 tiles. The test now allows a tentacle, house, den or reed up to 2 tiles inside the edge zone's line but never in its first 3 tiles, counts trees and bushes up to 2 tiles past the line (75% asked, 84% the least seen), and fails when the log reports no tile across a line. From the review of this change, reeds get the same straight-line check as tentacles, houses and dens (2.8 tiles from the border and the way): the step count alone let a reed 2 straight tiles from the border pass. Six worlds generated on the new build, three with the borders hard and three fuzzy, one of each with the live settings and Uncompromising Mode: 9 attempts, no Lua error, and in the fuzzy ones no merm house or den within 3 tiles of the border and 0, 6 and 4 tentacles (of 164, 167 and 247), the 6 beside set pieces in part. The swamps of the first two held 17 and 19 green mushrooms and 15 and 19 blue; one world had a mole hill on rocky turf.

Not tested yet: played in game (merms and spiders meeting at the border of their groups, walking the way through), ARM under box64 timing. The checks on the trees' and tentacles' depth are medians and shares, so a single stray is not caught unless it breaks a distance rule. One Uncompromising Mode save has 2 of its 41 reeds in gaps with no free tile for a tentacle within reach, which is why the reed check asks for 95%.

### Merm houses and dens back to chance, a merm city in some worlds (2026-12-28)

Asked for by the owner: "the randomness of the enemies spawner spawn is nice, lets get that thing back with the possibility of a merm "city"". The groups of merm houses and spider dens described above are gone: both stay where the game scattered them. The trees, bushes, tentacles, reeds and ponds keep their zones, off those houses and dens.

- **The city** (`CITY`, option `merm_city`, a third of the worlds by the thousandths of a draw of the seed). All room-placed merm houses go round one middle point in the middle or centre zone, off the way through and the roads, 2.5 tiles or more apart, within 6, then 9, then 13 tiles of it. No tentacle or pond within 3 tiles of a house, no spider den within 5 when that can be had. If no spot takes them all, the houses stay and the log says why.
- **No houses are added.** 66 saved swamps have 7 houses in the middle, 1 to 17. With fewer than 4 there is no city: 7 of the 40 worlds of the test round.
- The offline test checks that no den and, without a city, no house moves; with one, that the houses said are all in it, their gaps, how far out they stand and what stands beside them.

## Roads: `roads.lua`

### What the game does

- A road is a list of points in the save, `save.map.roads[k] = { weight, {x, z}, ... }`, in world units (4 to a tile) cut to 0.1. `map/forest_map.lua` (line 1029 on) copies them there from `WorldSim:GetRoad` as the last thing `Generate` does. The first road gets weight 3, the others the engine's own. A road of fewer points than a random 3 to 5 is left out.
- `gamelogic.lua` (line 864) draws the lines when the world loads: weight 3 with the road's texture, any other with the path's. No turf is changed, so rewriting the list is enough. `worldgen_main.lua` (line 422) looks `forest_map.Generate` up when it calls it, so a wrapper set by the mod is used.
- `WorldSim:DrawRoads` works from the rooms. A room with the tag `RoadPoison` gets a flag (`map/network.lua` line 1040) and no road is drawn to it: the Oasis desert (Lightning Bluff), the "Killer bees!" blocker, the Moose/Goose breeding ground, the Moon Stone's room, the blank rooms between regions, the islands, and Uncompromising Mode's giant trees. The Dragonfly's room does not have the tag.
- The game's own roads still clip the edge of such rooms: 7 of 42 worlds have a road through a corner of the goose ground.
- `WorldSim:GetPointsForSite` lists a room's tiles but leaves out the ones something stands on. `WorldSim:GetSitePolygon` gives the room's outline, which agrees with the saved room map on about 99% of the tiles. The mod uses both.

### Rules and order

The plan is made on a copy of the game's roads and the save gets the result only when all of it worked.

1. Read the roads. Cut loops round less than 200 tiles of land, or round less than 2.5 tiles of land per tile of road. Straighten a run that is 2.4 times longer than the line between its ends. Drop stubs under 10 tiles.
2. Lead a stretch that runs over something that stays around it.
3. Join the pieces, shortest way first, over open mainland. A way costs more near the coast and wanders a little, so it does not look ruled. The spawn portal counts as a piece. So do the Pig King and the Dragonfly when the game had a road at them.
4. Check every tile of the result. A new stretch over water, over something that stays or in a `RoadPoison` room drops the whole plan.
5. Plan the swamp, then the wormholes, against the new roads.
6. Lead a road to each wormhole area that has none within 8 tiles. It keeps out of the rearranged swamp and 2 tiles around it, and 3 tiles from every wormhole.
7. Plan the goose nests. Remove plants from the lines. Save the roads after `Generate`.

The roads come first because the swamp's way through follows the road, and swamp, wormholes and nests keep off roads. The leads need the areas, so they are a second, smaller plan. If only the leads fail, the roads of step 4 stay: everything after them was placed against those.

Going back to the game's roads happens before anything else is placed. The roads are turned into the save's form when they are planned (`for_save` in `land.lua`), so an error there is an error of the plan; writing the save later only hands that list over. (The game gives the land pass and the save the same width and height.)

Since 2026-12-23, between steps 3 and 4: pieces still apart are joined once more with the `RoadPoison` rooms open, at twice the cost, and never those of the task `Lightning Bluff` (the Oasis desert). Measured first: on 42 saves the joined roads ended in 1, 2, 3 and 4 pieces in 8, 18, 10 and 6 worlds, and with every such room open in 1 piece in 40. The rooms in the way were killer bee fields (9 worlds or more), the Moon Stone's room (7), goose breeding grounds (5) and the Oasis desert. With the crossings and the desert shut: 1 piece in 21 worlds, 2 in 21; 25 worlds have a crossing, of 31 tiles in the middle and 61 at most. Opening the desert too gives 1 piece in 40 worlds; it stays shut because the owner wants the Oasis left a desert.

Two more changes to `touch` came from test worlds where two roads ran side by side and shut in a strip of land without making a loop the plan could see: two points of different roads under 2 tiles apart become one, and a road is led through a point of another within 2 tiles of it also when that point lies near one of the road's own ends.

### A crossing that never settled (2026-12-24)

World generation could stop for good in `cross`, the step that gives two crossing stretches a shared point. Confirmed offline on save `1798066422_TKU_1` (joined, seeds 2, 5, 7, 8 and the default options). A test server generation that never finished (seed 109, joined) is a suspected case only: its log stops after the options line of the land pass, which does not name `cross`, and that run's build is gone, so it could not be run again.

The cause: `lay` makes the points of a new road without looking for a point that is already there, so two points can stand on one spot. A stretch that ends at one of them "crosses" the stretch that ends at the other, at its very end. `cross` then leads it to that other point, where it crosses the first point's stretches the same way, and is led back. In the save above, points 184 and 192 both stand at 102, 163.

- A stretch whose end stands on the crossing's point (under 0.05 tiles, points are cut to 0.025) and is already tied to it by a stretch has met it, and is left alone.
- A count as a last resort: `cross` fails when the network has grown past 5 times its stretches plus 500. That is a rule of thumb for the sparse roads the game makes; a dense grid of roads could reach it and still settle. The plan's `pcall` then logs it and the game's roads stay. With the rule above taken out again, the save above fails this way in about a second instead of running on.

Results, offline, 48 saved worlds with `style=joined` and seeds 1 to 8 (384 runs): before, 4 ran into the 60 s limit; after, none. Of the 380 that finished before, 375 give the same roads and things byte for byte. The other 5 (two worlds) had two points on one spot where the old code led a stretch across once and stopped; they pass the same checks. `style=rings seed=3` on the 48 worlds: all 48 the same as before. One run fails in both builds on a check of another feature (spider dens), one rings run on the known small-loop check.

### Two failing checks (2026-12-24)

Two runs of `test/land_offline.lua` failed on saved worlds, both for a fault in the pass and not in the check.

- `1797972248_P1_2 style=joined seed=2`: "3 of 5 spider dens have another within 8 tiles". The second merm group stood in a pocket between a road, the way through and the swamp's edge. The spider group beside it was given a centre with 6 free tiles in reach, picked by chance before the houses stood. The first den took the room and the second went to the nearest free tile, 8.2 tiles away. The world's third merm group had room beside it and no spider group. Now the centres are picked after the houses stand, by the free tiles in reach, and the spider groups go to the merm groups with the most. This moves the dens in most worlds with both kinds of group.
- `1798065178_TKU_2 style=rings seed=3`: "1 loops of road round 15 to 160 tiles of land". The portal's loop bent in to the portal from an outline 40 tiles away, and the way out and the way back ran 2 to 5 tiles apart: 53 tiles of land shut in between them. `draw_loop` now counts the land inside a loop piece by piece and drops a loop with a piece of 15 to 200 tiles. Here the three tries with the bend all failed, so the biome has its loop without it and the log says "none by the spawn portal".

### Uncompromising Mode's Hooded Forest (2026-12-24)

- **What that mod does.** Every room of its task `GiantTrees` carries the tag `hoodedcanopy`, and all but `WalrusGiantTrees` carry `RoadPoison` too (`scripts/map/rooms/forest/gianttreesrooms.lua`, v1.5.5.0). The Moon Stone's room there is `MoonBaseGiantTrees`. So the game draws no road in the forest, and in 14 saved worlds the mod's roads had none there either, but for two crossings.
- **What stopped a crossing.** The forest holds a `hooded_fern`, an `extracanopyspawner` (shade, no body, tag `NOBLOCK`) or a `lightrays_canopy` on about one tile in four, and the road step took each for a thing that stays. Now the fern is a plant a road removes (`CLUTTER`), and the two canopy marks are run over and left where they are (`OPEN`).
- **The owner's rule.** The forest stays road-free, as that mod has it, unless it is a way through: land on two or more sides, counted with the swamp's own step (`ways_in`: ways in more than 30 walking tiles from each other, each 3 tiles wide or more with 100 tiles of land behind). Then `m.through` is set and `ground` leaves the rooms with `hoodedcanopy` out of the road-free ground. Everything else follows from that: the pieces are joined through it, the rings count it as a biome, and the joined style leads a branch to the Moon Stone when it stands on ground a road may take (never in the plain game, where its room is road-free).
- **Measured on 14 saved worlds with that mod**, joined and rings, against the build before: 4 forests are an edge and get no road, as before. 10 are a way through. Joined: 9 of the 10 have a road within 6 tiles of the Moon Stone (before: 1), with 1 to 128 road tiles in the forest; in the tenth the only way to the forest is the Oasis desert. Rings: 8 of the 10 get a loop in the forest (195 to 302 tiles of it). The 34 plain worlds come out the same to the byte, roads and things.
- **Side effect.** With the fern a plant, a wormhole end finds room in the forest more often: one world that used to fall back to the game's wormholes ("no room for three ends" five times) now gets its four areas, two ends in the forest. The canopy marks still rule most of the forest out for wormholes; that is not changed here.

### The main road, bee hives, and five faults (2026-12-25)

Three reviews of the road writer (Gemini, GPT-6.3 Astra and Claude Fable 5.2), each finding checked against saved worlds before it was taken.

Faults fixed:

- A road led to a wormhole area could cross another and shut in a small patch of land: `plan_leads` cut loops only for the styles that are gone. Seen on `1798127296_OCU_6 joined seed=3`.
- A whole plan was thrown away, and the game's roads kept, when `cross` bent a stretch onto a point within 2 tiles and so over closed ground. It now splits at the crossing itself when the bend would do that. Seen on `1798028256_L1_1 joined seed=3`.
- `build` moves a point onto another one under a tile away, which could pull a stretch onto Oasis desert ground. It doesn't when the stretch would touch such ground.
- A ring could go into a neighbour's room the game keeps roads out of, or a big biome with one such room was counted as small and joined to its neighbour: that room now counts for the biome's size. Seen on `1798127155_OCU_2` and `1798118070_OCF_1`, rings, seed 3.
- A spawn portal with no open ground beside it made the rings plan fail; now its loop has no bend.

Added:

- **Main road** (`ROADS.main_road`). The game gives weight 3 (cobbles) to its first road only. In a joined world the way from the portal to the Pig King is cobbled instead, and on past both ends to the farthest point of the network. The portal and the Pig King mostly stand at the tip of a short branch, so it may go on from a junction within 20 tiles of the end: the first build looked only at the tip, and in both joined worlds made on the server the cobbles stopped at the two of them. An arm under 15 tiles is not taken. Everything else is a trail, what is left of the game's own cobbled road too.
- **Bee hives.** A tile within 3 of a killer bee hive costs a new road 200 more, about 35 tiles of plain ground, and the straight pieces the way is drawn with don't cut nearer than 2.5 where the way goes round. What is left is mostly the one road that joins two pieces across a killer bee field: in the 9 worlds with the most, 69 hives stood by a road before and 32 do now. A cost of 1000 instead of 200 saved one hive more, for the same length of road. The game's own roads are not moved either.
- **Clearing.** Plants were taken off the tiles a road's line runs over. A cobbled road is drawn 3 units wide with an edge of 1 on each side, so trees stood on its edge where the line runs near a tile's side. Now they also go within 2.8 units of a cobbled line and 2 of a trail, whose edges are 2 to 4 wide.

The test checks the cobbled length against the log, that the main road passes the portal and the Pig King, that no plant is left within 0.6 tiles of a cobbled line, and that no road enters a Hooded Forest at the edge of the land even when the plan crosses some other road-free room.

`test/sweep.sh` runs the test over every save that still has the game's roads. The other saves were made with the mod's roads on, so a joined plan there starts from a finished plan and proves nothing.

Measured with `test/land_offline.lua` on the 62 saves that still have the game's roads:

| | Before | After |
|---|---|---|
| Runs that pass, joined, seed 3 | 60 of 62 | 62 of 62 |
| Hives within 2.5 tiles of a road, joined, seed 3 | 134 | 58 |
| Worlds with none | 27 | 35 |
| Trees, rocks and the like within half a tile of a road's line, joined, seed 3 | 88 | 1 |
| The same, rings, seed 3, 20 saves | 158 | 0 |

With joined seed 5 on the same saves and rings seed 3 on 63 (one is the save that failed before), 187 runs in all, every one passes and none falls back to the game's roads. The main road is 110 to 564 tiles long, 366 in the middle, and goes on past both ends in 57 of the 124 joined runs, past one in 61 and past none in 6.

Local dedicated server: two joined worlds of the last build (one saved, with a main road of 210 tiles past both the portal and the Pig King; the other, on its fourth try for a set piece the game itself had missed, was stopped after its roads were written and before the save) and two rings worlds with 5 loops each, saved. No Lua error.

Reviewed by GPT-6.2 Sol (medium), three rounds. Taken: straight pieces of a new road cut past hives the way had gone round, the main road was saved as two lines at a sharp junction, and trails were cleared too narrow. The last two points of round 3 (the rounded ends of a way in the hive test, a label in this test's output) and the main road's way on from a junction came after it and were not reviewed.

Reported and left alone: hairpins and pinches in a ring that shut in no land worth counting, twin points and very short stretches in the saved lines, and order-dependent ties on the Oasis desert's border. Three ideas were left for the owner to pick: see the next section.

### Dead ends, landmark bends, wormholes beside the rings (2026-12-25)

Three ideas from the same reviews that change how a world plays, asked for by the owner after the fixes above.

- **Dead ends** (`finish_ends` in `roads.lua`, joined only). The last step of the first road plan. A loose end with no place of `m.places` within 10 tiles goes on to the nearest one that has no road within 10 tiles, over at most what 25 tiles of plain ground cost, 3 tiles off every other road. The places are the landmarks the wormhole areas use, sinkholes, pig houses, MacTusk camps and graves. With none in reach, a dead end under 20 tiles from its last junction goes, unless it passes a place no other road does (the portal, on `1798028067_P1_1`). Longer ones stay: the owner likes that the joined roads go everywhere.
- **Bends** (`draw_rings`). The bend that led the first loop past the portal now also leads every other loop past the first of `BENDS` (`land.lua`) that stands in its biome. The same limits hold: at most 45 tiles from the outline, no small patch of land shut in, and after three tries the loop is drawn without.
- **Wormholes** (`by_loop` and `visit_loops` in `land.lua`, rings only). Among the spots a wormhole rule leaves, one beside a loop without a wormhole is picked first. That alone changed almost nothing (31 to 32 of 44 loops on 7 worlds), since an area's distance bands seldom hold such a spot. So a loop still without one takes an end from an area within 110 walking tiles: not the area's nearest end, not one that would leave another loop without, and only to a spot that is safe, 3 tiles inland, 14 tiles from the area's own ends and 30 from the others', and not in the biome both its other ends stand in.

Before and after on the 62 saves with the game's own roads, seed 3:

| | Before | After |
|---|---|---|
| Joined: dead ends that lead nowhere, of all dead ends | 528 of 917 | 328 of 822 |
| Joined: road, tiles a world | 1052 | 1058 |
| Rings: loops with a wormhole within 8 tiles | 240 of 379 | 347 of 379 |
| Rings: loops bent in to a landmark | 0 | 160 |

186 offline runs all pass (62 saved worlds: joined seeds 3 and 5, rings seed 3). On two saves, a world that keeps the game's own roads gets the same wormholes and nests as before. The local dedicated server made one joined and one rings world with this exact code, no Lua error. Not looked at in a game client yet.

Extensive review: 3 rounds with GPT-6.2 Sol (high), verdict: approved; then one round with Claude Fable 5.2 (medium) on 2026-12-27, once its usage limit had reset, verdict: approved, with 278 more offline runs, all passing. Sol also read the late changes of PR #15 that nobody had reviewed, and found the main road fault there. Declined: the 1-in-100 island wormhole may take a loop's only wormhole, a distance off by 0.16 tiles, and an end's own spot blocking a move of 2 tiles.

Left from Fable's round, all small: a dead end led on to a place can turn back sharply on its own road (4 of 139 in 3 of 62 worlds, joined seed 13); a branch to a wormhole area can leave a stub of a tile or two (seen once, in the older code too); the cobbles can still go round a loop but for one stretch (1 of 62 worlds); and no loop bends to Glommer's statue, since the Pig King stands in the same biome and comes first.

### Styles

`ROADS.STYLES` holds what each style does. `joined` is the default. Medians over the same 42 saves (land pass option defaults, `test/land_offline.lua style=<name>`):

| Style | Pieces | Loose ends | Length (tiles) | Land within 10 tiles of a road | Portal to a road | Pig King | Wormhole |
|---|---|---|---|---|---|---|---|
| `vanilla` | 8 | 24 | 1294 | 50% | 4.8 | 0.5 | 7.5 |
| `joined` | 2 | 15 | 1006 | 43% | 2.5 | 2.5 | 7.5 |
| `spine` | 1 | 6.5 | 502 | 22% | 3.8 | 3.2 | 15 |
| `ring` | 1 | 7 | 613 | 24% | 4 | 4 | 13 |
| `sparse` | 1 | 3 | 192 | 9% | 3.2 | 4 | 46.5 |

`spine`, `ring` and `sparse` drop the parts of the mainland they cannot reach, so they are always one piece. The three were taken out of the code on 2026-12-25: no option reached them, world themes are parked, and their branches were why the roads to the wormhole areas skipped the loop cut in `joined`. The numbers stay here for the record.

### Rings, and one of three per world

(The rings are gone since 2026-12-28: see "Sweeps kept, local roads in place of the rings". The 75, 15 and 10 in 100 stay.)

Asked for on 2026-12-23: a world picks one of three kinds of roads, "joined where the road kinda goes everywhere", "a sparse with disconnected self contained rings", and the game's own roads as the odd "chaos" one. The option `roads` is `mix` by default: `ROAD_MIX` in `land.lua` holds the three with their chances (joined 75, rings 15, the game's own 10 in 100; 50, 30 and 20 until 2026-12-27), and the world's seed picks. The pass logs the kind it picked. `ROAD_STYLE` still overrides it.

`rings` (`draw_rings` and `draw_loop` in `roads.lua`). The first build drew circles of 10 to 22 tiles round landmarks. The owner's answer: "the ideia was for the ring to go around the entire biome, not just a part of it, also the ring would kinda not be specifically ring shapped, just a looping road that ends on its beggining." So:

- A biome is one of the game's tasks (`m.biome`). One under 400 tiles counts as part of the neighbour it shares the longest edge with: the clearing round the spawn portal is a task of its own of about 100 tiles, and without this the portal's biome could never hold a loop (the portal had a road within 6 tiles in 3 of 42 worlds).
- Every mainland tile gets its depth in its biome: 1 on the biome's edge, counted over 8 neighbours.
- A biome's core is the biggest piece of its tiles at depth 6 or more, widened by 2 tiles back to depth 4. The widening drops arms too thin for a road to go in and come back out. A core with under 240 tiles, or under 0.6 of the biome's tiles at depth 4 or more, gives no loop: the loop would go round one arm of the biome and leave another out. The finished loop is measured the same way, since its points cut the outline's corners: on 42 saves a loop goes round 0.90 of those tiles in the middle, 0.79 or more in nine of ten, and the 3 of 170 under 0.6 are not drawn.
- The core's outline is walked in order (Moore's neighbour tracing) and a point is put on it every 8 tiles or so, moved up to 3 tiles to open ground. The road goes from point to point with the same way-finding as the other styles, kept inside the biome. A point that cannot be reached is left out; two in a row and the biome gets no loop. Three starting places along the outline are tried.
- The loop of the portal's biome bends in to the tile beside the portal when the outline passes 5 to 45 tiles from it: the points within three quarters of that distance along the outline give way, so the loop comes in and goes out at a wide angle. A loop that had to leave the bend out is not taken, nor one whose bend goes out and comes back side by side and so shuts 15 to 200 tiles of the land inside it off from the rest (no loop of any biome may); after three tries the biome gets a loop without the bend.
- A loop none of whose stretches meets another but its two neighbours, with every point on two stretches, and with 240 tiles inside it.
- 4 to 7 loops by the seed (3 to 5 at first; the owner asked for one or two more, and every one of the 42 test worlds has room for 6 to 13): the portal's biome first, then the biggest biomes by their tiles (the owner asked for loops on the biggest only; before that the Pig King's and the Dragonfly's came second and third, then the biome farthest from the loops so far). With no exception for the portal's biome, 17 of 42 worlds had no road within 6 tiles of the portal; with it, 4. Two rules kept big biomes without a loop and went: a loop had to lie on ground a road could reach from the portal (it joins nothing, so that says nothing), and a biome with a road-free room in it failed whole (now the room is no part of the biome and the loop goes round the rest). Before, the loops were the n biggest biomes without the swamp in 4 of 42 worlds and the biggest biome had none in 8; after, at most one of the n biggest is without a loop in every world (the portal's biome may take its place) and the biggest has none in 1. Loops keep 6 tiles apart. With under 2 loops the game's roads stay.
- The swamp gets none. Its zones go from its edge inwards, and a road 4 tiles inside the edge takes the ground the merm houses and spider dens go on: one test world came out with its two spider dens apart.
- None of the game's roads stay, so nothing is excused for having been a road (`m.was_road` is empty for this style). The steps that cross, mend and cut loops in the other styles are skipped, and no road is led to the wormhole areas.

A third kind was tried and dropped: `tidied`, the game's roads with loops cut and zigzags straightened but nothing joined. In 9 of 42 worlds the tidying took away the stretch nearest the portal (4 to 13 tiles became 16 to 40), so it needed a new road to the portal, and the game's own roads were asked for instead.

Review by GPT-6.3 Astra (high) of the first biome loops, 2026-12-23, 7 findings, all taken: the excuses for the game's roads applied to rings; a loop could cross itself inside the two tiles round a point where crossing is let through; a loop could go round half a biome; a tie between biomes went by the order the game lists rooms in; one loop alone was accepted; the land inside a loop was not counted in its own biome; and the test could not tell that the seed had picked the game's roads when every other option was off. Review by GPT-6.2 Sol (medium) of the crossings and these fixes, 4 findings, all taken: the share of the biome was measured on the core and not on the finished loop; the excuse for a crossing also covered Oasis desert ground beside it (that ground is never excused now); a loop could drop the bend to the portal and still be taken; and a second, late way of writing the save's list was left in. Astra's ideas, not built: joined roads that favour shortcuts by the walking they save, rings that pass resource clusters, rings that come near each other at land crossings, and `spine` as a fourth kind.

Tests, 42 saved worlds, 9 option sets, 378 runs: all pass.

- `style=rings` with the save's seed and with `seed=9`: loops per world 3, 4 and 5 in 13, 14 and 15 worlds (seed 9: 11, 1 and 30). Road length 453 to 1276 tiles, median 868 (the game's: 1294). The portal has a road within 6 tiles in 38 of 42 worlds, median 3.0 tiles; in the other 4 its biome holds no loop.
- `roads=mix` with the saves' own seeds: joined in 22 worlds, rings in 9, the game's own in 11.
- Joined (defaults, `seed=3`, `island_wormhole=100 seed=7`): 126 of 126, with the two worlds that failed before.
- The road step takes 0.8 to 1.5 s of a 5 to 9 s land pass (6 runs at once).
- The test checks for rings: every road closed, none crossing itself, 2 or more, as many pieces as roads, no two within 5 tiles, as many loops of 200 tiles or more as roads, every road inside one biome and round half or more of that biome's tiles 4 deep (counted by the test's own depths), and what the pass says about the portal. For joined: tiles in road-free rooms only when the pass says it crossed one, and never in the Oasis desert.
- Planted fault, 42 saves: crossings allowed through the Oasis desert too. The test fails 19 worlds, each for a road in a `Lightning Bluff` room.
- Local dedicated server, build 768999: one world with `roads = "rings"` (3 closed roads saved, a road by the portal) and one with `roads = "joined"` (23 roads saved, 2 pieces). No Lua error in either, both saved through the list made at plan time, and the offline test passes on both saves.
- Planted fault, 8 saves, on the first biome loops: loops allowed out of their biome and onto its edge. Caught on all 8.

### Sweeps kept, local roads in place of the rings (2026-12-28)

The owner on the first maps with every kind of road side by side: the rings are "effectivelly a worse version of fhe game's own road", joined "has disconected road pieces", and "the roads like the swamp one or the portal to CK one... thosr are some handy roads".

- **What had gone wrong in joined.** `straighten` took any run of road 2.4 times longer than the line between its ends for a zigzag. A road that sweeps round through a whole biome is one by that measure, and was replaced by the short way across: the loops through the swamp, the Quarry and round the Pig King went that way. Now a run that goes round 90 tiles of land or more (`BEND_LAND`) stays.
- **The Oasis desert** was never crossed, which left about half of the worlds with two networks. It is now crossed last, only to join pieces nothing else can, 9 tiles off the lake and 6 off the Antlion.
- **Local roads** (`local_net`, `local_roads`) take the place of the rings and their 15 in 100. A ring joined nothing and threw the game's roads away. The local roads keep all of the game's and make 3 to 5 biomes easy to get around: the spawn portal's first, then those with the most ground more than 6 tiles from any road, never the swamp. In such a biome a road goes to each place and way in, then to the ground farthest from a road until none is 17 walking tiles off, then loose ends are joined to a road near by when the way round is three times longer. Tried at 14 tiles first: too many short branches.
- **Tried and dropped:** a rule that lets a road's loose end lead to the shore nearest to Crab King, Pearl's island or Moon Quay. On 14 worlds it changed no road.
- **A fault only the real server showed.** The game gives a mod's files no `next`, so the first build of the local roads failed there and kept the game's roads, while the offline test passed. The test now runs the files with only what the game hands a mod.

40 saved worlds (28 modded, 12 as the game made them), offline, every run passes:

| | Joined | Local roads |
|---|---|---|
| Length, against the game's roads | 93% | 133% |
| Tiles of the game's roads kept | 72% | 93% |
| Worlds with one network | 39 of 40 | |
| Ground of the chosen biomes within 10 walking tiles of a road | | 89% (the game's roads: 58%) |

Options off (`roads` and `swamp_zones`): 10 of 10 worlds come out the same as before the change. Local dedicated server, build 768999: three finished worlds with joined roads, all one network, one of them with a merm city of 11 houses, and one with local roads in 5 biomes, each with a wormhole beside its roads. No Lua error.

## Killer bees to one side: `land.lua`

The owner asked for it on 2026-12-27: the killer bees out of the way in a part of their own, the bee hives on the way through, in half of the worlds.

### What the game does

The task `Killer bees!` (`map/tasks/dst_tasks_forestworld.lua`) is one of ten optional ones, of which a world gets five. Its `entrance_room` is `Waspnests`, always, and it has 1 to 3 more of them among 1 to 3 `Forest` and `FlowerPatch` rooms each. A `Waspnests` room scatters flowers 6, grass 2, bee hives 1 and killer bee hives 1 over half of its tiles, is always connected, and is `RoadPoison`. In 60 saved worlds with the biome, 27 had it as a dead end and 33 as the way from one part of the land to another.

### Rules

- **Ways in.** `ways_in`, as for the swamp, but a side counts however narrow it is: a neck of two tiles is the way into some of these biomes. The way through is the swamp's too (`ways_through`).
- **Whose tile.** A tile with something on it is off its room's list, and the fill in `read_biomes` gives it to the biome on its left, so hives on the biome's west border were missed. The rooms' outlines (`GetSitePolygon`) decide for those tiles.
- **The corner.** Patches grown tile by tile from every ninth tile until they have 12 free tiles for each hive (the game's field has about 20), at least 14 walking tiles from every way in and the way through, then 11, then 8. The best has the largest sum of its nearest and its mean distance, with up to 6 tiles more for grass turf. None of it lies within 8 tiles of a landmark, a sinkhole or a wormhole of the game, or 4 of a road's line.
- **What moves.** Every room-placed killer bee hive of the biome outside the corner. The corner's bee hives take the places they leave, then the plants the hives land on. Same counts of everything. A thing more than 1.011 units off its tile's centre is a set piece's and stays.
- **Roads.** It runs before the roads. The biome's rooms are no longer road-free in such a world, and the corner is, for good, with 3 tiles around it.
- **The seed.** The first draws of two streams of `make_rng` differ by a fixed step, so a plain draw would tie the bees' place to the kind of roads (all rings worlds one way, say). The draw's thousandths are used: over 300,000 seeds the share is 50.0% within each kind of road.

### Test results

`test/land_offline.lua` works out the biome's border from the save's rooms and checks: every room-placed hive of the biome in the corner, 4 tiles or more from the way through and 2.5 from any road, on its tile's centre and alone on it; no bee hive moved into the corner; no hive of another biome moved; no road in the corner; with nothing said by the pass, no hive moved. With `killer_bees=100`: all of the runs pass, on 74 saved worlds with the biome.

- Joined roads 28 of 28 runs, rings 28 of 28, the game's own roads 74 of 74. In 73 of the 74 worlds every hive ends up in the corner, at least 10 tiles from a way in, 9 from the way through and 4.5 from a road. The other world, with 29 hives, has no corner with room and stays as it was.
- With `killer_bees=0`, 14 of 14 worlds come out the same as before the change (joined roads).
- Local dedicated server, `killer_bees = 100`, joined roads or rings: the biome came up in 13 generation attempts (the game sometimes starts a world over). The hives were moved in 12. One attempt, with 12 hives, had no corner with room, and the game threw that attempt away. The 9 finished worlds with the biome all have their hives in the corner, checked again on the saves by a separate script: 20 tiles or more from the way in, 4.5 or more from a road. No Lua error.

## Tumbleweed spawners: `land.lua`

Asked for by the owner: a world with 2 spawners felt stingy.

### What the game does

- `map/rooms/forest/DLCrooms.lua` lists `tumbleweedspawner` among the things scattered over four rooms: `BGBadlands` (weight .05), `Badlands` (.1), `BuzzardyBadlands` (.1) and `Lightning` (.1, a room no task of the forest uses). The first three are rooms of the task `Badlands`, the Dragonfly's desert. `DragonflyArena`, `HoundyBadlands` and `BarePlain` have none, and neither has any room of the Oasis desert (`Lightning Bluff`).
- `prefabs/tumbleweedspawner.lua`: a spawner keeps 4 to 7 tumbleweeds (rolled once, saved), lets them all out when the world starts, grows one back every 1.5 days and lets it out on its own period of 0.5 to 3 days, off screen too.
- On 42 saved worlds: 2 to 16 spawners a world, median 6.5 (2 in 3 worlds, 3 in 2, 4 in 3, 5 in 6). 57% stand in `BGBadlands`, 29% in `BuzzardyBadlands`, 13% in `Badlands`. The nearest to the Dragonfly is 9 to 45 tiles from it, median 18.
- The world's own setting (`tumbleweed`: never, rare, default, often, always) is applied after the land pass runs: on a world set to rare the pass saw 5 spawners and the save holds 3. So the pass leaves a world alone when its setting is not the default. It reads the setting from the level the wrapped `forest_map.Generate` is called with, which is the level after every mod's `AddLevelPreInit` changes; `GEN_PARAMETERS` holds it as it was before them (review, GPT-6.2 Sol).

### Rules

- Option `tumbleweed_min`, 5 by default (0: the game's count; 4, 5, 6, 8). A world with at least one spawner and fewer than that gets more, up to it. A world with none gets none: it has no desert for them or is set to never.
- Where: a tile a `BGBadlands`, `Badlands` or `BuzzardyBadlands` room of the task `Badlands` still lists (so nothing stands on it and no set piece took it), with land on all eight sides, off the roads and off the spots the wormholes and goose nests took. It runs after those, so it needs none of their ground.
- One by chance among the tiles 12 from every spawner, the game's and the new; with no such tile, the tile farthest from them, and the log says how many went that way; none nearer than 2 tiles. A new spawner stands up to 1 unit off its tile's centre, as the game puts a room's things, and the 12 tiles are kept from where it stands: when the offset would bring it inside them it stands on the centre. The game's spawners are not moved.

### Test results

- Offline, 42 saved worlds: the 9 option sets with the default of 5; `tumbleweed_min` 0 and 8 (8 also with every other land option off, with two seeds); the world set to rare tumbleweeds; and, to crowd the desert, 12 and 40: 672 runs, all pass. With 5, 8 worlds get 1 to 3 more, the nearest 12.0 tiles from another spawner. With 8, 24 worlds get 1 to 6 more; in one of them the desert had no tile 12 from the others for the last one, which stands 11.3 away, and the pass says so. A world set to rare gets none. None short of the count.
- The test checks, with its own reading of the save's rooms: the game's spawners are the same records in the same places; the count is the option's or the pass said why not; each new one stands in one of the three rooms of `Badlands`, on a tile that held nothing, with land all round; the nearest distance the pass logs is the one the test measures from where they stand; and one under 12 tiles is allowed only when the pass said no tile was that far, and then it must stand on its tile's centre (the code before that rule fails this on 12 of 12 crowded worlds). A planted fault (any room of the desert allowed) fails on 13 of the 24 worlds that got spawners with the option at 8.
- Real dedicated server, build 768999: worlds with the option at 8, one of them with the roads option off (the game placed 4 and 5; the saves hold 8, in those rooms), and one world set to rare tumbleweeds (left alone, and said so). No Lua error.
## MacTusk overpopulation: `land.lua`

A meme world (asked for on 2026-12-23): when it is rolled, every MacTusk camp becomes a village. "Times five" is read as the total, so each camp the game made on the mainland gets four new ones and 3 camps become 15. The first build spread the new camps 5 to 14 tiles out and 5 apart; the same day that was changed to camps packed together, "a city".

- **Roll.** Option `tusk_overpopulation`: 0 never, 1 one world in 100 (default), 100 always. The roll uses the world's seed and its own number stream, so it doesn't shift the island wormhole's roll or any other choice.
- **Where.** A new camp goes on a mainland tile that can be walked to from the game's camp, at least 2 tiles from water, on a room's own ground with nothing on it (a bare tile off the rooms' lists is a set piece's), with no wormhole marker on it or beside it, 2 tiles from every other camp, old or new, on the mainland or on an island. An igloo is 6 units across (`MakeObstaclePhysics(inst, 3)`), a tile and a half, so camps 2 tiles apart leave a gap of 2 units to walk through. Of the tiles that pass, the first kind that exists is used, one at random:
  1. 2 to 4 tiles from the camp, off the roads' strip (2 tiles each side of a road's line), nothing on the 8 tiles around;
  2. the same, with only clutter (trees, grass, rocks and the like) around;
  3. the same, with anything around, when no set piece's bare ground lies within 2 tiles (a set piece's things sit anywhere on their tiles; a room's sit within 1 unit of the centre);
  4. 2 to 4 tiles from the camp and a tile off the road's line, for a camp that stands beside a road;
  5. up to 8 tiles from the camp, off the roads' strip, with only clutter around.
  Nothing is removed. A thing on a neighbouring tile can stand 3 units from the camp's centre, the igloo's own radius, so a boulder or a den may touch the igloo; the game's own camp has the same clearance from its room's things, which is why the review's wish for a clearance from solid things was declined. The first build kept new camps 20 tiles from the spawn portal; in the 50 saved worlds the nearest camp of the game's is 57 tiles from it, so with camps packed around the game's that rule did nothing and was taken out. A ring of 2 to 3 tiles was tried: in 26 of 50 worlds a camp then found no place that close and went past 4 tiles, against 21 camps of 1464 with 2 to 4.
- **What is added.** Only a `walrus_camp` record at the tile's centre. The camp prefab needs nothing else from the room: it spawns its own hunting party in winter. Uncompromising Mode adds ghost walruses and bear traps to the camp rooms' own lists; those are not copied, so with that mod the new camps are plain ones. Its bear traps, ghost walruses and Hooded Forest plants around a camp are why kind 3 exists: without it most of its camps got no village.
- **Order.** After the swamp zones and before the safety map, the wormholes and the nests, with the entity index rebuilt, so every later rule that names a MacTusk camp (no wormhole within 20 tiles, a nest 40 tiles off) counts the new camps too.
- **Failure.** The plan is made under `pcall` before any record is added. An error, no camp on the mainland, a failed road read (the plan would put camps on roads) or rooms that could not be read (a set piece's ground could not be told) leaves the game's camps alone and says so in the log. A camp with fewer than four fitting tiles gets fewer and the log counts them: that is by choice, a world with 14 camps instead of 15 is still the meme, and dropping it for one missing tile would lose more. If the index can't be rebuilt, the new records are taken out again.

### Test results

- `test/land_offline.lua` on 50 saved worlds, 8 of them made with Uncompromising Mode: the 42 plain ones with six option sets each (forced; forced with the island wormhole and another seed; off; defaults with the debug map; another seed; forced with wormholes and nests off) and the 8 with the meme forced and off: 268 runs pass. The test works out the mainland on its own (the biggest piece of land) and checks: the game's camps are all still there; with the option off the log says nothing and the count is unchanged; when forced the log must say it was done; the log's count of camps is the mainland's; the camps added are four times that minus those the log says found no place; every new camp is on the mainland, alone on its tile (the wormholes' ends counted), a tile off every road, 2 to 8 tiles from the nearest camp the game made and 2 from every other camp; at least half of a world's new camps within 4 tiles of a camp of the game's.
- Numbers from the 134 forced runs: 4 camps became 20 in 76 runs, 1 became 5 in 57 and 5 became 25 in one; no camp was left without a place; 1443 of the 1464 new camps stand within 4 tiles of their camp, the farthest 7.2; the closest pair is 2.0 apart. One of the 84 runs with the default setting rolled the meme by chance.
- Planted faults, 8 worlds each, runs that fail: camps 1 tile apart 8; the ring moved out to 6 to 8 tiles 8; one camp short without the log saying so 8; only the first camp given a village 5 (the other 3 worlds have one camp); camps allowed on roads and on taken tiles 3; the far fallback widened to 20 tiles 1 (it is rarely used). A failed road read, and rooms that could not be read, one world each: the game's camps kept and the log says why.
- From the review of 2026-12-23: a new camp could land on a wormhole the game keeps (the entity index leaves markers out), camps were added when the roads could not be read, a camp on an island was not counted for spacing, and a set piece's bare ground could be taken. All four are fixed and the test counts wormhole ends among the things on a tile.
- On the local dedicated server (build 768999) with the meme forced: one medium world with defaults, "4 camps became 20", and one with the live settings and Uncompromising Mode, two attempts, "1 camps became 5" in each; no Lua error, wormhole areas planned in all. Pictures of the villages from the saves: `tusk_village.png` beside the worlds' other pictures.
- Found on the way, not fixed here: in one Uncompromising Mode world (first build of the meme) the wormhole areas fell back to the game's wormholes ("no room for three ends" around five centres in that mod's Hooded Forest). The same save with the four new camps taken out fails the same way, so the camps are not the cause. It is the first such fallback in 36 attempts with that mod: its ferns, giant trees and canopy markers are not on the clutter list, so no wormhole fits among them, and a centre is not chosen elsewhere.

Not tested yet: played in game (five hunting parties in one place in winter, walking between the igloos).

## Plan: reject bad layouts

A server-side world-gen mod that scores each generated layout and rerolls bad ones. Vanilla content stays as it is; the mod only filters.

Sketch:

1. Wrap `forest_map.Generate`. After a successful generation, score the result (topology graph plus entity positions in `savedata`).
2. Below the threshold: retry inside the wrapper, without returning `nil`, because the outer loop allows only 5 tries. Each retry must call `WorldSim:ResetAll()` first, like `worldgen_main.lua` does between its own tries; otherwise the second story builds on top of the first one in the same simulator with the same task IDs. Keep the best result seen. After N tries, ship the best one instead of failing. Keeping "the best" means keeping its `savedata` after the reset, which needs checking (does `savedata` hold references into `WorldSim`?).
3. Log every attempt's score so we can tune the threshold from real data.

Candidate scores, none tested yet:

- Walking distance (over the topology graph, ignoring ocean) between key biome or setpiece pairs, compared with straight-line distance. A large ratio means a ring or a long detour.
- How many key features lie within X tiles of each candidate base area. Count areas with at least K features as hot spots and require at least M of them.
- Size of the longest stretch of filler nodes with no landmarks.

Open questions:

- Which features count as "interesting" and how much each weighs. Needs play data.
- Can `savedata` give positions for biomes, setpieces and ocean features before the world is saved, or does the mod have to rebuild them from the topology?
- How long does one generation take on typical dedicated-server hardware, including ARM boxes running the x86 server under an emulator? That sets how many rerolls are affordable.

## Observation log

Add dated entries: what the map looked like, where people based, what was too far, which seed or world if known.

- 2026-12-09: Starting notes (the problem section above). No specific worlds recorded yet.
- 2026-12-09: A medium world: Moon Quay sits alone in a map corner, far from the mainland. Prompted the ocean setpiece section.
- 2026-12-10: 19 medium worlds with `loop = "always"` on a local server: no whole-map ring, small enclosed lakes in 17, one lake big enough for Pearl in 2. Details in "Loops with landmarks inside".
