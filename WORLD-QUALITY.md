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

## Where the group bases, and what that means for the layout

**Owner:** the group bases in safe places where the surrounding area is a net positive or neutral. Being next to a particular set piece is not required, but Pig King with a good wormhole nearby usually makes a decent spot.

**Scrapped for now (owner, 2026-12-14):** putting basic resources at the edges and set pieces in the centre. The edge would not refill: `basicresource_regrowth` only puts grass, saplings, berry bushes and flint back within 60 units of a player spawn point (server repo, `docs/research/worldgen-layout.md`), so anything dug up at the edge is gone.

**What the community says (web research by an Opus agent, 2026-12-14).** Sources are mostly Steam discussion threads and the dontstarve.wiki.gg guides, 2017 to 2023. Reddit and the Klei forums could not be opened, so this is a partial picture, and opinions vary by character and play style.

- Most agreed: base central to the fixed landmarks visited often, about the same distance to each. Named most: Pig King, the Oasis, beefalo, the big swamp.
- Fixed resources count more than movable ones. Reeds, cactus, rabbit holes and Pig King cannot be moved; most other things can be replanted at base.
- Also named: where several biomes meet, near a cave entrance, near a road, next to (not inside) a swamp, the Oasis for summer.
- Avoided: meteor fields, MacTusk camps, the coast (wasted walking, blocks expansion), deep forest, ponds (frogs), sinkholes (bats).
- Wormholes: players check where they lead before choosing a spot, and base near one that reaches a far resource.
- Whole maps: players dislike "spaghetti" maps with thin branches and inland water with nothing in it, and want chunky, rounded biomes. The Oasis is often called too far from everything.
- Disputed: Pig King (popular, also called overrated), beefalo (protection, also called a trap), the Oasis, the spawn portal.
- Uncompromising Mode: almost no community advice found. Its wiki says trapdoor spiders live in savanna, which weakens the beefalo advice, and the Hooded Forest is a viable summer base.

This matches the owner's description: the community also picks a base by the whole area and by wormholes, not by one set piece.

## Scoring biomes before the map exists

**Owner's idea:** rank the biomes and terrain kinds, so a world can be scored from what it was given before any land is placed. An empty forest might be 1 or -1, a mandrake forest with a MacTusk camp a 3.

**How the game builds a world, from the scripts** (`map/tasksets/forest.lua`, `map/tasks/forest.lua`, `map/rooms/forest/`):

