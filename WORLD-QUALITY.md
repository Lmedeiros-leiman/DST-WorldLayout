# What makes a good world

Working notes from the discussion between the server owner, Claude and Astra 6.3 (December 2026). Nothing here is built yet. The aim is to agree on what to measure before writing a tool, and on what to change in generation only after measuring.

Each point says who holds it. "Agreed" means all three.

## Why

The mod moves ocean pieces near land, but nothing measures whether a generated world is good to play. Land and caves come next, and we would be changing generation without a way to tell a better world from a worse one. The server's worlds are generated offline and the chosen one is copied to the live server, so a tool that scores and compares candidate worlds fits the existing workflow and needs no new engine hooks.

## The owner's rules

1. **No dead space.** Everywhere should have at least basic resources, or be on the way to a major location (Lunar Island, Pearl, the Waterlogged forest). The failure case: a map edge with a dozen beehives and nothing else. Once the hives are destroyed there is no reason to return.
2. **Wormholes should matter.** They make the world feel smaller. A wormhole that leads next door is wasted.
3. **Important things toward the middle.** Think of the map as rings: the starting biome is ring 0, each biome that splits off is the next ring. Set pieces and important biomes should sit in the middle rings, not the last one.

The rules are flexible; the owner said so.

## Where the council landed

### Dead space

- **Agreed:** the question behind the rule is right: after the first visit, what reason remains to return to a place?
- **Agreed:** counting "something on every tile" is the wrong score. It rewards piles of disposable loot and punishes open ground players build on and walk through.
- **Claude:** apply the rule to regions (the game's rooms), not tiles. A region is dead when it has no renewable value and is not on a route. The tool's main picture is the map with dead regions marked.
- **Astra:** sort what a place offers into four kinds: finite stock (gone once taken), renewable stock (regrows), recurring activity (seasonal creatures, bosses), progression value (matters once, at some stage).
- **Open:** how to class things players usually destroy. Astra counts a beehive as a seasonal bee source. Claude counts it as finite, with spider dens and boulders, because this group destroys them. Trees, grass, saplings, berry bushes, reeds, cactus and rabbit holes count as renewable either way.
- **Agreed:** "on the way" needs a real route. A place counts when stopping there adds little to a trip players make, from a plausible base to a major destination.
- **Limit (Astra):** a fresh save cannot show what players will deplete or where they will build. The tool estimates potential and must show its assumptions. Prefabs from other mods that the tool does not know are reported as unknown, not counted as useful or worthless.

### Wormholes

- **Found in the engine:** wormhole markers are linked two by two in creation order, with no distance check (`map/network.lua:901`, `SwapOutWormholeMarkers`). A save stores each wormhole's partner id, so pairs can be measured.
- **Astra's sample, not re-checked:** the 12 cached test worlds have four ordinary pairs each. Over those 48 pairs the ends are 37 to 337 tiles apart in a straight line, median about 127. No adjacent pair in this sample; 12 worlds cannot say how often one occurs.
- **Agreed:** measure a pair by how much it shortens useful trips, not by how far apart its ends are. Each use costs 15 sanity (`prefabs/wormhole.lua:45`), so a small saving is not worth taking.
- **Agreed:** score the network as a whole: what each pair adds once the others are counted, and which regions no wormhole serves.
- **Possible fix, not prototyped:** re-link the pairs after generation. The wormholes stay where they are; only their partners change. Risks: undoing links another mod set on purpose, touching the one-shot sanity wormholes (must be left alone), untested with Uncompromising Mode. Measure a larger batch of worlds before writing it.
- Vanilla caves have no ordinary wormhole network, so this is surface-only.

### Rings

- **Found in the engine:** the mainland is a tree of biomes (tasks). Generation starts from one task and attaches each further task to an earlier one that holds a key for it (`map/storygen.lua:493`, `LinkNodesByKeys`). So rings are real and can be computed from a save: the fewest task-to-task links from the task that holds the spawn portal.
- The saved `story_depth` is not the ring. It is the order tasks were added (1, 2, 3 and up).
- **Astra's sample, not re-checked:** in the 12 cached medium worlds the deepest mainland task is 4 to 7 rings out, not 2 to 3. Where things landed: Bee Queen ring 1 to 3, Pig King 2 to 4, Walrus Camps 2 to 5, Antlion 3 to 6, Dragonfly 3 to 7.
- **Agreed:** rings are not distance. After the tree is built the game spreads the biomes out, so two outer-ring biomes on different branches can be neighbours, and a ring-1 biome can be a long walk. Wormholes and roads bend it further.
- **Astra:** not everything belongs in the middle. Basic resources and early progression should be close; dangerous and late-game places can stay remote. Lunar Island, Pearl and other ocean content are outside the mainland tree and need their own measure.
- **Astra's version of the rule:** count rings as task links from the spawn's task. Favour worlds where basic resources and early progression are quick to reach from several good base regions. Let dangerous or late-game places stay remote where that suits them. Measure islands, boat routes, walking and wormhole travel separately.
- **Claude:** agrees, and would keep the owner's rule as a check: flag any important piece in the outermost ring, then look at its real travel distance before calling it a problem.
- **Ways to get a better ring layout, cheapest first (agreed):**
  1. Generate several worlds and pick one.
  2. Test the vanilla `branching` setting. On `most`, a new task attaches to the earliest eligible task, which should give fewer, wider rings. Not measured yet.
  3. Change how tasks attach. Highest cost and risk: it must keep the lock and key progression and work with Uncompromising Mode.

### Other things worth measuring

- **Several base regions, not the best one (Astra).** A great hub can hide a world where everywhere else is isolated.
- **Resource bottlenecks (Astra).** The trip to each basic need: grass, twigs, wood, stone, food, healing.
- **Hazards near likely bases and spawn routes (Astra).**
- **Roads (Claude).** The other thing that shrinks the map.
- **How central the spawn portal is (Claude).**
- **Boat-launch coasts facing Pearl, Lunar Island and the Waterlogged forest (Claude).**
- **Spacing of bosses and seasonal destinations (Claude):** Dragonfly, Bee Queen, the Antlion's oasis.
- **Cave entrance spread (Claude).** Matters once caves are in scope.
- **Later, not first:** seasonal coverage, sailing times.

## One score or many

- **Astra:** no single "goodness" number at first. Show candidate worlds side by side with layers and a few plain figures.
- **Claude:** keep a sortable rank, by dead area and worst trips, so 20 candidates have a viewing order. Always show the breakdown behind it.
- **Open:** the owner decides.

## First tool, as proposed

Read a save (tile map, entities, topology, roads) and report, for one world:

1. The region map with dead regions marked.
2. Rings: the ring of every task, and of each important piece.
3. Wormhole pairs: where each leads and the walking distance it saves.
4. Trips from candidate base regions to basic resources and major locations, with the route drawn.

No seasons and no sailing times in the first version. The 12 cached saves in `~/.cache/dsttest/out/` are enough to try it on.

## Open questions for the owner

1. Is "dead region" (no renewable value, not on a route) a fair version of the no-dead-space rule?
2. Which places does the group return to? That list decides what counts as a major location.
3. Which places should stay remote on purpose?
4. A ranked list of worlds, or maps to compare by eye?

## Not in scope

- Frostjaw: it is placed at runtime, not at world generation ([RESEARCH.md](RESEARCH.md)).
- Moving finished biomes after generation.
- More ocean content.
