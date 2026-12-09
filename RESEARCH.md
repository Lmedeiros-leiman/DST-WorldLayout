# World layout research

Rolling notes on getting consistently good world layouts for multiplayer servers. Add observations from play to the log at the bottom; move anything settled into the sections above it.

## The problem

A "bad world" is one where the useful parts of the map are too far apart:

- **Whole-map donut.** The overworld forms one big ring around an impassable middle. Players base on one half and have to walk around to reach the other half. Boats help across small gaps, but rowing the whole radius is not a fix.
- **Dead filler.** Interesting biomes sit far from each other, and the land between them is plain grass or forest with no landmarks.

The goal: every world has a few hot spots where several useful biomes, setpieces or ocean features sit close together, so most base spots have something worth having nearby.

Donuts are fine when they're local. Forest and savanna ringing each other is OK. It's better when the hole is only a thin river, or when something useful sits inside the ring (Pearl's island, waterlogged forest, salt formations).

## What the game scripts show

Source: the game's `scripts/` (read from the [taichunmin mirror](https://github.com/taichunmin/dont-starve-together-game-scripts)). Recheck against the installed server's `scripts.zip` after game updates.

- **The `loop` setting can close the mainland into a ring.** At the end of `Story:GenerateNodesForRegion` in `map/storygen.lua`, the game calls `SeperateStoryByBlanks(entranceNode, finalNode)`, which places an impassable blank between a region's first and last task and closes the ring. `map/forest_map.lua` maps `loop` to `loop_percent`: `never` 0, `default` nil (which falls back to a 50% chance), `always` 1.0. It runs once per region: the mainland, and also Lunar Island (`AddRegionsToMainland` calls the same function), so `"never"` removes the ring closure there too.
- **Local donuts are separate.** Tasks with `make_loop` loop inside themselves (`task_node:MakeLoop()`), and `island_percent` can cut single tasks off with blanks. `loop = "never"` doesn't touch either. It removes one graph operation; it doesn't guarantee the final coastline can never wrap into a ring by chance.
- **`branching`** picks which earlier task a new task hangs off. The forest's `layout_mode` (`map/locations.lua`) is `LinkNodesByKeys` (`map/storygen.lua`), where `default` and `random` both pick a random eligible parent, `most` the one added earliest, `least` the one added latest, `never` the end of the chain (one long line). Round-robin applies only to `RestrictNodesByKey` (Lunar Island). `story_depth` is insertion order, not distance from spawn, so `most` is not guaranteed to cluster things near the start. Worth testing, not worth assuming.
- **`world_size`** sets the minimum map dimension: small 50, medium 400, default (large) 425, huge 450. Medium is about 6% shorter per side than default, about 11% less area.
- **Retry hook for rerolling.** `worldgen_main.lua` calls `forest_map.Generate(...)` up to 5 times while it returns `nil`, then gives up and world generation fails. `forest_map` is a module table (`return { Generate = Generate, ... }`) and mods load before generation (`ModManager:LoadMods(true)`), so a worldgen mod can wrap `Generate`. Not tested yet.

## Vanilla settings that help

These take effect only when a world is generated; existing saves keep their layout.

- **Forest: `loop = "never"`.** Removes the 50% chance of a ring closing the mainland and Lunar Island. Local loops stay.
- **Caves: keep `loop` at vanilla.** Caves run edge to edge by design, and the Lazy Explorer covers the distance once players reach the Ruins.
- **Caves: more basic resources.** One step up, `default` to `often`, for `grass`, `sapling`, `trees`, `mushtree`, `flower_cave` and `berrybush`. `often` multiplies those prefabs' world-gen spawn amount by 1.5 (`MULTIPLY` in `map/forest_map.lua`). Each setting covers a prefab group (`TRANSLATE_TO_PREFABS`): `grass` includes grass gekkos, `sapling` includes twiggy trees and loose twigs, `trees` is evergreens, sparse evergreens, birchnut and marsh trees, `mushtree` is all mushroom trees including moon ones, `flower_cave` is the single, double and triple light flowers.

Not checked yet: whether other world-gen mods override `loop` or add their own blanks.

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