- A world is a list of tasks (biomes). The default surface has 10 mainland tasks and 5 Lunar Island tasks that are always there, plus 5 picked at random from 10 optional ones.
- Each task is a list of rooms, some with a random count ("Forest x2-4"). A room is a patch of one turf with its own contents: fixed counts, set pieces, and things scattered by density.
- Some pieces are not part of any room. The 8 wormholes, 10 cave entrances and 2 Touch Stones are dropped into tasks picked at random from a list.
- Other mods add tasks and rooms. The 12 test worlds have 18 rooms the game scripts do not define, most from Uncompromising Mode (the Hooded Forest's `GiantTrees` rooms, rice patches and others).

**What this means (Claude):** most of a world's biome score is the same in every world, because the 15 required tasks never change. What differs between worlds is which 5 optional tasks were picked, the random room counts, where the loose pieces landed, and what other mods added. A biome score is good for comparing those, and for rating a place on the map. It cannot say whether the biomes are well arranged; that is what rings, trips and wormholes measure.

**First draft, built:** [BIOMES.md](BIOMES.md) lists all 129 surface rooms and 74 tasks from the game scripts with what each holds, a draft score, and how many of the 12 test worlds had it. `tools/biomes.py` writes it from `tools/biome-points.tsv`, the table that says what each thing is worth. The draft rule:

| Kind | Points | Examples |
|---|---|---|
| Landmark | 2 each | Pig King, MacTusk camp, mandrake, Dragonfly, Oasis, Bee Queen |
| Fixed renewable (can't be moved to base) | 1 each | reeds, cactus, rabbit holes, ponds, beefalo, mushrooms |
| Basic resources | 1 for the room when they cover 1% of it or more | grass, saplings, trees, boulders, flint |
| Hazard | -1 for the room | spider dens, killer bees, tentacles, clockworks |

Kinds are counted once, so ten spider dens cost the same as one.

**How the draft compares with the owner's examples:** a plain forest room scores 2 (trees and mushrooms), the mandrake room 3, a MacTusk camp on savanna 2 (2 for the camp, 1 for basics, -1 for the hazard), the graveyard 0, a spider village 0.

**Known problems with the draft (Claude):**

- Fixed things stack too easily. The deciduous background room scores 6 with no landmark, the same as the hot springs.
- Hazards are one flat -1. A room of tentacles and a room with one spider den lose the same.
- Rooms from other mods are not scored; their definitions have to be read from those mods.
- The task score adds its rooms at their highest count, so big tasks win by size.
- The points are a first guess. They are the owner's to set.

**Astra's view (given without seeing the draft):**

- A room score is sound as an estimate of what a world was set up to hold. It cannot promise the contents placed, or say where rooms land, how big they are or how far apart. Compare the estimate with the real entities after generation.
- Two scores per room, not one: usefulness 0 to 4 and hazard 0 to 3. Danger is kept visible on its own, because a dangerous place can also be worth visiting. Zero usefulness means ordinary ground or route space, not "bad".
- Keep the kinds of value apart, so a one-time find and a MacTusk camp that returns every winter do not look the same.
- Repeated copies of a room count for less each time, and a unique feature is credited once.
- A mod room with unknown contents is "unscored", never zero.
- Roll up without a plain total: per task, the median usefulness and the share of zero rooms; per world, the share of rooms with useful content, the low end, and a separate list of unique attractions. A total lets one great room hide many dull ones.
- Score the background rooms and the pieces dropped into tasks too, not only the named rooms.

**Where the draft and Astra differ:** the draft uses one number with a flat -1 for hazards and adds rooms up; Astra wants hazard as its own number and no totals. Both agree that mod rooms stay unscored and that this measures content, not arrangement. Claude sides with Astra on splitting hazard out and on the roll-up, which also fixes two of the draft's known problems. Owner to decide.

## The base-anywhere rule

**Owner (2026-12-14):** a good world is one where any location picked for a base has at least something going. Clearing space is easy, so an empty lot is bad generation. A dangerous place you can base in is not the same as a boring one, and a zero cannot stand for both. Neighbours matter: Dragonfly next to Pig King, or ponds for characters who can farm frogs.

**Agreed:**

- Open ground is not worth points. Astra withdrew its earlier position: space to build is a condition for basing somewhere, not a reason to.
- Two numbers, interest and danger. Boring is low on both. Hostile things that can be farmed (frogs, MacTusk, Dragonfly) earn interest; danger records what threatens a base standing there.
- Measure spots on the finished map by what is within reach of them, not rooms on their own. A spot between two rooms sees both, which is how neighbouring features get counted.
- Report the share of spots with nothing going, the low end, and a map of them, so good areas cannot hide dull ones.

**Not agreed:**

| | Claude | Astra |
|---|---|---|
| Which spots | Every land spot, as the owner said | Only plausible base sites; not forced set pieces or places nobody would settle |
| Neighbouring features | No special rule; both are in reach of the same spot | A capped bonus when features complement each other, without counting them twice |
| Characters | Not modelled; tag things like ponds "needs fighting" | Selectable character or party profiles, plus a general one |
| Reach | One distance, about a screen and a half, tuned on real maps | Two walking distances, about 20 tiles (short walk) and 60 (local outing) |
| "Something going" | Any distinct kind of resource, landmark, creature or wormhole | More than starter resources: a real renewable supply, seasonal activity, encounter, progression reward or travel link |

**Also raised:** a map where every spot has the same things in reach passes the test and is still dull, so the report should show how much neighbourhoods differ (Claude). Walking reach is measured along walkable ground; boats and wormholes are shown separately (Astra).

## One score or many

- **Astra:** no single "goodness" number at first. Show candidate worlds side by side with layers and a few plain figures.
- **Claude:** keep a sortable rank, by dead area and worst trips, so 20 candidates have a viewing order. Always show the breakdown behind it.
- **Owner:** both. Judging a world is done by eye today and that is the best available, so the maps stay; a ranked list on top is wanted.
- **Claude:** check the rank against the eye. The owner rates a handful of worlds by looking at the maps, and the rank has to put them in about the same order before it is trusted.

## First tool, as proposed

Read a save (tile map, entities, topology, roads) and report, for one world:

1. The region map with dead regions marked.
2. Rings: the ring of every task, and of each important piece.
3. Wormhole pairs: where each leads and the walking distance it saves.
4. Trips from candidate base regions to basic resources and major locations, with the route drawn.

No seasons and no sailing times in the first version. The 12 cached saves in `~/.cache/dsttest/out/` are enough to try it on.

## Owner's answers (2026-12-14)

1. "Dead region" (no renewable value, not on a route) is a fair version of the no-dead-space rule.
2. The group returns to its base. See "Where the group bases" above.
3. What should stay remote: undecided. Probably destructive set pieces and ones that cannot be based next to.
4. Both a ranked list and maps.
5. On changing how tasks attach, the riskiest way to get a better layout: the owner is willing to take that risk if it pays off. It stays last in order, after measuring and after `branching`, but it is not ruled out.

## Still open

- Which set pieces count as destructive or impossible to base next to. Needs a list.
- How to class things players usually destroy (beehives, spider dens).
- Whether the edge refills under the centre and edge proposal.
- What counts as a safe base area: which hazards, at what distance.

## Not in scope

- Frostjaw: it is placed at runtime, not at world generation ([RESEARCH.md](RESEARCH.md)).
- Moving finished biomes after generation.
- More ocean content.
