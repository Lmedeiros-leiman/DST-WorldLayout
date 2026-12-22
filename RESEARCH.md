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
- Footprints: `GetLayoutSize` is the layout's tile side, and the checked square adds `min_dist_from_land` on each side. Moon Quay is 36 tiles (46 checked, margin 5 from the default in `map/ocean_gen_config.lua`), the small Moon Quay 27 (37), Pearl's island 20 (20, margin 0 in `map/layouts.lua`), the Giant Whirlpool 10 (20, margin 5 in `map/layouts.lua`). Crab King is the `OceanSwell` room's piece, so it already sits closer in.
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

Removed before the first upload (2026-12-13). With it on, a client joining a local server crashed: `forest_network` deserialization errors, then `uiclock.lua:257` (invalid number of time segs), seen once on Dec 13 and twice on Dec 10. Suspected cause, not confirmed by an A/B join: the master names server mods from the enabled list (which the wrapper edits), the client from `TheNet:GetServerModNames()`, and every networked entity carries one `net_smallbytearray` per server mod, so a missing mod would shift decoding. The mod is now an ordinary visible Workshop mod with no `modmain.lua`. What follows is the record of how the option worked.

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
- **Winona.** With `winona_charlie_2`, a wormhole she has inspected lets her jump from the map (`JUMPIN_MAP`, `DoCharlieResidueMapAction` in `actions.lua`): the entrance must be active, but the exit is any entity tagged `wormhole` near the point she picked, enabled or not. So a shut wormhole also loses its `wormhole` tag. Nothing else reads that tag (it is set in `prefabs/wormhole.lua`; the map picker looks for the `wormholetrackericon` icon). With no tagged exit near the point she jumps and lands at her own wormhole.
- Tentacle pillars use the same teleporter component, but they are `tentacle_pillar`, not tagged `wormhole`, and stand in the caves.

What `modmain.lua` does with that: on `ms_wagpunk_barrier_isactive` with the barrier up, every `wormhole` within 42 units of the arena's centre that is inside the arena or within 4 units of its wall (a player walks to within `ARRIVE_STEP` 0.15 plus both physics radii, 1 for the wormhole and 0.5 for a player, about 1.7 units of a wormhole's centre to jump in: `components/locomotor.lua`) is shut together with its other end: `SetEnabled(false)`, the `wormhole` tag removed, `closing` played if it was open. A wormhole something else had already disabled stays disabled afterwards, but it loses the `wormhole` tag for the fight like the others (the map jump doesn't ask whether its exit is enabled), and its other end still shuts, because it still leads in. A map jump whose exit was picked just before the barrier went up still holds that exit when its animation ends, and `Teleporter:UseTemporaryExit` checks only the entrance; so `modmain.lua` wraps that function and refuses an exit it has shut, which sends the player to `jumpout` at the entrance (`SGwilson.lua`). Both came from the review of 2026-12-21. When the barrier comes down the wormholes this shut open again, and one with a player already beside it plays `opening` (otherwise only a player coming near opens it).

Alternatives considered: a wormhole that spits the player back out where they jumped in (`UseTemporaryExit` with itself) costs 15 sanity for nothing and looks like a bug; using `IsTeleportingPermittedFromPointToPoint` in the jump would let players jump in and land back where they started at the last frame, with the wormhole still open and inviting; keeping the island wormhole off Pearl's island at generation would drop a third of the islands from the feature and do nothing for worlds already made. Shutting uses only states and tags the wormhole already has, so clients need nothing.

Test results (2026-12-21): `test/arena_wormhole_offline.lua` loads `modmain.lua` with only the globals `mods.lua` (`CreateEnvironment`) gives a mod, the game's `class.lua`, `components/teleporter.lua` and `components/wagpunk_floor_helper.lua`, and stand-ins for the world, the map calls and the wormholes; its 19 checks pass. It caught nothing the first time because it let `modmain.lua` see all of Lua's globals; the server then failed on `next`, which mods don't get, and the test now gives only the mod globals (with `next` put back it fails). On the local dedicated server (build 765779, a W1 copy with a throwaway second mod that, after the world loaded, raised the barrier, gave the arena a place around the first wormhole a frame later and lowered the barrier): `modmain.lua` loaded, the two ends of that pair shut a frame after the barrier (tags `teleporter` and `wormhole` gone, `IsActive` false), the other 10 wormholes stayed active, both opened again when the barrier came down, and no Lua error.

Not seen in a real fight: the barrier going up and down with players, a player standing at the wormhole when it shuts, a Winona map jump to it. A player who jumped in just before the shut still arrives (the move happens at the jump), and the far wormhole opens for that arrival (`OnActivateByOther`) and closes a moment later once they walk away, but can't be jumped into in between.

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
