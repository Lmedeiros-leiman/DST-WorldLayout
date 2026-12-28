-- Land placement: the swamp's zones, the killer bees' corner, wormhole areas, the rare island wormhole, goose nests spread out.
--
-- Vanilla drops 8 wormholes into random biomes and links them two by two in the order they were
-- made, so where a wormhole leads is luck: most worlds have one place where several of them
-- meet, or none. This replaces them with 12 wormholes in four areas, every area linked to the
-- other three, so each area has three wormholes leading to three different parts of the map.
-- An area is not marked and has no visible centre: its three ends sit at uneven distances
-- (about 6 to 46 walking tiles from a point nobody sees), each in another biome and on turf of
-- another colour where that can be had, and away from the wormholes of the other areas, so two
-- areas don't run into one place with six wormholes.
--
-- How: the game turns "wormhole_MARKER" entities into linked wormholes in
-- Graph:SwapOutWormholeMarkers, at the very end of world generation, two by two in list order.
-- By then every tile and every entity is known. This file replaces the marker list there and
-- lets the original function do the linking. If anything doesn't fit (too little land, no room
-- for an end), the game's own markers are kept untouched.
--
-- Rare island wormhole: in one world in a hundred, one of those pairs keeps one end and has the
-- other moved to Moon Quay (on the island's ground, never a dock), Pearl's island or the main
-- Lunar Island.
--
-- Goose nests: the game drops one nest set piece into each of several biomes, and some worlds
-- also get a breeding ground with four nests in one room, so some ends of the map have two or
-- three nests (or a nest beside a MacTusk camp) and others nothing. A nest with another nest
-- or a MacTusk camp within NEST_GAP tiles moves to the land farthest from every landmark,
-- camp and other nest: a reason to go back there each spring. A nest only goes onto NEST_GROUND
-- in a biome that has a fair share of it, so never into a desert or a swamp, nor onto the patch
-- of grass inside one. Of two nests the one with a pond beside it (a set piece,
-- static_layouts/moose_nest.lua) is the one that stays.
--
-- The swamp's zones: the game scatters the swamp's things evenly over all of it, so the edge of
-- a swamp is as deadly as its middle and there is no reason to go deeper. The same things are
-- put in three zones instead: marsh trees and spiky bushes along the edges, merm houses and
-- spider dens in groups beside each other further in, tentacles and reeds in the middle. A
-- swamp that is the way from one part of the mainland to another also gets trees and bushes
-- along the way through, and its tentacles keep off it. Nothing is added or taken away, and
-- set pieces in the swamp are left as they are. This runs before the wormholes and nests, so
-- they are planned around where the tentacles, merms and spiders end up.
--
-- The killer bees: the game always puts the field of killer bee hives of the biome "Killer bees!" at
-- the way in, so whoever goes through walks between them. In half of the worlds (by the seed) the
-- hives of the biome are gathered in one corner instead, far from every way in and from the way
-- through, and the bee hives, flowers and grass of that corner take their places. This runs before
-- the roads, which may then go through the biome and keep out of the corner.
--
-- The roads (roads.lua): the game's roads are a dozen loose lines, most of them ending nowhere.
-- They are joined into one network first, so the swamp, the wormholes and the nests are planned
-- around the new roads; once the wormhole areas are known, a road is led to each of them. The
-- game saves its own list of roads after all this, so the new list is put in the save there.

local G = GLOBAL

local WORMHOLES = GetModConfigData("wormhole_areas")
local ISLAND = GetModConfigData("island_wormhole") or 0   -- 0 never, 1 one world in 100, 100 always
local NESTS = GetModConfigData("spread_nests")
local SWAMP = GetModConfigData("swamp_zones")
local BEES = GetModConfigData("killer_bees") or 0      -- worlds in 100 with the killer bees on one side of their biome
local TUSKS = GetModConfigData("tusk_overpopulation") or 0   -- 0 never, 1 one world in 100, 100 always
local DEBUG = GetModConfigData("debug_map")
local ROAD = GetModConfigData("roads")
local TUMBLE = GetModConfigData("tumbleweed_min") or 0   -- tumbleweed spawners a world has at the least; 0: as the game made it
if not (WORMHOLES or NESTS or SWAMP or ROAD or TUMBLE > 0 or TUSKS > 0 or BEES > 0) then
    return
end
-- The game loads map/network (the Graph class) only when generation starts, after mods.
G.pcall(G.require, "map/network")
local Graph = G.rawget(G, "Graph")
if Graph == nil or Graph.SwapOutWormholeMarkers == nil then
    print("[WorldLayout] land placement off: the game's wormhole linking was not found")
    return
end

modimport("roads.lua")
-- How the roads are rewritten, one of ROADS.STYLES (roads.lua): the option names one, or "mix", which
-- gives each world one of ROAD_MIX by its seed, with these chances in 100. A file that sets a world's
-- theme can set ROAD_STYLE before this one is loaded, and then that one counts.
local ROAD_MIX = { { "joined", 75 }, { "rings", 15 }, { "vanilla", 10 } }
local STYLE = ROAD_STYLE or (type(ROAD) == "string" and ROAD ~= "mix" and ROAD) or "joined"

local AREAS = 4
-- walking tiles between two area centres; the next value is tried when four don't fit. An end
-- stands up to 46 (62 at the widest) from its centre, so centres under about 110 apart can
-- have their ends side by side.
local APART = { 70, 50, 35 }
local BANDS = { { 6, 14 }, { 16, 30 }, { 30, 46 } }  -- walking tiles from an area's centre to each of its ends
local END_GAP = 14         -- tiles between any two wormhole ends
-- tiles between an end and the ends of the other areas: the first that can be had with a spot
-- 3 tiles inland, else END_GAP. Two areas side by side read as one place with six wormholes.
local AREA_GAP = { 45, 30 }
-- What an end is looked for, best first: { other ground than the area's earlier ends (2: another
-- biome and turf of another colour, 1: another biome, 0: any), tiles from the water, tiles from
-- the area's other ends in the same biome }. Half of a mainland lies within 5 tiles of water, so
-- "inland" can't ask for much.
local WANTS = { { 2, 6, 0 }, { 2, 3, 0 }, { 1, 6, 0 }, { 1, 3, 0 },
    { 0, 6, 30 }, { 0, 3, 30 }, { 0, 3, 0 }, { 0, 0, 0 } }
local PATCH = 2            -- "in another biome" means that biome on every tile this far around, not its edge
local BASE_SAFE = 15       -- walking tiles from a dangerous thing: an area centre and its ends
local END_SAFE = 8         -- the same for a goose nest that moves, and tiles for the island end on Lunar Island
local BOSS_CLEAR = 35      -- walking tiles from the worst dangers to an area centre
local WALRUS_CLEAR = 20    -- tiles from a MacTusk camp to an end: the hunting party wanders 40 units (10 tiles) from the
                           -- camp and goes after a player within 40 of it (brains/walrusbrain.lua: MAX_WANDER_DIST,
                           -- MAX_PLAYER_STALK_DISTANCE)
local METEOR_REACH = 18    -- tiles from a meteor spawner's tile: showers reach 67 units, 16.75 tiles
                           -- (components/meteorshower.lua: METEOR_SHOWER_SPAWN_RADIUS 60 plus up to 7), and the tile is rounded
local TALLBIRD_CLEAR = 5   -- tiles from a tallbird nest: the bird defends 12 units around it, 16 in spring
local OTHER_MIN = 22       -- an end moved to another biome: at least this far from the area's centre
local OTHER_REACH = 110    -- and at most this many walking tiles from it
local OTHER_POOL = 60      -- it is picked among this many spots nearest to where it stood
local ISLAND_CHANCE = 0.01
-- MacTusk overpopulation, a meme world: every camp the game made becomes a village of camps
local TUSK_CHANCE = 0.01
local TUSK_TIMES = 5         -- camps afterwards for each camp the game made
local TUSK_NEAR = { 2, 4 }   -- tiles from the game's camp to a new one
local TUSK_WIDE = 8          -- and this far when there is no room that close
local TUSK_APART = 2         -- tiles between two camps: an igloo is 1.5 tiles wide, so one can walk between them
local LATER_CLEAR = 6      -- world units from the island wormhole to the edge of anything the game builds on an island later
local NEST_GAP = { 40, 30, 20 }  -- tiles: a nest with another nest or a MacTusk camp nearer than the first moves; where it
                                 -- goes it keeps the first from them all, or the next when there is no such place
local NEST_POND = 6        -- world units: a nest with a pond this near is a set piece (the layout puts it 5 away)
local ROAD_CLEAR = 2       -- tiles kept free on each side of a road's line (the drawn road curves between its points)
local NEST_GROUND = { "GRASS", "FOREST", "DECIDUOUS" }
local NEST_SHARE = 0.10    -- and only in a biome with this much of its land on such turf: not the grass around the Oasis
                           -- (measured: the two deserts 0 to 5%, the savannas 6 to 32%, forests and grasslands 58% up)
local NEST_WORMHOLE = 15   -- tiles from a moved nest to a wormhole
local NEST_EMPTY = 70      -- walking tiles: suitable land this far from every landmark, camp and nest is empty, and
local NEST_FILL = 2        -- up to this many nests that are not crowded move to fill it,
local NEST_SPARE = 35      -- each one a nest with a landmark, a camp or another nest within this many tiles
local RETRIES = 4          -- area centres given up on (no room for their ends) before the game's wormholes are kept
local BAN = 15             -- tiles around such a centre that the next try leaves out
local SNAP = 6             -- tiles: an entity standing on water counts from the land this close to it

-- The swamp's zones
-- Tumbleweed spawners: map/rooms/forest/DLCrooms.lua gives them to these rooms of the Dragonfly's desert (the task
-- "Badlands"), by chance: 2 to 16 a world on 42 worlds, half of them with 6 or fewer. Each keeps 4 to 7 tumbleweeds.
local TUMBLE_TASK = "Badlands"
local TUMBLE_ROOMS = { BGBadlands = true, Badlands = true, BuzzardyBadlands = true }
local TUMBLE_GAP = 12      -- tiles from an added spawner to every other, where the desert has the room
local BEE = {
    TASK = "Killer bees!",   -- the biome (map/tasks/dst_tasks_forestworld.lua): rooms Waspnests, FlowerPatch and Forest
    GAPS = { 14, 11, 8 },    -- walking tiles from the corner to the ways in and the way through: the first that can be had
    ROOM = 12,               -- free tiles of the corner for each hive; the game's own field has about 20
    APART = 2,               -- tiles between two hives (a hive rules out 9 tiles, fewer than ROOM: they always fit)
    ROAD = 4,                -- tiles from the corner to a road the game made, whose line can be anywhere on its tiles
    CLEAR = 8,               -- tiles from the corner to a landmark, a sinkhole or a wormhole
    GRASS = 6,               -- a corner all on grass turf counts as this many tiles further away than one in the trees
}
local SWAMP_TASK = "Squeltch"   -- the swamp is this task (map/tasks/forest.lua); its rooms are all marsh turf
-- what is rearranged: everything else in the swamp stays where it is
local SWAMP_THINGS = { "marsh_tree", "marsh_bush", "tentacle", "reeds", "pond_mos", "mermhouse", "spiderden" }
-- what marks a set piece when it stands off its tile's centre: those, and the pond of a rotted base
local SWAMP_SET = { "marsh_tree", "marsh_bush", "tentacle", "reeds", "pond_mos", "mermhouse", "spiderden", "pond" }
local SWAMP_MIN = 600      -- tiles: a smaller swamp is left as the game made it
local ZONE_EDGE = 0.38     -- share of the swamp's tiles in the edge zone, counted from its border inwards,
local ZONE_MIDDLE = 0.30   -- and in the middle zone; the rest is the centre
local EDGE_DEEP = 3        -- walking tiles: the edge zone is at least this deep, so a tentacle (reach 1 tile), a merm
                           -- house or a spider den is never nearer than this to the swamp's border or the way through,
local MIDDLE_DEEP = 2      -- and the middle zone this deep
local ZONE_FUZZ = 2        -- tiles: a zone's border is a band this wide on each side of its line, where a tile falls
                           -- to either zone by chance, the likelier the nearer. The first EDGE_DEEP tiles stay edge.
local SIDE_REACH = 30      -- walking tiles outside the swamp: ways in this near each other are one side of it
local SIDE_MIN = 3         -- tiles: a narrower way in is not counted,
local SIDE_LAND = 100      -- nor one from less land than this (other turf inside the swamp, under a set piece)
local WAY_GAP = 6          -- walking tiles from the way through to a merm house or a spider den
local SET_PIECE_KEEP = 2   -- tiles around a set piece's marsh tree, tentacle and the like, and
local GROUND_KEEP = 1      -- around a set piece's bare ground: nothing there is moved, nothing is moved there
local BIG_GAP = 3          -- tiles between two of: ponds, merm houses, spider dens
local EDGE_SHARE = 0.8     -- of the marsh trees and of the spiky bushes: this share stands in the edge zone
local CENTRE_SHARE = 0.75  -- of the tentacles: this share stands in the centre, the rest in the middle zone
local MERM_GROUP = 4       -- merm houses in one group,
local SPIDER_GROUP = 3     -- spider dens in one
local RIVALS = { 6, 9 }    -- tiles between a merm group and the spider group beside it
local GROUP_ROOM = { 40, 20, 1 }   -- a group's centre has this many free tiles among the 81 around it: the first that can be had
local GROUP_REACH = 3      -- tiles from a group's centre to a house or den of it
local REED_BED = 3         -- the reeds stand on the deepest tiles of the centre, this many tiles to each reed

-- what a spot may be cleared of: plants and loose things that grow or lie everywhere. Anything
-- else within two tiles rules the spot out.
local CLUTTER = {}
for _, p in ipairs({
    "evergreen", "evergreen_sparse", "evergreen_normal", "evergreen_tall", "evergreen_short", "deciduoustree",
    "twiggytree", "marsh_tree", "grass", "sapling", "twigs", "flint", "rocks", "cutgrass", "flower", "flower_evil",
    "berrybush", "berrybush2", "berrybush_juicy", "marsh_bush", "fireflies", "red_mushroom", "green_mushroom",
    "blue_mushroom", "carrot_planted", "cactus", "oasis_cactus", "houndbone", "rock1", "rock2", "rock_flintless",
    "rock_moon", "rock_ice", "goldnugget", "succulent_plant", "marbletree", "burntground_faded", "scorchedground",
    "driftwood_log", "driftwood_small1", "driftwood_small2", "seashell", "moon_tree", "sapling_moon",
    "rock_avocado_bush", "moonglass_rock", "bullkelp_beachedroot", "dead_sea_bones",
    "hooded_fern",   -- Uncompromising Mode: the Hooded Forest's undergrowth
}) do CLUTTER[p] = true end

-- dangers a base (and a wormhole end) keeps away from, and the worst of them
local DANGER = { "wasphive", "spiderden", "moonspiderden", "mermhouse", "tentacle", "knight", "bishop", "rook",
    "moose_nesting_ground", "houndmound", "walrus_camp", "dragonfly_spawner",
    "worldgen_chesspieces",   -- extra chess pieces (world setting), not yet turned into knights, bishops and rooks
    -- Uncompromising Mode
    "um_scorpionhole", "hoodedtrapdoor", "trapdoorspawner", "snapdragon", "giant_tree_infested", "widowwebspawner" }
local BOSS = { "houndmound", "walrus_camp", "dragonfly_spawner", "widowwebspawner" }

-- places players travel to; areas are put where they cut the most walking to these. One entry
-- is one destination: prefabs listed together count once, by whichever stands nearest.
local LANDMARKS = { { "pigking" }, { "oasislake" }, { "antlion_spawner" }, { "moonbase" }, { "critterlab" },
    { "statueglommer" }, { "resurrectionstone" }, { "mandrake_planted" },
    { "sculpture_rook", "sculpture_knight", "sculpture_bishop" }, { "terrariumchest" }, { "charlie_stage_post" },
    { "junk_pile_big" }, { "statueharp_hedgespawner" }, { "beequeenhive" }, { "dragonfly_spawner" },
    { "storage_robot" }, { "balatro_machine" }, { "multiplayer_portal" },
    -- Uncompromising Mode
    { "widowwebspawner" }, { "veteranshrine" }, { "wixie_clock", "wixie_piano", "wixie_wardrobe" } }

-- where a road's loose end may lead: the landmarks, and these
local PLACES = { "cave_entrance", "pighouse", "walrus_camp", "gravestone" }
-- what a loop of the rings bends in to, the first of these that stands in its biome
local BENDS = { { "pigking" }, { "beequeenhive" }, { "statueglommer" }, { "dragonfly_spawner" }, { "critterlab" }, { "moonbase" },
    { "junk_pile_big" }, { "charlie_stage_post" }, { "statueharp_hedgespawner" }, { "resurrectionstone" } }

local LOOP_NEAR = 7        -- tiles: a loop of the rings with a wormhole this near has one beside it

local LINKS = { { 1, 2 }, { 1, 3 }, { 1, 4 }, { 2, 3 }, { 2, 4 }, { 3, 4 } }

local function log(...)
    print("[WorldLayout] " .. string.format(...))
end

-- own random numbers, from the world's seed: the same seed gives the same layout, and the game's
-- own random stream is left as it was
local function make_rng(seed)
    local s = (math.floor(math.abs(seed)) % 2147483646) + 1
    for _ = 1, 4 do s = (s * 48271) % 2147483647 end
    return function(n)
        s = (s * 48271) % 2147483647
        local u = (s - 1) / 2147483646
        if n then return math.min(n, math.floor(u * n) + 1) end
        return u
    end
end

---------------------------------------------------------------------------
-- The finished map
---------------------------------------------------------------------------

-- Tiles holding something that must not be built over (m.hard), anything at all (m.any), and
-- where each prefab stands (m.at). Read again after things were moved.
local function index_entities(m, entities)
    local w, h = m.w, m.h
    local hard, any, at = {}, {}, {}
    for prefab, list in pairs(entities) do
        if type(list) == "table" and prefab ~= "wormhole_MARKER" then
            local tiles = {}
            for _, e in ipairs(list) do
                if type(e) == "table" and e.x and e.z then
                    local tx = math.floor(e.x / 4 + w / 2 + 0.5)
                    local ty = math.floor(e.z / 4 + h / 2 + 0.5)
                    if tx >= 0 and tx < w and ty >= 0 and ty < h then
                        tiles[#tiles + 1] = ty * w + tx
                        any[ty * w + tx] = true
                        if not CLUTTER[prefab] then hard[ty * w + tx] = true end
                    end
                end
            end
            at[prefab] = tiles
        end
    end
    m.hard, m.any, m.at = hard, any, at
end

local function read_map(entities, w, h)
    local ws = G.WorldSim
    local N = w * h
    local tile, land = {}, {}
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local t = ws:GetTile(x, y)
            tile[y * w + x] = t
            land[y * w + x] = G.IsLandTile(t) and true or false
        end
    end

    -- land masses (8-connected), biggest first
    local comp, sizes = {}, {}
    for s = 0, N - 1 do
        if land[s] and comp[s] == nil then
            local c = #sizes + 1
            local q, qh = { s }, 1
            comp[s] = c
            while qh <= #q do
                local i = q[qh]; qh = qh + 1
                local x = i % w
                for dy = -1, 1 do
                    for dx = -1, 1 do
                        local nx = x + dx
                        local j = i + dy * w + dx
                        if nx >= 0 and nx < w and land[j] and comp[j] == nil then comp[j] = c; q[#q + 1] = j end
                    end
                end
            end
            sizes[c] = #q
        end
    end
    local main = 0
    for c, n in ipairs(sizes) do if main == 0 or n > sizes[main] then main = c end end

    local m = { w = w, h = h, N = N, tile = tile, land = land, comp = comp, sizes = sizes, main = main }

    -- mainland tiles, the only ones walked
    local pass = {}
    for i = 0, N - 1 do pass[i] = comp[i] == main end
    m.pass = pass

    index_entities(m, entities)

    -- tiles from each mainland tile to the nearest tile that isn't mainland (diagonal steps count 1)
    local coast = {}
    local big = w + h
    for i = 0, N - 1 do coast[i] = pass[i] and big or 0 end
    for y = 1, h - 2 do
        for x = 1, w - 2 do
            local i = y * w + x
            if coast[i] > 0 then
                local d = math.min(coast[i - 1], coast[i - w - 1], coast[i - w], coast[i - w + 1]) + 1
                if d < coast[i] then coast[i] = d end
            end
        end
    end
    for y = h - 2, 1, -1 do
        for x = w - 2, 1, -1 do
            local i = y * w + x
            if coast[i] > 0 then
                local d = math.min(coast[i + 1], coast[i + w + 1], coast[i + w], coast[i + w - 1]) + 1
                if d < coast[i] then coast[i] = d end
            end
        end
    end
    m.coast = coast
    return m
end

-- Roads are lines the game draws over the turf (WorldSim:DrawRoads), not a turf of their own.
-- The game reads them back with WorldSim:GetRoad(index, join_islands) when it saves the map.
-- Marks the tiles within ROAD_CLEAR of the lines: { weight, xs, ys } each, points in tiles.
local function mark_roads(m, lines)
    m.road, m.road_points = ROADS.tiles(m, lines, ROAD_CLEAR)
    m.road_line = ROADS.tiles(m, lines, 1)   -- on a road's line or beside it
end

local function read_roads(m)
    local lines, why = ROADS.read()
    if lines == nil then
        log("error reading the roads, wormholes and nests are placed without regard to them: %s", why)
    end
    m.roads_read = lines ~= nil
    mark_roads(m, lines or {})
    return lines
end

-- Biomes. The world is made of tasks ("Speak to the king", "Badlands"...), each a group of
-- rooms that can have different turf: what a player calls a biome is the task. Every room is a
-- node of the graph, named "task:number:room", and WorldSim:GetPointsForSite(id) gives its
-- tiles (the game populates rooms with it). m.biome[tile] is a number per task. When that
-- can't be read, the turf stands in for the biome.
-- The game takes a tile off a room's list when it puts something on it, and takes a whole
-- square off for a set piece (graphnode.lua: WorldSim:ReserveTile; object_layout.lua:
-- ReserveSpace). m.listed marks the tiles still on a list: a tile that is not, with nothing
-- standing on it, is a set piece's ground.
local function read_biomes(m, root)
    local w, h = m.w, m.h
    local biome, keys, names, count, mapped = {}, {}, {}, 0, 0
    local listed, room = {}, {}
    m.room = room   -- the name of the room that lists a tile
    local ok, err = G.pcall(function()
        local ws = G.WorldSim
        for id in pairs(root:GetNodes(true)) do
            local task = tostring(id):match("^([^:]*)")
            local name = tostring(id):match("([^:]*)$")
            local xs, ys = ws:GetPointsForSite(id)
            if type(xs) == "table" and type(ys) == "table" then
                for k = 1, #xs do
                    local x, y = xs[k], ys[k]
                    if type(x) == "number" and type(y) == "number" and x >= 0 and x < w and y >= 0 and y < h then
                        local i = math.floor(y) * w + math.floor(x)
                        if m.pass[i] then
                            if keys[task] == nil then count = count + 1; keys[task] = count; names[count] = task end
                            if biome[i] == nil then mapped = mapped + 1 end
                            biome[i] = keys[task]
                            listed[i] = true
                            room[i] = name
                        end
                    end
                end
            end
        end
    end)
    local land = m.sizes[m.main]
    if not ok or mapped < land / 2 then
        log("biomes not read from the rooms (%s), the turf stands in for them", ok and string.format("%d of %d mainland tiles", mapped, land) or tostring(err))
        for i = 0, m.N - 1 do biome[i] = m.pass[i] and -m.tile[i] or nil end
        m.biome, m.biomes, m.biome_names, m.biome_note = biome, 0, {}, "turf for biomes"
        return
    end
    -- tiles the rooms don't list (set pieces took them) belong with their neighbours
    for _ = 1, 6 do
        local add = {}
        for i = 0, m.N - 1 do
            if m.pass[i] and biome[i] == nil then
                local b = biome[i - 1] or biome[i + 1] or biome[i - w] or biome[i + w]
                if b ~= nil then add[i] = b end
            end
        end
        if G.next(add) == nil then break end
        for i, b in pairs(add) do biome[i] = b end
    end
    local filled = 0
    for i = 0, m.N - 1 do
        if m.pass[i] and biome[i] ~= nil then filled = filled + 1 end
    end
    m.biome, m.biomes, m.biome_names, m.listed = biome, count, names, listed
    m.biome_note = string.format("%d biomes (rooms list %d of %d mainland tiles, %d after filling)", count, mapped, land, filled)
end

-- the walkable tile at or nearest to tile i, or nil
local function snap(m, i)
    if m.pass[i] then return i end
    local w, x, y = m.w, i % m.w, math.floor(i / m.w)
    local best, bd
    for dy = -SNAP, SNAP do
        for dx = -SNAP, SNAP do
            local nx, ny = x + dx, y + dy
            if nx >= 0 and nx < w and ny >= 0 and ny < m.h and m.pass[ny * w + nx] then
                local d = dx * dx + dy * dy
                if bd == nil or d < bd then best, bd = ny * w + nx, d end
            end
        end
    end
    return best
end

local function tiles_of(m, prefabs)
    local out = {}
    for _, p in ipairs(prefabs) do
        for _, i in ipairs(m.at[p] or {}) do
            local s = snap(m, i)
            if s then out[#out + 1] = s end
        end
    end
    return out
end

-- Walking distance over the mainland from the nearest source, in half tiles: a straight step
-- costs 2, a diagonal one 3. limit is in tiles. Tiles out of reach are absent.
-- pass: the tiles walked, when not all of the mainland.
local function walk(m, sources, limit, pass)
    local w = m.w
    pass = pass or m.pass
    local lim = limit and limit * 2 or math.huge
    local d, buckets, top = {}, {}, 0
    local b0 = {}
    for _, i in ipairs(sources) do
        if pass[i] and d[i] == nil then d[i] = 0; b0[#b0 + 1] = i end
    end
    buckets[0] = b0
    local c = 0
    while c <= top do
        local b = buckets[c]
        if b then
            buckets[c] = nil
            for k = 1, #b do
                local i = b[k]
                if d[i] == c then
                    local x = i % w
                    for dy = -1, 1 do
                        for dx = -1, 1 do
                            if dx ~= 0 or dy ~= 0 then
                                local nx = x + dx
                                local j = i + dy * w + dx
                                if nx >= 0 and nx < w and pass[j] then
                                    local nc = c + ((dx ~= 0 and dy ~= 0) and 3 or 2)
                                    local dj = d[j]
                                    if nc <= lim and (dj == nil or nc < dj) then
                                        d[j] = nc
                                        local nb = buckets[nc]
                                        if nb == nil then nb = {}; buckets[nc] = nb end
                                        nb[#nb + 1] = j
                                        if nc > top then top = nc end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        c = c + 1
    end
    return d
end

-- every tile of the r-square around i passes test(j)
local function square(m, i, r, test)
    local w, x, y = m.w, i % m.w, math.floor(i / m.w)
    if x < r or x >= w - r or y < r or y >= m.h - r then return false end
    for dy = -r, r do
        for dx = -r, r do
            if not test(i + dy * w + dx) then return false end
        end
    end
    return true
end

local function dist2(m, a, b)
    local w = m.w
    local dx, dy = a % w - b % w, math.floor(a / w) - math.floor(b / w)
    return dx * dx + dy * dy
end

-- A spot something can be put on: the mainland around it, nothing that matters within two tiles,
-- off the roads (the drawn ones and cobblestone turf).
-- Plants and loose things on its own 3x3 are removed when it is used (clear_spots).
local function spot_ok(m, i)
    local c = m.comp[i]
    return c ~= nil and not m.taken[i] and m.tile[i] ~= m.ROAD and not m.road[i] and not m.close[i]
        and square(m, i, 1, function(j) return m.comp[j] == c end)
        and square(m, i, 2, function(j) return not m.hard[j] end)
end

-- keep: nothing is cleared there (islands)
local function take(m, i, keep)
    local w = m.w
    for dy = -2, 2 do
        for dx = -2, 2 do m.taken[i + dy * w + dx] = true end
    end
    if not keep then m.cleared[#m.cleared + 1] = i end
end

-- remove the plants and loose things standing on the 3x3 of every spot used
local function clear_spots(m, entities, spots)
    local w, h = m.w, m.h
    local own = {}
    for _, i in ipairs(spots) do
        for dy = -1, 1 do
            for dx = -1, 1 do own[i + dy * w + dx] = true end
        end
    end
    local removed = 0
    for prefab, list in pairs(entities) do
        if CLUTTER[prefab] and type(list) == "table" then
            for k = #list, 1, -1 do
                local e = list[k]
                if type(e) == "table" and e.x and e.z then
                    local tx = math.floor(e.x / 4 + w / 2 + 0.5)
                    local ty = math.floor(e.z / 4 + h / 2 + 0.5)
                    if own[ty * w + tx] then table.remove(list, k); removed = removed + 1 end
                end
            end
        end
    end
    return removed
end

local function world_xz(m, i)
    return (i % m.w - m.w / 2) * 4, (math.floor(i / m.w) - m.h / 2) * 4
end

local function ground_name(t)
    for k, v in pairs(G.WORLD_TILES) do
        if v == t then return k end
    end
    return tostring(t)
end

local function where(m, i)
    return string.format("%d,%d (%s)", i % m.w, math.floor(i / m.w), ground_name(m.tile[i]))
end

---------------------------------------------------------------------------
-- The swamp's zones
---------------------------------------------------------------------------

-- The ways into a piece of the mainland. sw: its tiles, tiles: the same as a list. Returns its border, per side the
-- tiles of it that touch that side's land, and the sides with a way in worth the name, the widest first. Two or more
-- of those: the land is a way through. One: an edge of the mainland. Last, how many tiles of land each side has.
local function ways_in(m, sw, tiles)
    local w, N = m.w, m.N
    -- the border, and the land outside each way in
    local border, outside, outside_of = {}, {}, {}
    local notsw = {}
    for i = 0, N - 1 do notsw[i] = m.pass[i] and not sw[i] end
    for _, i in ipairs(tiles) do
        local x = i % w
        local edge = false
        for dy = -1, 1 do
            for dx = -1, 1 do
                local nx, j = x + dx, i + dy * w + dx
                if nx < 0 or nx >= w or not sw[j] then
                    edge = true
                    if notsw[j] and nx >= 0 and nx < w and (dx == 0 or dy == 0) and not outside_of[j] then
                        outside_of[j] = true
                        outside[#outside + 1] = j
                    end
                end
            end
        end
        if edge then border[#border + 1] = i end
    end
    -- sides: ways in whose land outside is within SIDE_REACH of each other, walking around the swamp
    local side_of, sides, side_land = {}, 0, {}
    for _, o in ipairs(outside) do
        if side_of[o] == nil then
            sides = sides + 1
            side_of[o] = sides
            local reach, seen, land = { o }, {}, 0
            while #reach > 0 do
                local d = walk(m, reach, SIDE_REACH, notsw)
                for i in pairs(d) do
                    if not seen[i] then seen[i] = true; land = land + 1 end
                end
                side_land[sides] = land
                reach = {}
                for _, o2 in ipairs(outside) do
                    if side_of[o2] == nil and d[o2] ~= nil then side_of[o2] = sides; reach[#reach + 1] = o2 end
                end
            end
        end
    end
    local gates = {}   -- per side: the swamp tiles that touch its land
    for s = 1, sides do gates[s] = {} end
    for _, i in ipairs(border) do
        local seen = {}
        for _, j in ipairs({ i - 1, i + 1, i - w, i + w }) do
            local s = side_of[j]
            if s ~= nil and not seen[s] then seen[s] = true; gates[s][#gates[s] + 1] = i end
        end
    end
    local wide = {}   -- sides with a way in worth the name, the widest first
    for s = 1, sides do
        if #gates[s] >= SIDE_MIN and side_land[s] >= SIDE_LAND then wide[#wide + 1] = s end
    end
    table.sort(wide, function(a, b)
        if #gates[a] ~= #gates[b] then return #gates[a] > #gates[b] end
        return a < b
    end)
    return border, gates, wide, side_land
end

-- The tiles of the ways through sw, from the first side of the list to each of the others: along a road when one
-- joins them, all of its width, else the shortest walk.
local function ways_through(m, sw, tiles, gates, sides)
    local w = m.w
    local way, way_list = {}, {}
    if #sides >= 2 then
        local on_road = {}
        for _, i in ipairs(tiles) do on_road[i] = m.road[i] end
        local by_walk, by_road = walk(m, gates[sides[1]], nil, sw), walk(m, gates[sides[1]], nil, on_road)
        for k = 2, #sides do
            local from, at, ad = by_road, nil, nil
            for pass = 1, 2 do
                for _, i in ipairs(gates[sides[k]]) do
                    if from[i] ~= nil and (ad == nil or from[i] < ad) then at, ad = i, from[i] end
                end
                if at ~= nil then break end
                from = by_walk
            end
            while at ~= nil do
                if not way[at] then way[at] = true; way_list[#way_list + 1] = at end
                if from == by_road then   -- along a road: all of its width
                    local x = at % w
                    for dy = -ROAD_CLEAR, ROAD_CLEAR do
                        for dx = -ROAD_CLEAR, ROAD_CLEAR do
                            local nx, j = x + dx, at + dy * w + dx
                            if nx >= 0 and nx < w and on_road[j] and not way[j] then way[j] = true; way_list[#way_list + 1] = j end
                        end
                    end
                end
                local here, x = from[at], at % w
                local back
                if here > 0 then
                    for dy = -1, 1 do
                        for dx = -1, 1 do
                            local nx, j = x + dx, at + dy * w + dx
                            if back == nil and nx >= 0 and nx < w and from[j] ~= nil
                                and from[j] + ((dx ~= 0 and dy ~= 0) and 3 or 2) == here then
                                back = j
                            end
                        end
                    end
                end
                at = back
            end
        end
    end
    return way_list
end

-- Plans where the swamp's things go. Returns the moves, { { record, tile }, ... }, and what
-- was found (for the log); or nil and why the swamp is left as the game made it.
--
-- A tile's depth is its walking distance, inside the swamp, from the swamp's border; in a swamp
-- with land on two or more sides also from the way through: from the widest side to each of
-- the others along a road when one joins them, else the shortest walk. The shallowest ZONE_EDGE
-- of the tiles are the edge zone, the next ZONE_MIDDLE the middle zone, the rest the centre.
-- Nothing is put on a road or within ROAD_CLEAR of one, whatever the zone.
local function plan_swamp(m, entities, rng)
    if m.listed == nil then return nil, "its rooms could not be read" end
    local w, N = m.w, m.N
    local MARSH = G.WORLD_TILES.MARSH
    local key
    for k, name in pairs(m.biome_names) do
        if name == SWAMP_TASK then key = k end
    end
    if key == nil or MARSH == nil then return nil, "this world has none" end
    -- The swamp is all the marsh joined to the marsh of its rooms: a player sees turf, not rooms,
    -- and the rooms' lists miss every tile with something on it (m.biome gives such a tile on
    -- the border to whichever biome lies to its left). Other turf inside it, under a set piece,
    -- is not swamp.
    local sw, tiles = {}, {}
    for i = 0, N - 1 do
        if m.pass[i] and m.listed[i] and m.biome[i] == key and m.tile[i] == MARSH then sw[i] = true; tiles[#tiles + 1] = i end
    end
    local at = 1
    while at <= #tiles do
        local i = tiles[at]
        at = at + 1
        for _, j in ipairs({ i - 1, i + 1, i - w, i + w }) do
            if m.pass[j] and not sw[j] and m.tile[j] == MARSH then sw[j] = true; tiles[#tiles + 1] = j end
        end
    end
    table.sort(tiles)
    if #tiles < SWAMP_MIN then return nil, string.format("it has only %d tiles", #tiles) end

    local border, gates, wide = ways_in(m, sw, tiles)

    -- the way through: from the widest side to each of the others
    local way_list = ways_through(m, sw, tiles, gates, wide)

    -- depth and zones
    local sources = {}
    for _, i in ipairs(border) do sources[#sources + 1] = i end
    for _, i in ipairs(way_list) do sources[#sources + 1] = i end
    local depth = walk(m, sources, nil, sw)
    local vals = {}
    for _, i in ipairs(tiles) do vals[#vals + 1] = depth[i] or 0 end
    table.sort(vals)
    local t1 = math.max(EDGE_DEEP * 2, vals[math.ceil(#vals * ZONE_EDGE)])
    local t2 = math.max(t1 + MIDDLE_DEEP * 2, vals[math.ceil(#vals * (ZONE_EDGE + ZONE_MIDDLE))])
    if vals[#vals] < t2 then
        return nil, string.format("it is too narrow: %.1f tiles at its deepest", vals[#vals] / 2)
    end
    -- Fuzzy borders: a tile's zone goes by its depth plus a step of chance, so the zones run into
    -- each other over a band instead of meeting on a line. The first EDGE_DEEP tiles are edge
    -- whatever the chance says: that is the distance the dangers keep from the way in.
    local fuzzy = {}
    for _, i in ipairs(tiles) do fuzzy[i] = (depth[i] or 0) + (rng() * 2 - 1) * ZONE_FUZZ * 2 end
    local function zone(i)
        local d = fuzzy[i]
        if (depth[i] or 0) < EDGE_DEEP * 2 or d < t1 then return 1 end
        return d < t2 and 2 or 3
    end

    local function tile_of(e)
        local tx = math.floor(e.x / 4 + w / 2 + 0.5)
        local ty = math.floor(e.z / 4 + m.h / 2 + 0.5)
        if tx >= 0 and tx < w and ty >= 0 and ty < m.h then return ty * w + tx end
    end
    -- Set pieces are known two ways. Their ground: tiles off the rooms' lists with nothing
    -- standing on them. Their things: the game puts a room's thing within 1 unit of its tile's
    -- centre and a set piece's wherever its layout says (graphnode.lua: PopulateWorld_AddEntity),
    -- so one of the swamp's things further off its tile's centre is a set piece's (the reed field
    -- ringed by tentacles, the skeleton in its ring of tentacles, the rotted base). Its
    -- neighbours can be of the same set piece and stand on a tile's centre by chance. Nothing
    -- within GROUND_KEEP of such ground or SET_PIECE_KEEP of such a thing is moved, and nothing
    -- is moved there.
    local keep, bare, loose = {}, 0, 0
    local function keep_around(i, r)
        local x = i % w
        for dy = -r, r do
            for dx = -r, r do
                local nx, j = x + dx, i + dy * w + dx
                if nx >= 0 and nx < w and j >= 0 and j < N then keep[j] = true end
            end
        end
    end
    for i = 0, N - 1 do
        if m.pass[i] and not m.listed[i] and not m.any[i] then
            if sw[i] then bare = bare + 1 end
            keep_around(i, GROUND_KEEP)
        end
    end
    for _, p in ipairs(SWAMP_SET) do
        for _, e in ipairs(type(entities[p]) == "table" and entities[p] or {}) do
            local i = type(e) == "table" and e.x and e.z and tile_of(e) or nil
            if i ~= nil and m.pass[i] then
                local cx, cz = world_xz(m, i)
                if math.abs(e.x - cx) > 1.011 or math.abs(e.z - cz) > 1.011 then
                    if sw[i] then loose = loose + 1 end
                    keep_around(i, SET_PIECE_KEEP)
                end
            end
        end
    end
    -- what moves: the swamp's things on its own tiles, not part of a set piece (a thing with a
    -- name or a scenario is one too)
    local movers, moving, left = {}, {}, 0
    for _, p in ipairs(SWAMP_THINGS) do
        local list = {}
        for _, e in ipairs(type(entities[p]) == "table" and entities[p] or {}) do
            local i = type(e) == "table" and e.x and e.z and tile_of(e) or nil
            if i ~= nil and sw[i] then
                if keep[i] or e.id ~= nil or e.scenario ~= nil then
                    left = left + 1
                else
                    list[#list + 1] = e
                    moving[e] = true
                end
            end
        end
        movers[p] = list
    end
    -- what stays: its tile is not free, nor the tiles around it when it is more than a plant
    local blocked, big = {}, {}
    local BIG = { pond_mos = true, pond = true, mermhouse = true, spiderden = true }
    for prefab, list in pairs(entities) do
        if type(list) == "table" then
            for _, e in ipairs(list) do
                local i = type(e) == "table" and e.x and e.z and not moving[e] and tile_of(e) or nil
                if i ~= nil then
                    blocked[i] = true
                    if not CLUTTER[prefab] then
                        local x = i % w
                        for dy = -1, 1 do
                            for dx = -1, 1 do
                                local nx, j = x + dx, i + dy * w + dx
                                if nx >= 0 and nx < w and j >= 0 and j < N then blocked[j] = true end
                            end
                        end
                    end
                    if BIG[prefab] then big[#big + 1] = i end
                end
            end
        end
    end

    -- free tiles of each zone, in random order
    local free = { {}, {}, {} }
    for _, i in ipairs(tiles) do
        if not keep[i] and not blocked[i] and not m.road[i] then
            local z = free[zone(i)]
            z[#z + 1] = i
        end
    end
    local function shuffle(list)
        for k = #list, 2, -1 do
            local j = rng(k)
            list[k], list[j] = list[j], list[k]
        end
    end
    for z = 1, 3 do shuffle(free[z]) end

    local moves, used = {}, {}
    local function put(e, i)
        used[i] = true
        moves[#moves + 1] = { e, i }
    end
    local function off_big(i)
        for _, b in ipairs(big) do
            if dist2(m, i, b) < BIG_GAP * BIG_GAP then return false end
        end
        return true
    end

    -- Merm houses and spider dens: groups, each around a centre in the middle zone and off the
    -- way through. The centres are spread over the zone; where there is a group of each kind,
    -- the two stand side by side. A group reaches into the centre zone: the middle zone alone
    -- can be a ring two tiles wide.
    local merms, dens = movers.mermhouse, movers.spiderden
    local nm, ns = math.ceil(#merms / MERM_GROUP), math.ceil(#dens / SPIDER_GROUP)
    local near_way = #way_list > 0 and walk(m, way_list, WAY_GAP, sw) or {}
    local home, is_home, middle = {}, {}, {}   -- where a house or den may stand; those of the middle zone
    for z = 2, 3 do
        for _, i in ipairs(free[z]) do
            if near_way[i] == nil then
                home[#home + 1] = i
                is_home[i] = true
                if z == 2 then middle[#middle + 1] = i end
            end
        end
    end
    if #middle == 0 then middle = home end
    -- a centre has room around it: GROUP_ROOM of the 81 tiles around it are free
    local roomy = {}
    for _, need in ipairs(GROUP_ROOM) do
        for _, i in ipairs(middle) do
            local n = 0
            for dy = -4, 4 do
                for dx = -4, 4 do
                    if is_home[i + dy * w + dx] then n = n + 1 end
                end
            end
            if n >= need then roomy[#roomy + 1] = i end
        end
        if #roomy > 0 then break end
    end
    local places = {}
    if math.max(nm, ns) > 0 then
        if #roomy == 0 then return nil, "no room for its merm houses and spider dens" end
        places[1] = roomy[rng(#roomy)]
        while #places < math.max(nm, ns) do
            local best, bd
            for _, i in ipairs(roomy) do
                local near = math.huge
                for _, p in ipairs(places) do near = math.min(near, dist2(m, i, p)) end
                if bd == nil or near > bd then best, bd = i, near end
            end
            places[#places + 1] = best
        end
    end
    local merm_at, den_at = {}, {}
    for k = 1, nm do merm_at[k] = places[k] end
    for k = 1, ns do den_at[k] = places[k] end
    -- each one on a free tile around its group's centre that keeps BIG_GAP from the others, or
    -- on the nearest that does when there is none within reach
    local function settle(list, centres)
        for k, e in ipairs(list) do
            local c = centres[(k - 1) % #centres + 1]
            local pick
            local near = {}
            for _, i in ipairs(home) do
                if not used[i] and dist2(m, i, c) <= GROUP_REACH * GROUP_REACH and off_big(i) then near[#near + 1] = i end
            end
            if #near > 0 then
                pick = near[rng(#near)]
            else
                local bd
                for _, i in ipairs(home) do
                    local d = dist2(m, i, c)
                    if not used[i] and (bd == nil or d < bd) and off_big(i) then pick, bd = i, d end
                end
            end
            if pick == nil then return false end
            put(e, pick)
            big[#big + 1] = pick
        end
        return true
    end
    if not settle(merms, merm_at) then return nil, "no room for its merm houses and spider dens" end
    -- A spider group stands beside a merm group: its centre is a tile at that distance with the
    -- most free tiles in reach now that the houses stand. Their gap, a road or the swamp's edge
    -- can leave the tiles beside a merm group room for one den only, and the group's other dens
    -- would then go wherever the nearest room is. So the spider groups take the merm groups
    -- with the most room beside them.
    local beside = {}
    for k = 1, nm do
        local best, most = {}, -1
        for _, i in ipairs(home) do
            local d = dist2(m, i, places[k])
            if d >= RIVALS[1] * RIVALS[1] and d <= RIVALS[2] * RIVALS[2] then
                local n = 0
                for dy = -GROUP_REACH, GROUP_REACH do
                    for dx = -GROUP_REACH, GROUP_REACH do
                        local j = i + dy * w + dx
                        if dx * dx + dy * dy <= GROUP_REACH * GROUP_REACH and is_home[j] and not used[j] and off_big(j) then n = n + 1 end
                    end
                end
                if n > most then best, most = {}, n end
                if n == most then best[#best + 1] = i end
            end
        end
        beside[k] = { best = best, most = most, k = k }
    end
    table.sort(beside, function(a, b)
        if a.most ~= b.most then return a.most > b.most end
        return a.k < b.k
    end)
    for k = 1, math.min(nm, ns) do
        local best = beside[k].best
        den_at[k] = #best > 0 and best[rng(#best)] or places[beside[k].k]   -- no tile at that distance: among the houses
    end
    if not settle(dens, den_at) then return nil, "no room for its merm houses and spider dens" end

    -- ponds: half in the centre, half in the middle zone
    for k, e in ipairs(movers.pond_mos) do
        local done = false
        for _, z in ipairs(k % 2 == 1 and { 3, 2 } or { 2, 3 }) do
            for _, i in ipairs(free[z]) do
                if not done and not used[i] and off_big(i) then
                    put(e, i)
                    big[#big + 1] = i
                    done = true
                end
            end
        end
        if not done then return nil, "no room for its ponds" end
    end

    -- the next free tile of the first list that has one
    local cursor = {}
    local function deal(e, lists)
        for _, list in ipairs(lists) do
            local c = cursor[list] or 1
            while c <= #list and used[list[c]] do c = c + 1 end
            cursor[list] = c
            if c <= #list then put(e, list[c]); return true end
        end
        return false
    end

    -- reeds: on the deepest tiles of the centre
    local bed = {}
    for _, i in ipairs(free[3]) do
        if not used[i] then bed[#bed + 1] = i end
    end
    table.sort(bed, function(a, b)
        if fuzzy[a] ~= fuzzy[b] then return fuzzy[a] > fuzzy[b] end
        return a < b
    end)
    for k = #bed, #movers.reeds * REED_BED + 1, -1 do bed[k] = nil end
    shuffle(bed)
    local reed_tiles = {}
    for _, e in ipairs(movers.reeds) do
        if not deal(e, { bed, free[3], free[2] }) then return nil, "no room for its reeds" end
        reed_tiles[#reed_tiles + 1] = moves[#moves][2]
    end

    -- tentacles: most in the centre, the first of them on guard, one within 2 tiles of each reed
    -- that has none yet (a reed bed takes about one to three reeds); the rest in the middle
    -- zone, none in the edge zone
    local tentacles = movers.tentacle
    local in_centre = math.floor(#tentacles * CENTRE_SHARE + 0.5)
    local is_free, has_tentacle = {}, {}
    for z = 2, 3 do
        for _, i in ipairs(free[z]) do is_free[i] = true end
    end
    local placed = 0
    for _, r in ipairs(reed_tiles) do
        if placed >= in_centre then break end
        local guarded, near = false, {}
        for dy = -2, 2 do
            for dx = -2, 2 do
                local j = r + dy * w + dx
                guarded = guarded or has_tentacle[j]
                if is_free[j] and not used[j] then near[#near + 1] = j end
            end
        end
        if not guarded and #near > 0 then
            placed = placed + 1
            local j = near[rng(#near)]
            put(tentacles[placed], j)
            has_tentacle[j] = true
        end
    end
    for k = placed + 1, #tentacles do
        if not deal(tentacles[k], k <= in_centre and { free[3], free[2] } or { free[2], free[3] }) then
            return nil, "no room for its tentacles away from its edges"
        end
    end

    -- marsh trees and spiky bushes: most in the edge zone, the rest thinly over the others
    local inner = {}
    for z = 2, 3 do
        for _, i in ipairs(free[z]) do inner[#inner + 1] = i end
    end
    shuffle(inner)
    for _, p in ipairs({ "marsh_tree", "marsh_bush" }) do
        local at_edge = math.floor(#movers[p] * EDGE_SHARE + 0.5)
        for k, e in ipairs(movers[p]) do
            if not deal(e, k <= at_edge and { free[1], inner } or { inner, free[1] }) then
                return nil, "no room for its trees and bushes"
            end
        end
    end

    local sizes, crossed = { 0, 0, 0 }, 0   -- crossed: tiles the chance put in another zone than their depth alone would
    for _, i in ipairs(tiles) do
        local z, d = zone(i), depth[i] or 0
        sizes[z] = sizes[z] + 1
        if z ~= (d < t1 and 1 or d < t2 and 2 or 3) then crossed = crossed + 1 end
    end
    local counts = {}
    for _, p in ipairs(SWAMP_THINGS) do counts[#counts + 1] = string.format("%d %s", #movers[p], p) end
    return moves, {
        tiles = #tiles, sides = #wide, sizes = sizes, crossed = crossed, t1 = t1 / 2, t2 = t2 / 2, deepest = vals[#vals] / 2,
        counts = table.concat(counts, ", "), groups = { nm, ns }, ground = sw, left = left, bare = bare, loose = loose, way = way_list,
    }
end

---------------------------------------------------------------------------
-- The killer bees' corner
---------------------------------------------------------------------------

-- Plans the corner of the killer bees' biome its hives are gathered in. Returns the moves, { { record, x, z }, ... },
-- and what was found; or nil and why the hives stay where the game put them. Nothing is added or taken away: the
-- bee hives of the corner, and the plants the hives land on, go where the hives stood.
-- markers: the game's wormholes, which the entity index leaves out.
local function plan_bees(m, root, entities, markers, rng)
    if m.listed == nil then return nil, "the rooms could not be read" end
    local w, N = m.w, m.N
    local key
    for k, name in pairs(m.biome_names) do
        if name == BEE.TASK then key = k end
    end
    if key == nil then return nil, "this world has no such biome" end
    local outlines = {}
    for id in pairs(root:GetNodes(true)) do
        if tostring(id):match("^([^:]*)") == BEE.TASK then outlines[#outlines + 1] = { G.WorldSim:GetSitePolygon(id) } end
    end
    local set, tiles = {}, {}
    for i = 0, N - 1 do
        -- a tile with something on it is off its room's list, and on a border m.biome gives it to the biome on its
        -- left: the rooms' outlines tell whose it is
        local own = m.biome[i] == key
        if m.any[i] and not m.listed[i] then
            own = false
            for _, o in ipairs(outlines) do own = own or ROADS.inside(o[1], o[2], i % w, math.floor(i / w)) end
        end
        if m.pass[i] and own then set[i] = true; tiles[#tiles + 1] = i end
    end

    -- what the rooms put on each tile. A thing off its tile's centre is a set piece's (see plan_swamp) and stays,
    -- and so does whatever shares its tile.
    local on, fixed = {}, {}
    local function read(prefab)
        for _, e in ipairs(type(entities[prefab]) == "table" and entities[prefab] or {}) do
            if type(e) == "table" and e.x and e.z then
                local tx, ty = math.floor(e.x / 4 + w / 2 + 0.5), math.floor(e.z / 4 + m.h / 2 + 0.5)
                local i = ty * w + tx
                if tx >= 0 and tx < w and set[i] then
                    local x, z = world_xz(m, i)
                    if on[i] or math.max(math.abs(e.x - x), math.abs(e.z - z)) > 1.011 then fixed[i] = true end
                    on[i] = { e = e, prefab = prefab }
                end
            end
        end
    end
    local kinds = { "beehive", "wasphive" }
    for prefab in pairs(CLUTTER) do kinds[#kinds + 1] = prefab end
    table.sort(kinds)
    for _, prefab in ipairs(kinds) do read(prefab) end
    local hives = {}
    for _, i in ipairs(tiles) do
        if on[i] and on[i].prefab == "wasphive" and not fixed[i] then hives[#hives + 1] = i end
    end
    if #hives == 0 then return nil, "it has no killer bee hive" end

    -- every side with land behind it counts as a way in, however narrow: a neck two tiles wide is the way into some
    local _, gates, _, side_land = ways_in(m, set, tiles)
    local sides, sources = {}, {}
    for s = 1, #gates do
        if side_land[s] >= SIDE_LAND and #gates[s] > 0 then sides[#sides + 1] = s end
        for _, i in ipairs(gates[s]) do sources[#sources + 1] = i end
    end
    if #sides == 0 then return nil, "no way into it was found" end
    table.sort(sides, function(a, b)
        if #gates[a] ~= #gates[b] then return #gates[a] > #gates[b] end
        return a < b
    end)
    local way = ways_through(m, set, tiles, gates, sides)
    for _, i in ipairs(way) do sources[#sources + 1] = i end
    local far = walk(m, sources, nil, set)   -- half tiles

    local shut = {}   -- no part of the corner
    local function around(i, r)
        local x = i % w
        for dy = -r, r do
            for dx = -r, r do
                if x + dx >= 0 and x + dx < w and dx * dx + dy * dy <= r * r then shut[i + dy * w + dx] = true end
            end
        end
    end
    for _, group in ipairs(LANDMARKS) do
        for _, i in ipairs(tiles_of(m, group)) do around(i, BEE.CLEAR) end
    end
    for _, i in ipairs(tiles_of(m, { "cave_entrance" })) do around(i, BEE.CLEAR) end
    for _, e in ipairs(type(markers) == "table" and markers or {}) do
        around(math.floor(e.z / 4 + m.h / 2 + 0.5) * w + math.floor(e.x / 4 + w / 2 + 0.5), BEE.CLEAR)
    end
    for _, i in ipairs(tiles) do
        if m.road_line[i] then around(i, BEE.ROAD - 1) end   -- (that is the line's own tiles and one on each side)
    end
    local open = {}   -- where a hive can stand: nothing there but one of the rooms' plants or bee hives
    for _, i in ipairs(tiles) do
        local bare = false   -- a set piece's ground on the tile or beside it
        for dy = -1, 1 do
            for dx = -1, 1 do
                local j = i + dy * w + dx
                bare = bare or (m.pass[j] and not m.listed[j] and not m.any[j])
            end
        end
        open[i] = not bare and not fixed[i] and m.coast[i] >= 2
            and (not m.any[i] or on[i] ~= nil) and (not m.hard[i] or (on[i] ~= nil and not CLUTTER[on[i].prefab]))
    end

    -- the corner: of the patches with room for all the hives, grown around every ninth tile, the one furthest away
    local GRASS = G.WORLD_TILES.GRASS
    local want = #hives * BEE.ROOM
    local best, gap
    for _, g in ipairs(BEE.GAPS) do
        local function inside(i) return set[i] and not shut[i] and far[i] ~= nil and far[i] >= g * 2 end
        local top
        for _, c in ipairs(tiles) do
            if c % w % 3 == 0 and math.floor(c / w) % 3 == 0 and inside(c) then
                local patch, seen, room, at = { c }, { [c] = true }, 0, 1
                local sum, least, grass = 0, far[c], 0
                while at <= #patch and room < want do
                    local i = patch[at]
                    at = at + 1
                    if open[i] then room = room + 1 end
                    sum, least = sum + far[i], math.min(least, far[i])
                    if m.tile[i] == GRASS then grass = grass + 1 end
                    for _, j in ipairs({ i - 1, i + 1, i - w, i + w }) do
                        if not seen[j] and inside(j) then seen[j] = true; patch[#patch + 1] = j end
                    end
                end
                if room >= want then
                    local n = at - 1
                    local score = least / 2 + sum / n / 2 + BEE.GRASS * grass / n
                    if top == nil or score > top then
                        for k = #patch, at, -1 do patch[k] = nil end
                        top, best, gap = score, patch, least / 2
                    end
                end
            end
        end
        if best then break end
    end
    if best == nil then return nil, string.format("no corner with room for its %d hives %d tiles from the way through", #hives, BEE.GAPS[#BEE.GAPS]) end

    local corner = {}
    for _, i in ipairs(best) do corner[i] = true end
    local function shuffle(list)
        for k = #list, 2, -1 do
            local j = rng(k)
            list[k], list[j] = list[j], list[k]
        end
    end
    local stand, leave = {}, {}   -- hives in the corner, tiles of those that go there
    for _, i in ipairs(hives) do
        if corner[i] then stand[#stand + 1] = i else leave[#leave + 1] = i end
    end
    local moving = {}
    for k, i in ipairs(leave) do moving[k] = on[i] end
    shuffle(best)
    local taken, to = {}, {}
    for _, i in ipairs(stand) do taken[i] = true end
    for _, i in ipairs(best) do
        if #to == #moving then break end
        local ok = open[i]
        for _, o in ipairs(stand) do ok = ok and dist2(m, i, o) >= BEE.APART * BEE.APART end
        if ok then to[#to + 1] = i; stand[#stand + 1] = i; taken[i] = true end
    end
    if #to < #moving then return nil, "no room for its hives in the corner" end

    -- the places the hives leave go to the corner's bee hives first, then to the plants the hives land on;
    -- a plant with none left takes the place of a bee hive that went
    shuffle(leave)
    local spots, moves, out = {}, {}, 0
    for k, i in ipairs(leave) do spots[k] = { on[i].e.x, on[i].e.z } end
    local plants, next_spot = {}, 1
    table.sort(best)
    for _, i in ipairs(best) do
        local t = on[i]
        if t and t.prefab == "beehive" and not fixed[i] and next_spot <= #leave then
            moves[#moves + 1] = { t.e, spots[next_spot][1], spots[next_spot][2] }
            next_spot, out = next_spot + 1, out + 1
            if not taken[i] then spots[#spots + 1] = { t.e.x, t.e.z } end
        elseif t and taken[i] and t.prefab ~= "wasphive" then
            plants[#plants + 1] = t
        end
    end
    for _, t in ipairs(plants) do
        moves[#moves + 1] = { t.e, spots[next_spot][1], spots[next_spot][2] }
        next_spot = next_spot + 1
    end
    for k, t in ipairs(moving) do
        local x, z = world_xz(m, to[k])
        moves[#moves + 1] = { t.e, math.floor((x + rng() * 2 - 1) * 100) / 100, math.floor((z + rng() * 2 - 1) * 100) / 100 }
    end
    return moves, { tiles = #tiles, sides = #sides, hives = #hives, moved = #moving, out = out, corner = corner, size = #best, gap = gap, way = way }
end

---------------------------------------------------------------------------
-- Safety masks
---------------------------------------------------------------------------

local function safety(m)
    local danger = tiles_of(m, DANGER)
    local near15 = walk(m, danger, BASE_SAFE)
    local near8 = walk(m, danger, END_SAFE)
    local boss = walk(m, tiles_of(m, BOSS), BOSS_CLEAR)
    local meteor = {}
    local R = METEOR_REACH
    for _, i in ipairs(m.at["meteorspawner"] or {}) do
        local x, y = i % m.w, math.floor(i / m.w)
        for dy = -R, R do
            for dx = -R, R do
                local nx, ny = x + dx, y + dy
                if dx * dx + dy * dy <= R * R and nx >= 0 and nx < m.w and ny >= 0 and ny < m.h then
                    meteor[ny * m.w + nx] = true
                end
            end
        end
    end
    local close = {}
    R = TALLBIRD_CLEAR
    for _, i in ipairs(m.at["tallbirdnest"] or {}) do
        local x, y = i % m.w, math.floor(i / m.w)
        for dy = -R, R do
            for dx = -R, R do
                local nx, ny = x + dx, y + dy
                if nx >= 0 and nx < m.w and ny >= 0 and ny < m.h then close[ny * m.w + nx] = true end
            end
        end
    end
    local tusk = {}
    R = WALRUS_CLEAR
    for _, i in ipairs(m.at["walrus_camp"] or {}) do
        local x, y = i % m.w, math.floor(i / m.w)
        for dy = -R, R do
            for dx = -R, R do
                local nx, ny = x + dx, y + dy
                if dx * dx + dy * dy <= R * R and nx >= 0 and nx < m.w and ny >= 0 and ny < m.h then
                    tusk[ny * m.w + nx] = true
                end
            end
        end
    end
    m.near15, m.near8, m.boss, m.meteor, m.close, m.tusk = near15, near8, boss, meteor, close, tusk
end

---------------------------------------------------------------------------
-- What the game builds on the islands later
---------------------------------------------------------------------------

-- Late in a world the game builds on two islands, on spots fixed in its scripts: the Scion's
-- arena on Pearl's island (components/wagpunk_arena_manager.lua, its wall in componentutil.lua)
-- and Pearl's new home on Moon Quay (components/hermitcrab_relocation_manager.lua). It clears
-- trees and rocks from a spot first, but a wormhole can't be destroyed, so the Scion or Pearl's
-- house would be put on top of it. The island wormhole keeps off all of it.
-- Each line: the thing's radius, then its point or the points of its line.

-- Units from the centre of the tile Pearl's bee box stands on, before the game turns them.
local ARENA = {
    { 3.5, -14, -22 },                      -- the Scion
    { 0.4, -14, -28 }, { 0.4, -26, -44 },   -- the lever, Wagstaff's workstation
    { 1, -32, -40 }, { 1, -30, -46 }, { 1, -20, -47 }, { 1, -21, -40 },   -- junk piles
    { 1, -26, -26 }, { 1, -24, -14 }, { 1, -18, -30 }, { 1, -10, -12 }, { 1, -8, -28 }, { 1, -2, -20 },   -- where the drones stand
    { 0.5, -33.5, -36.5, -28.5, -36.5, -27.5, -37.5, -20.5, -37.5, -19.5, -38.5, -18.5, -39.5, -18.5, -43.5 },   -- junk fence
    { 0.5, -42, -42, -42, -2, -38, -2, -38, 2, -34, 2, -34, 6, 6, 6, 6, 2, 10, 2, 10, -2, 14, -2, 14, -42,
      10, -42, 10, -46, 6, -46, 6, -50, -34, -50, -34, -46, -38, -46, -38, -42, closed = true },   -- the wall
}
-- Units from the centre of the tile Moon Quay's portal stands on.
local PEARL_HOME = {
    { 3, 20, -16 },                         -- her house
    { 1.5, 1.7, -13.7 }, { 1, 0, -12 },     -- her bee box, where her lure plants grow
    { 1.5, 24.4, -8.7 }, { 1.5, 27.6, -11.9 }, { 1.5, 28.4, -15.7 }, { 1.5, 29.3, -8.3 }, { 1.5, 31.9, -13.4 }, { 1.5, 33.1, -9.2 },   -- drying racks
}
-- The game turns its spots the way the set piece was turned when the world was made, which it
-- reads from the angle between two of the set piece's things: x' = a*x + b*z, z' = c*x + d*z.
-- Pearl's island, the angle from -180 degrees up in steps of 45; Moon Quay is four steps on.
local TURNS = { { 0, -1, -1, 0 }, { -1, 0, 0, -1 }, { 1, 0, 0, -1 }, { 0, 1, -1, 0 },
                { 0, 1, 1, 0 }, { 1, 0, 0, 1 }, { -1, 0, 0, 1 }, { 0, -1, 1, 0 } }
local MONKEY_TURN = 4

-- Marks, in m.later, the tiles whose centre is within LATER_CLEAR of those things. Returns a note
-- for the log; m.later_tiles lists the land tiles marked, for the debug log.
local function later(m, entities)
    local w, h = m.w, m.h
    local mask, listed = {}, {}
    local function first(prefab)
        local l = entities[prefab]
        local e = type(l) == "table" and l[1] or nil
        return type(e) == "table" and e.x and e.z and e or nil
    end
    -- from: the thing the angle is read from; to: the one it is read to, whose tile the spots are counted from
    local function mark(things, from, to, shift)
        if from == nil or to == nil then return nil end
        local a = math.atan2(to.z - from.z, to.x - from.x) * 180 / math.pi
        local step
        if a > 0 then
            step = a < 45 and 5 or a < 90 and 6 or a < 135 and 7 or 8
        else
            step = a > -45 and 4 or a > -90 and 3 or a > -135 and 2 or 1
        end
        local t = TURNS[(step - 1 + shift) % 8 + 1]
        local ox = (math.floor(to.x / 4 + w / 2 + 0.5) - w / 2) * 4
        local oz = (math.floor(to.z / 4 + h / 2 + 0.5) - h / 2) * 4
        local n = 0
        for _, th in ipairs(things) do
            local reach = th[1] + LATER_CLEAR
            local pts = {}
            for k = 2, #th, 2 do
                pts[#pts + 1] = { ox + t[1] * th[k] + t[2] * th[k + 1], oz + t[3] * th[k] + t[4] * th[k + 1] }
            end
            if th.closed then pts[#pts + 1] = pts[1] end
            for k = 1, math.max(1, #pts - 1) do
                local p, q = pts[k], pts[k + 1] or pts[k]
                local vx, vz = q[1] - p[1], q[2] - p[2]
                local len2 = vx * vx + vz * vz
                local x0 = math.floor((math.min(p[1], q[1]) - reach) / 4 + w / 2 + 0.5)
                local x1 = math.floor((math.max(p[1], q[1]) + reach) / 4 + w / 2 + 0.5)
                local y0 = math.floor((math.min(p[2], q[2]) - reach) / 4 + h / 2 + 0.5)
                local y1 = math.floor((math.max(p[2], q[2]) + reach) / 4 + h / 2 + 0.5)
                for ty = math.max(0, y0), math.min(h - 1, y1) do
                    for tx = math.max(0, x0), math.min(w - 1, x1) do
                        local cx, cz = (tx - w / 2) * 4, (ty - h / 2) * 4
                        local s = len2 > 0 and math.max(0, math.min(1, ((cx - p[1]) * vx + (cz - p[2]) * vz) / len2)) or 0
                        local dx, dz = p[1] + vx * s - cx, p[2] + vz * s - cz
                        if dx * dx + dz * dz < reach * reach and not mask[ty * w + tx] then
                            mask[ty * w + tx] = true
                            if m.land[ty * w + tx] then n = n + 1; listed[#listed + 1] = tx .. "," .. ty end
                        end
                    end
                end
            end
        end
        return n
    end
    local arena = mark(ARENA, first("hermitcrab_marker"), first("beebox_hermit"), 0)
    local home = mark(PEARL_HOME, first("monkeyqueen"), first("monkeyisland_portal"), MONKEY_TURN)
    m.later, m.later_tiles = mask, listed
    return string.format("kept free for what the game builds later: %s tiles for the Scion's arena, %s for Pearl's home on Moon Quay",
        tostring(arena or "no"), tostring(home or "no"))
end

---------------------------------------------------------------------------
-- Wormhole areas
---------------------------------------------------------------------------

-- Area centres: one by the portal, the others where they cut the most walking to landmarks,
-- at least `apart` walking tiles from each other. Returns the centres and each one's walk map.
local function choose_centres(m, apart)
    local spawn = m.spawn
    if spawn == nil then
        for _, p in ipairs({ "multiplayer_portal", "spawnpoint_multiplayer", "spawnpoint_master" }) do
            local t = m.at[p]
            if t and t[1] then spawn = snap(m, t[1]) end
            if spawn then break end
        end
        if spawn == nil then return nil, "no spawn point on the mainland" end
        -- these don't change between tries
        m.spawn, m.from_spawn, m.landmark_maps = spawn, walk(m, { spawn }), {}
        for _, group in ipairs(LANDMARKS) do
            local src = tiles_of(m, group)
            if #src > 0 then m.landmark_maps[#m.landmark_maps + 1] = walk(m, src) end
        end
    end

    -- a centre is a place a base could stand: 5x5 of mainland, away from dangers, bosses and meteors
    local ok = {}
    local from_spawn, maps = m.from_spawn, m.landmark_maps
    for i = 0, m.N - 1 do
        if m.pass[i] and from_spawn[i] and not m.near15[i] and not m.boss[i] and not m.meteor[i]
            and not m.banned[i] and square(m, i, 2, function(j) return m.pass[j] end) then
            ok[#ok + 1] = i
        end
    end
    if #ok == 0 then return nil, "no land a base could stand on" end

    local first, fd
    for _, i in ipairs(ok) do
        if fd == nil or from_spawn[i] < fd then first, fd = i, from_spawn[i] end
    end
    local centres, away = { first }, { from_spawn }
    if first ~= spawn then away[1] = walk(m, { first }) end
    local current = {}
    for k, d in ipairs(maps) do current[k] = d[first] end

    while #centres < AREAS do
        local best, bg, far, fdist = nil, 0, nil, -1
        for _, i in ipairs(ok) do
            local nearest = math.huge
            for _, a in ipairs(away) do
                local v = a[i]
                if v == nil then nearest = -1; break end
                if v < nearest then nearest = v end
            end
            if nearest >= apart * 2 then
                local g = 0
                for k, d in ipairs(maps) do
                    local c, v = current[k], d[i]
                    if c ~= nil and v ~= nil and v < c then g = g + (c - v) end
                end
                if g > bg then best, bg = i, g end
                if nearest > fdist then far, fdist = i, nearest end
            end
        end
        local pick = best or far   -- nothing left to bring closer: spread out instead
        if pick == nil then return nil, string.format("only %d areas fit %d tiles apart", #centres, apart) end
        centres[#centres + 1] = pick
        away[#away + 1] = walk(m, { pick })
        for k, d in ipairs(maps) do
            local v = d[pick]
            if v ~= nil and (current[k] == nil or v < current[k]) then current[k] = v end
        end
    end
    return centres, away
end

-- The rings: of the spots a rule leaves, those beside a loop that has no wormhole yet, when there are any.
-- Nothing in the other road styles.
local function by_loop(m, spots, of)
    if m.loops == nil then return spots end
    local sub = {}
    for _, s in ipairs(spots) do
        for k, near in ipairs(m.loops) do
            if near[of and s[of] or s] and not m.looped[k] then sub[#sub + 1] = s; break end
        end
    end
    return #sub > 0 and sub or spots
end
local function has_loop(m)   -- after an end was picked or moved: the loops that have one
    m.looped = {}
    for k, near in ipairs(m.loops or {}) do
        for _, i in ipairs(m.cleared) do m.looped[k] = m.looped[k] or near[i] end
    end
end

-- The three ends of one area. from: walk map from its centre. ends_all: every end chosen so far.
local function choose_ends(m, rng, centre, from, ends_all)
    local function free(i)
        for _, e in ipairs(ends_all) do
            if dist2(m, i, e) < END_GAP * END_GAP then return false end
        end
        return true
    end
    local others = {}   -- the ends of the areas done before this one
    for k, e in ipairs(ends_all) do others[k] = e end
    local function off_others(i, gap)
        for _, e in ipairs(others) do
            if dist2(m, i, e) < gap * gap then return false end
        end
        return true
    end
    -- the nearest end first: it has the least room to find other ground, so it takes what is
    -- there and the two farther ones look for something else
    local order = { 1, 2, 3 }
    local mine = {}
    for k = 1, 3 do
        local lo, hi = BANDS[order[k]][1], BANDS[order[k]][2]
        -- every spot of the band, and of the band made wider (worked out when asked for)
        local GROW = { 0, 8, 16 }
        local pools = {}
        local function pool_of(g)
            if pools[g] == nil then
                local pool = {}
                local a, b = math.max(4, lo - GROW[g]) * 2, (hi + GROW[g]) * 2
                for i = 0, m.N - 1 do
                    local d = from[i]
                    if d ~= nil and d >= a and d <= b and not m.near15[i] and not m.meteor[i] and not m.tusk[i]
                        and spot_ok(m, i) and free(i) then
                        pool[#pool + 1] = i
                    end
                end
                pools[g] = pool
            end
            return pools[g]
        end
        -- biomes this area's ends already stand in, and the turf they stand on
        local used, used_turf = {}, {}
        for j = 1, k - 1 do
            if m.biome[mine[j]] ~= nil then used[m.biome[mine[j]]] = true end
            used_turf[m.tile[mine[j]]] = true
        end
        local function other_ground(i, level)
            local t = m.biome[i]
            return t ~= nil and not used[t] and (level < 2 or not used_turf[m.tile[i]])
                and square(m, i, PATCH, function(j) return m.biome[j] == t end)
        end
        local function apart(i, gap)
            for j = 1, k - 1 do
                if m.biome[mine[j]] == m.biome[i] and dist2(m, i, mine[j]) < gap * gap then return false end
            end
            return true
        end
        -- Other ground than the area's earlier ends comes first, then keeping away from the other
        -- areas' ends, then how far inland; for each the band, then wider, before settling for less.
        local pick
        local function try(want, gap)
            for g = 1, #GROW do
                local sub = {}
                for _, i in ipairs(pool_of(g)) do
                    if m.coast[i] >= want[2] and (gap == nil or off_others(i, gap))
                        and (want[1] == 0 or other_ground(i, want[1])) and (want[3] == 0 or apart(i, want[3])) then
                        sub[#sub + 1] = i
                    end
                end
                if #sub > 0 then
                    sub = by_loop(m, sub)
                    return sub[rng(#sub)]
                end
            end
        end
        local gaps = (#others > 0) and #AREA_GAP or 0
        for pass = 1, 2 do   -- 1: other ground (not for the area's first end), 2: any ground
            for a = 1, gaps + 1 do
                for _, want in ipairs(WANTS) do
                    if pick == nil and (want[1] > 0) == (pass == 1) and (k > 1 or pass == 2)
                        and (a > gaps or want[2] >= 3) then
                        pick = try(want, AREA_GAP[a])
                    end
                end
            end
        end
        if pick == nil then return nil end
        mine[k] = pick
        ends_all[#ends_all + 1] = pick
        take(m, pick)
        has_loop(m)
    end

    -- all three in one biome all the same: the outermost goes to the nearest other biome
    local g = m.biome[mine[1]]
    if g ~= nil and m.biome[mine[2]] == g and m.biome[mine[3]] == g then
        local far = 1
        for k = 2, 3 do
            if from[mine[k]] > from[mine[far]] then far = k end
        end
        local old = mine[far]
        -- as far from the other areas' ends as can be had: 45 tiles, 30, or just END_GAP
        local tiers = {}
        for a = 1, #AREA_GAP + 1 do tiers[a] = {} end
        for i = 0, m.N - 1 do
            local d = from[i]
            local t = m.biome[i]
            if d ~= nil and d <= OTHER_REACH * 2 and t ~= nil and t ~= g and dist2(m, i, centre) >= OTHER_MIN * OTHER_MIN
                and not m.near15[i] and not m.meteor[i] and not m.tusk[i] and spot_ok(m, i)
                and square(m, i, 3, function(j) return m.biome[j] == t end) then
                local okgap = true
                for _, e in ipairs(ends_all) do
                    if e ~= old and dist2(m, i, e) < END_GAP * END_GAP then okgap = false; break end
                end
                if okgap then
                    local a = 1
                    while AREA_GAP[a] ~= nil and not off_others(i, AREA_GAP[a]) do a = a + 1 end
                    tiers[a][#tiers[a] + 1] = { i, dist2(m, i, old) }
                end
            end
        end
        local pool = {}
        for a = 1, #tiers do
            if #tiers[a] > 0 then pool = tiers[a]; break end
        end
        if #pool > 0 then
            table.sort(pool, function(a, b)
                if a[2] ~= b[2] then return a[2] < b[2] end
                return a[1] < b[1]
            end)
            local close = {}
            for k = 1, math.min(#pool, OTHER_POOL) do close[k] = pool[k] end
            close = by_loop(m, close, 1)
            local new = close[rng(#close)][1]
            mine[far] = new
            for k, e in ipairs(ends_all) do
                if e == old then ends_all[k] = new end
            end
            for k, e in ipairs(m.cleared) do
                if e == old then table.remove(m.cleared, k); break end
            end
            take(m, new)
            has_loop(m)
        else
            m.notes[#m.notes + 1] = string.format("wormhole areas: the area around %s keeps its three wormholes in one biome (no other within reach)", where(m, centre))
        end
    end
    return mine
end

-- The rings: a loop of road still without a wormhole gets one from an area near it: an end that stands by no
-- loop, or by one that has another, moves beside it. Never the area's nearest end, and the new spot keeps the rules
-- of the others: safe ground 3 tiles inland, away from every other end, and not all three ends in one biome.
local function visit_loops(m, rng, away, ends, ends_all)
    for k, near in ipairs(m.loops or {}) do
        if not m.looped[k] then
            local list = {}
            for a = 1, AREAS do
                for j = 2, 3 do
                    local old = ends[a][j]
                    local alone = {}   -- the loops that have no other: the new spot must be beside them too
                    for _, other in ipairs(m.loops) do
                        local held = 0
                        for _, e in ipairs(ends_all) do held = held + (other[e] and 1 or 0) end
                        if other[old] and held < 2 then alone[#alone + 1] = other end
                    end
                    local one = m.biome[ends[a][1]] == m.biome[ends[a][5 - j]] and m.biome[ends[a][1]] or nil   -- the biome of both others
                    for i in pairs(near) do
                        local d = away[a][i]
                        local clear = d ~= nil and d <= OTHER_REACH * 2 and m.coast[i] >= 3 and not m.near15[i] and not m.meteor[i]
                            and not m.tusk[i] and (one == nil or m.biome[i] ~= one)
                        for _, other in ipairs(alone) do clear = clear and other[i] end
                        if clear and spot_ok(m, i) then
                            for b = 1, AREAS do
                                local gap = b == a and END_GAP or AREA_GAP[#AREA_GAP]
                                for _, e in ipairs(ends[b]) do
                                    if e ~= old and dist2(m, i, e) < gap * gap then clear = false end
                                end
                            end
                            if clear then list[#list + 1] = { i, d, a, j } end
                        end
                    end
                end
            end
            if #list > 0 then
                -- one of those the shortest walk from their area's centre
                table.sort(list, function(a, b)
                    if a[2] ~= b[2] then return a[2] < b[2] end
                    if a[1] ~= b[1] then return a[1] < b[1] end
                    if a[3] ~= b[3] then return a[3] < b[3] end
                    return a[4] < b[4]
                end)
                local new = list[rng(math.min(#list, OTHER_POOL))]
                local old = ends[new[3]][new[4]]
                ends[new[3]][new[4]] = new[1]
                for n, e in ipairs(ends_all) do
                    if e == old then ends_all[n] = new[1] end
                end
                for n, e in ipairs(m.cleared) do
                    if e == old then table.remove(m.cleared, n); break end
                end
                take(m, new[1])
                has_loop(m)
            end
        end
    end
end

---------------------------------------------------------------------------
-- The rare island wormhole
---------------------------------------------------------------------------

-- Spots on an island. Islands are small and full, and nothing on them is cleared: a spot is a
-- tile of the island's own ground with nothing on it, island on its four sides, and clear of
-- what the game builds there later. The spots with the fewest things on the tiles around them
-- are returned.
local function island_spots(m, test)
    local w = m.w
    local out, least = {}, nil
    for i = 0, m.N - 1 do
        if test(i) and not m.any[i] and not m.taken[i] and not m.road[i] and not m.meteor[i] and not m.close[i]
            and not m.later[i] and test(i - 1) and test(i + 1) and test(i - w) and test(i + w) then
            local n = 0
            for dy = -1, 1 do
                for dx = -1, 1 do
                    if m.any[i + dy * w + dx] then n = n + 1 end
                end
            end
            if least == nil or n < least then out, least = {}, n end
            if n == least then out[#out + 1] = i end
        end
    end
    return out
end

local function islands(m)
    local T = G.WORLD_TILES
    local list = {}

    -- Moon Quay: the island's own ground only, so never a dock
    if T.MONKEY_GROUND ~= nil then
        list[#list + 1] = { name = "Moon Quay", spots = function()
            return island_spots(m, function(j) return m.tile[j] == T.MONKEY_GROUND end)
        end }
    end

    -- Pearl's island: the land mass her house stands on, a few tiles from the house
    local house = (m.at["hermithouse_construction1"] or {})[1] or (m.at["hermithouse"] or {})[1]
    local pearl
    if house ~= nil then
        local w = m.w
        local best, bd
        for dy = -3, 3 do
            for dx = -3, 3 do
                local j = house + dy * w + dx
                local c = m.comp[j]
                if c ~= nil and c ~= m.main and (bd == nil or dx * dx + dy * dy < bd) then best, bd = c, dx * dx + dy * dy end
            end
        end
        pearl = best
        if pearl ~= nil then
            list[#list + 1] = { name = "Pearl's island", spots = function()
                return island_spots(m, function(j) return m.comp[j] == pearl and dist2(m, j, house) >= 25 end)
            end }
        end
    end

    -- the main Lunar Island: the biggest land mass off the mainland with Meteor or Pebble Beach
    -- turf, Pearl's island (also Pebble Beach) left out. The archipelago's islets are smaller.
    local lunar, ln = nil, 0
    local seen = {}
    for i = 0, m.N - 1 do
        local c = m.comp[i]
        if c ~= nil and c ~= m.main and c ~= pearl and not seen[c] and (m.tile[i] == T.METEOR or m.tile[i] == T.PEBBLEBEACH) then
            seen[c] = true
            if m.sizes[c] > ln then lunar, ln = c, m.sizes[c] end
        end
    end
    if lunar ~= nil then
        local danger = {}
        for _, p in ipairs(DANGER) do
            for _, i in ipairs(m.at[p] or {}) do danger[#danger + 1] = i end
        end
        list[#list + 1] = { name = "Lunar Island", spots = function()
            local near = {}
            local R = END_SAFE
            for _, d in ipairs(danger) do
                if m.comp[d] == lunar then
                    for dy = -R, R do
                        for dx = -R, R do near[d + dy * m.w + dx] = true end
                    end
                end
            end
            return island_spots(m, function(j) return m.comp[j] == lunar and not near[j] end)
        end }
    end
    return list
end

-- Returns the pair index, which of its ends moved, the island's name and the spot; or nil.
local function island_wormhole(m, rng, roll, pairs_)
    local pair, side = rng(#pairs_), rng(2)
    local list = islands(m)
    for k = #list, 2, -1 do
        local j = rng(k)
        list[k], list[j] = list[j], list[k]
    end
    if not (ISLAND >= 100 or (ISLAND > 0 and roll < ISLAND_CHANCE)) then return nil end
    if m.later == nil then return nil end   -- not known where the game builds later: none
    log("island wormhole: %s", m.later_note)
    if DEBUG then log("island wormhole: tiles kept free: %s", table.concat(m.later_tiles, " ")) end
    for _, isl in ipairs(list) do
        local spots = isl.spots()
        if #spots > 0 then
            return pair, side, isl.name, spots[rng(#spots)]
        end
        log("island wormhole: no room on %s", isl.name)
    end
    return nil
end

---------------------------------------------------------------------------
-- The two passes
---------------------------------------------------------------------------

-- Plans the wormholes. Returns the new marker list and the tiles to clear, or nil and why not.
local function plan_wormholes(m, rng)
    local centres, away, ends, why, ends_all
    for try = 0, RETRIES do
        centres = nil
        for _, apart in ipairs(APART) do
            centres, away = choose_centres(m, apart)
            if centres then
                if apart ~= APART[1] then log("wormhole areas: centres %d tiles apart (less land than usual)", apart) end
                break
            end
            why = away
        end
        if centres == nil then return nil, why end

        ends = {}
        local failed
        ends_all = {}
        m.taken, m.cleared, m.notes = {}, {}, {}
        has_loop(m)
        for a = 1, AREAS do
            ends[a] = choose_ends(m, rng, centres[a], away[a], ends_all)
            if ends[a] == nil then failed = centres[a]; break end
        end
        if failed == nil then break end
        -- no room for three ends there: leave that place out and choose again
        why = string.format("no room for three ends around %s", where(m, failed))
        ends = nil
        local fx, fy = failed % m.w, math.floor(failed / m.w)
        for dy = -BAN, BAN do
            for dx = -BAN, BAN do
                local nx, ny = fx + dx, fy + dy
                if nx >= 0 and nx < m.w and ny >= 0 and ny < m.h then m.banned[ny * m.w + nx] = true end
            end
        end
        if try < RETRIES then log("wormhole areas: %s, choosing again", why) end
    end
    if ends == nil then return nil, why end
    visit_loops(m, rng, away, ends, ends_all)
    for _, note in ipairs(m.notes) do log("%s", note) end
    m.areas = ends
    local area_of = {}
    for a = 1, AREAS do
        for k = 1, 3 do area_of[ends[a][k]] = a end
    end

    -- Which of an area's ends leads to which other area: the choice whose shortest pair is the
    -- longest, so no wormhole is a hop next door.
    local PERMS = { { 1, 2, 3 }, { 1, 3, 2 }, { 2, 1, 3 }, { 2, 3, 1 }, { 3, 1, 2 }, { 3, 2, 1 } }
    local slot = { {}, {}, {}, {} }   -- slot[a][b]: which of a's three links goes to b
    for a = 1, AREAS do
        local n = 0
        for b = 1, AREAS do
            if b ~= a then n = n + 1; slot[a][b] = n end
        end
    end
    local best, bmin = nil, -1
    for p1 = 1, 6 do for p2 = 1, 6 do for p3 = 1, 6 do for p4 = 1, 6 do
        local perm = { PERMS[p1], PERMS[p2], PERMS[p3], PERMS[p4] }
        local shortest = math.huge
        for _, l in ipairs(LINKS) do
            local a, b = l[1], l[2]
            local d = dist2(m, ends[a][perm[a][slot[a][b]]], ends[b][perm[b][slot[b][a]]])
            if d < shortest then shortest = d end
        end
        if shortest > bmin then best, bmin = perm, shortest end
    end end end end
    local pairs_ = {}
    for _, l in ipairs(LINKS) do
        local a, b = l[1], l[2]
        pairs_[#pairs_ + 1] = { ends[a][best[a][slot[a][b]]], ends[b][best[b][slot[b][a]]] }
    end

    local roll = rng()
    local pair, side, name, spot = island_wormhole(m, rng, roll, pairs_)
    if pair ~= nil then
        local old = pairs_[pair][side]
        for k, e in ipairs(m.cleared) do
            if e == old then table.remove(m.cleared, k); break end
        end
        pairs_[pair][side] = spot
        area_of[spot] = area_of[old]
        for _, area in ipairs(ends) do
            for k = 1, 3 do
                if area[k] == old then area[k] = spot end
            end
        end
        take(m, spot, true)
        log("island wormhole: pair %s now leads to %s at %s", string.char(64 + pair), name, where(m, spot))
    end

    if m.loops ~= nil then
        has_loop(m)
        local n = 0
        for k = 1, #m.loops do n = n + (m.looped[k] and 1 or 0) end
        log("wormhole areas: %d of the %d loops of road have a wormhole beside them", n, #m.loops)
    end
    for k, p in ipairs(pairs_) do
        log("wormhole pair %s, areas %d and %d: %s <-> %s", string.char(64 + k), area_of[p[1]], area_of[p[2]], where(m, p[1]), where(m, p[2]))
    end
    return pairs_
end

-- Plans the goose nests. Returns { { nest record, new tile, old tile, tiles from anything } }
-- for the nests to move, and the tiles of the nests that should have moved but had no room.
local function plan_nests(m, entities, wormholes)
    local list = entities["moose_nesting_ground"]
    if type(list) ~= "table" or #list == 0 then return {}, {} end
    local w, h = m.w, m.h
    local ponds = entities["pond"]
    local function set_piece(e)
        for _, p in ipairs(type(ponds) == "table" and ponds or {}) do
            if type(p) == "table" and p.x and p.z and (p.x - e.x) ^ 2 + (p.z - e.z) ^ 2 <= NEST_POND * NEST_POND then return true end
        end
        return false
    end
    local nests = {}   -- { record, tile, has a pond }
    for _, e in ipairs(list) do
        if type(e) == "table" and e.x and e.z then
            local i = math.floor(e.z / 4 + h / 2 + 0.5) * w + math.floor(e.x / 4 + w / 2 + 0.5)
            local s = snap(m, i)
            if s ~= nil then nests[#nests + 1] = { e, s, set_piece(e) } end
        end
    end
    local camps = tiles_of(m, { "walrus_camp" })

    -- Which stay: a nest stays unless a MacTusk camp, or a nest that already stays, is within the
    -- gap. Nests with a pond are looked at first, so of two it is the other that moves.
    local order = {}
    for k, n in ipairs(nests) do if n[3] then order[#order + 1] = k end end
    for k, n in ipairs(nests) do if not n[3] then order[#order + 1] = k end end
    local gap = NEST_GAP[1] * NEST_GAP[1]
    local stays, moving = {}, {}
    for _, k in ipairs(order) do
        local near = false
        for _, c in ipairs(camps) do
            if dist2(m, nests[k][2], c) < gap then near = true; break end
        end
        for _, j in ipairs(stays) do
            if near or dist2(m, nests[k][2], nests[j][2]) < gap then near = true; break end
        end
        if near then moving[#moving + 1] = k else stays[#stays + 1] = k end
    end

    -- What already gives a reason to go somewhere: a landmark, a camp, a nest. A wormhole or a
    -- cave entrance is a way to travel, not a reason, so land that has only those counts as empty.
    local reasons = {}
    for _, group in ipairs(LANDMARKS) do
        for _, i in ipairs(tiles_of(m, group)) do reasons[#reasons + 1] = i end
    end
    for _, c in ipairs(camps) do reasons[#reasons + 1] = c end

    local ground = {}
    for _, name in ipairs(NEST_GROUND) do
        if G.WORLD_TILES[name] ~= nil then ground[G.WORLD_TILES[name]] = true end
    end
    -- how much of each biome is such turf
    local all, good = {}, {}
    for i = 0, m.N - 1 do
        local b = m.pass[i] and m.biome[i]
        if b then
            all[b] = (all[b] or 0) + 1
            if ground[m.tile[i]] then good[b] = (good[b] or 0) + 1 end
        end
    end
    local function off_wormholes(i)
        for _, e in ipairs(wormholes) do
            if dist2(m, i, e) < NEST_WORMHOLE * NEST_WORMHOLE then return false end
        end
        return true
    end
    local spots = {}   -- every place a nest could go
    for i = 0, m.N - 1 do
        local b = m.biome[i]
        if m.pass[i] and ground[m.tile[i]] and b ~= nil and (good[b] or 0) >= all[b] * NEST_SHARE and not m.near8[i]
            and not m.meteor[i] and spot_ok(m, i) and off_wormholes(i) then
            spots[#spots + 1] = i
        end
    end
    -- The spot farthest (walking) from every reason and from the other nests, for nest k. With
    -- least: only land at least that many walking tiles from them all and from nest k itself.
    local function farthest(k, least)
        local own = least > 0 and walk(m, { nests[k][2] }, least) or {}
        local from = {}
        for _, i in ipairs(reasons) do from[#from + 1] = i end
        for j, n in ipairs(nests) do
            if j ~= k and not n.leaving then from[#from + 1] = n[2] end
        end
        local d = walk(m, from)
        local best, bd
        for _, need in ipairs(NEST_GAP) do
            for _, i in ipairs(spots) do
                local v = d[i]
                if v ~= nil and v >= least * 2 and own[i] == nil and (bd == nil or v > bd) and not m.taken[i] then
                    -- apart from the camps and from every other nest where it stands now, moved or
                    -- not; across a river counts too
                    local clear = true
                    for _, c in ipairs(camps) do
                        if dist2(m, i, c) < need * need then clear = false; break end
                    end
                    for j, n in ipairs(nests) do
                        if not clear or (j ~= k and dist2(m, i, n[2]) < need * need) then clear = false; break end
                    end
                    if clear then best, bd = i, v end
                end
            end
            if best ~= nil then break end
        end
        return best, bd
    end
    local moves, stuck = {}, {}
    local function move(k, best, bd)
        moves[#moves + 1] = { nests[k][1], best, nests[k][2], bd / 2 }
        nests[k][2], nests[k].leaving, nests[k].moved = best, nil, true
        take(m, best)
    end
    for _, k in ipairs(moving) do nests[k].leaving = true end   -- where they stand now holds nothing back
    for _, k in ipairs(moving) do
        local best, bd = farthest(k, 0)
        -- no room for this one: it stays, the next may still fit (it stands elsewhere)
        if best ~= nil then
            move(k, best, bd)
        else
            nests[k].leaving = nil
            stuck[#stuck + 1] = nests[k][2]
        end
    end

    -- Land still far from everything: the nest with the least to itself goes there, one without
    -- a pond before one with. It must have a landmark, a camp or a nest within NEST_SPARE tiles.
    for _ = 1, NEST_FILL do
        local pick, pd
        for k, n in ipairs(nests) do
            if not n.moved then
                local near = math.huge
                for _, i in ipairs(reasons) do near = math.min(near, dist2(m, n[2], i)) end
                for j, o in ipairs(nests) do
                    if j ~= k then near = math.min(near, dist2(m, n[2], o[2])) end
                end
                if near < NEST_SPARE * NEST_SPARE then
                    if n[3] then near = near + NEST_SPARE * NEST_SPARE end
                    if pd == nil or near < pd then pick, pd = k, near end
                end
            end
        end
        if pick == nil then break end
        local best, bd = farthest(pick, NEST_EMPTY)
        if best == nil then break end
        move(pick, best, bd)
    end
    return moves, stuck
end

local hooked = false     -- the save can be given other roads (the end of this file)
local level_set = nil    -- the settings of the world being made, as the game has them after every mod's changes
local new_roads = nil   -- the roads for the save, from the land pass of the world being generated
-- The same as the save holds them, made when they are planned: so a failure shows before the rest of the world
-- is planned around them, and nothing can fail when the save is written. (The game gives the land pass and the
-- save the same width and height: map/forest_map.lua.)
local new_saved = nil
-- The spawners a world is short of TUMBLE, as records for the game's list: in the rooms the game puts them in, on
-- bare land a tile from the water, off the roads and off the spots the wormholes and nests took. One by chance
-- among the tiles TUMBLE_GAP from every spawner; when there is none, the tile farthest from them. Returns the
-- records, how near the nearest of them stands to another spawner and how many had no tile that far; or nil and why.
local function plan_tumbleweeds(m, entities, rng)
    local w = m.w
    local have = {}   -- where the spawners stand, in tiles and parts of a tile
    for _, e in ipairs(entities["tumbleweedspawner"]) do
        if type(e) == "table" and e.x and e.z then have[#have + 1] = { e.x / 4 + w / 2, e.z / 4 + m.h / 2 } end
    end
    local spots = {}
    for i = 0, m.N - 1 do
        if m.pass[i] and TUMBLE_ROOMS[m.room[i] or ""] and m.biome_names[m.biome[i]] == TUMBLE_TASK
            and not m.taken[i] and not m.hard[i] and not m.road[i]
            and square(m, i, 1, function(j) return m.pass[j] end) then spots[#spots + 1] = i end
    end
    if #spots == 0 then return nil, "no free tile in the desert rooms that have them" end
    local far = TUMBLE_GAP ^ 2
    local new, nearest, tight = {}, math.huge, 0
    local function gap(e)   -- tiles from where e stands to the nearest spawner
        local d = math.huge
        for _, o in ipairs(have) do d = math.min(d, math.sqrt((o[1] - e.x / 4 - w / 2) ^ 2 + (o[2] - e.z / 4 - m.h / 2) ^ 2)) end
        return d
    end
    while #have < TUMBLE do
        local pool, best, bd = {}, nil, nil
        for _, i in ipairs(spots) do
            local x, y = i % w, math.floor(i / w)
            local d = math.huge
            for _, o in ipairs(have) do d = math.min(d, (o[1] - x) ^ 2 + (o[2] - y) ^ 2) end
            if d >= far then pool[#pool + 1] = i end
            if bd == nil or d > bd then best, bd = i, d end
        end
        if bd < 4 then break end   -- nothing left but tiles beside a spawner
        if #pool == 0 then tight = tight + 1 end
        -- Up to 1 unit off its tile's centre each way, as the game puts a room's things; on the centre itself
        -- when that would bring it inside the gap.
        local x, z = world_xz(m, #pool > 0 and pool[rng(#pool)] or best)
        local e = { x = math.floor((x + rng() * 2 - 1) * 100) / 100, z = math.floor((z + rng() * 2 - 1) * 100) / 100 }
        if gap(e) < TUMBLE_GAP then e = { x = x, z = z } end
        nearest = math.min(nearest, gap(e))
        new[#new + 1] = e
        have[#have + 1] = { e.x / 4 + w / 2, e.z / 4 + m.h / 2 }
    end
    return new, nearest, tight
end

local function for_save(m, lines)
    return ROADS.to_save({ width = m.w, height = m.h }, lines)
end

-- Uncompromising Mode's Hooded Forest, which that mod keeps roads out of: how many sides of it have land, counted
-- as for the swamp. nil: this world has none. One side: an edge of the land, and it stays road-free. Two or more:
-- the way from one part of the land to another goes through it, and so may the roads (roads.lua).
local function forest_sides(m, root)
    if m.listed == nil then return nil end
    local tasks = {}
    for id, node in pairs(root:GetNodes(true)) do
        local tags = type(node) == "table" and node.data and node.data.tags
        for _, t in ipairs(type(tags) == "table" and tags or {}) do
            if t == ROADS.THROUGH_TAG then tasks[tostring(id):match("^([^:]*)")] = true end
        end
    end
    local set, tiles = {}, {}
    for i = 0, m.N - 1 do
        if m.pass[i] and tasks[m.biome_names[m.biome[i]] or ""] then set[i] = true; tiles[#tiles + 1] = i end
    end
    if #tiles == 0 then return nil end
    local _, _, wide = ways_in(m, set, tiles)
    return #wide, #tiles
end

-- The network as lines, with the joined roads' main road among them; and a line for the log about that road.
local function lines_of(m, g)
    if not m.style.main then return ROADS.lines(g) end
    local wide, len, king, arms = ROADS.main_road(m, g)
    return ROADS.lines(g, wide), wide and string.format("roads: a main road of %d tiles, cobbled: from the spawn portal%s, %d arms on to the far ends of the roads",
        len, king and " to the Pig King" or "", arms) or "roads: no main road: no road comes near the spawn portal"
end

-- The first road plan. Returns the network, or nil when the game's roads stay.
local function join_roads(m, root, entities, lines, rng)
    if lines == nil then return nil end
    if #lines == 0 then
        log("roads: the game made none in this world, none are added")
        return nil
    end
    local ok, g, s, new, saved, main = G.pcall(function()
        m.style = ROADS.STYLES[STYLE]
        if m.style == nil then return nil, "no road style " .. tostring(STYLE) end
        local sides, tiles = forest_sides(m, root)
        m.through = sides ~= nil and sides >= 2
        if sides ~= nil then
            log("roads: the Hooded Forest (%d tiles) %s", tiles, m.through
                and string.format("lies between %d sides of the land: the roads take it as any ground", sides)
                or "is an edge of the land: it stays road-free")
        end
        m.places, m.bends = tiles_of(m, PLACES), BENDS
        for _, group in ipairs(LANDMARKS) do
            for _, i in ipairs(tiles_of(m, group)) do m.places[#m.places + 1] = i end
        end
        local g, s = ROADS.plan(m, entities, root, lines, CLUTTER, rng)
        if g == nil then return nil, s end
        local new, main = lines_of(m, g)
        return g, s, new, for_save(m, new), main
    end)
    if not ok then
        log("error in the road plan, the game's roads kept: %s", tostring(g))
        return nil
    elseif g == nil then
        log("roads: the game's roads kept (%s)", tostring(s))
        return nil
    end
    if s.shape then
        log("roads: style %s: %s; %d pieces, %d tiles of road before, %d now", STYLE, s.shape, s.after, s.length_before, s.length)
        mark_roads(m, new)
        new_roads, new_saved = new, saved
        m.loops = {}
        for k, l in ipairs(new) do
            local near = {}
            for i in pairs(ROADS.tiles(m, { l }, 0)) do
                for dy = -LOOP_NEAR, LOOP_NEAR do
                    for dx = -LOOP_NEAR, LOOP_NEAR do
                        if dx * dx + dy * dy <= LOOP_NEAR * LOOP_NEAR then near[i + dy * m.w + dx] = true end
                    end
                end
            end
            m.loops[k] = near
        end
        return g
    end
    log("roads: %d pieces joined into %d with %d new stretches (%d tiles of new road); %d small loops cut, %d zigzags straightened, %d stubs dropped, %d loose ends joined",
        s.before, s.after, s.joined, s.new, s.loops, s.bends, s.stubs, s.linked)
    if s.after > 1 then log("roads: %d pieces stay apart: between them is no land but what the game keeps roads out of, or no room for a road", s.after) end
    log("roads: led around %d things that stay, %d stretches left over them; spawn portal: %s; %s%d tiles of road before, %d after",
        s.mended, s.left, s.portal or "-", s.stone and "Moon Stone: " .. s.stone .. "; " or "", s.length_before, s.length)
    if (s.crossings or 0) > 0 then log("roads: %d of the new stretches cross ground the game keeps roads out of, to join pieces nothing else could", s.crossings) end
    if s.led then log("roads: %d loose ends that led nowhere go on to a place, %d short ones taken out", s.led, s.gone) end
    if main then log("%s", main) end
    mark_roads(m, new)
    new_roads, new_saved = new, saved
    return g
end

-- The second: a road to each wormhole area.
local function lead_roads(m, g, ends)
    local ok, s, new, saved, main = G.pcall(function()
        -- no lead through the rearranged swamp, nor over a camp the MacTusk meme added after the first road plan
        local closed = {}
        for i in pairs(m.swamp_ground or {}) do closed[i] = true end
        for _, i in ipairs(m.new_camps or {}) do closed[i] = true end
        local s, why = ROADS.plan_leads(m, g, m.areas, ends, closed)
        if s == nil then return nil, why end
        local new, main = lines_of(m, g)
        return s, new, for_save(m, new), main
    end)
    if not ok then
        log("error in the plan of the roads to the wormhole areas, none are added: %s", tostring(s))
    elseif s == nil then
        log("roads: none added to the wormhole areas (%s)", tostring(new))
    else
        log("roads: %d wormhole areas had a road near, a road led to %d more (%d tiles)%s; %d pieces, %d tiles in the end", s.had, s.led, s.new,
            #s.missed > 0 and string.format(", none to area %s: no open ground to it", table.concat(s.missed, " and ")) or "", s.after, s.length)
        if main then log("%s (with the roads to the wormhole areas)", main) end
        mark_roads(m, new)
        new_roads, new_saved = new, saved
    end
end

-- Takes the plants and loose things off the roads: those on a tile a road's line runs over, and those within
-- reach of the drawn road in the tiles beside it. A cobbled road is drawn 3 units wide with an edge of 1 on each
-- side (ROAD_PARAMETERS in constants.lua) and curves a little between its points; a trail is its edges alone,
-- 2 to 4 units wide (gamelogic.lua).
local ROAD_REACH = { [3] = 2.8 / 4 }   -- tiles from the line, by the road's weight
local TRAIL_REACH = 2 / 4
local function clear_roads(m, entities)
    local on = ROADS.tiles(m, new_roads, 0)
    local beside = ROADS.stretches(m, new_roads)
    local w, h = m.w, m.h
    local function reached(x, y, list)
        for _, s in ipairs(list or {}) do
            local vx, vy = s[3] - s[1], s[4] - s[2]
            local len2 = vx * vx + vy * vy
            local t = len2 > 0 and math.max(0, math.min(1, ((x - s[1]) * vx + (y - s[2]) * vy) / len2)) or 0
            local reach = ROAD_REACH[s[5]] or TRAIL_REACH
            if (s[1] + vx * t - x) ^ 2 + (s[2] + vy * t - y) ^ 2 <= reach * reach then return true end
        end
        return false
    end
    local gone = {}
    for prefab, list in pairs(entities) do
        if CLUTTER[prefab] and type(list) == "table" then
            for k, e in ipairs(list) do
                if type(e) == "table" and e.x and e.z then
                    local x, y = e.x / 4 + w / 2, e.z / 4 + h / 2
                    local tx, ty = math.floor(x + 0.5), math.floor(y + 0.5)
                    if (on[ty * w + tx] or reached(x, y, beside[ty * w + tx])) and ROADS.removable(CLUTTER, prefab, e, x - tx, y - ty) then gone[#gone + 1] = { list, k } end
                end
            end
        end
    end
    for k = #gone, 1, -1 do table.remove(gone[k][1], gone[k][2]) end   -- each list's from its end
    log("roads: took %d plants and loose things off them", #gone)
end

-- MacTusk overpopulation: TUSK_TIMES - 1 new camps packed around every camp the game made, each on a
-- free mainland tile of a room's own ground (not a set piece's) that can be walked to from the
-- camp, 2 tiles off the water, with no wormhole marker on it or beside it, TUSK_APART from every
-- other camp (one on an island too). Of such tiles the first kind that exists is used, one at
-- random:
--   1 to 3  TUSK_NEAR tiles from the camp, off the roads' strip, with on the 8 tiles around it
--           nothing, then only plants and loose things, then anything the rooms put there
--   4       the same distance, a tile off the road's line (a camp beside a road has little else)
--   5       up to TUSK_WIDE tiles from the camp, off the roads' strip, only plants and loose things around
-- A tile with anything but plants and loose things beside it may have no set piece's ground
-- within 2 tiles: a set piece's things sit anywhere on their tiles.
-- Returns the new camps' tiles and how many found no tile.
local function plan_tusks(m, rng, markers)
    local w = m.w
    local camps, all, new, missing = {}, {}, {}, 0
    for _, i in ipairs(m.at["walrus_camp"] or {}) do
        all[#all + 1] = i
        if m.pass[i] then camps[#camps + 1] = i end
    end
    if #camps == 0 then return nil, "no MacTusk camp on the mainland" end
    if m.listed == nil then return nil, "the rooms could not be read" end   -- a set piece's ground can't be told
    local marker = {}   -- the game's wormholes, which the entity index leaves out
    for _, e in ipairs(type(markers) == "table" and markers or {}) do
        marker[math.floor(e.z / 4 + m.h / 2 + 0.5) * w + math.floor(e.x / 4 + w / 2 + 0.5)] = true
    end
    local reach = TUSK_WIDE
    for _, c in ipairs(camps) do
        local near = walk(m, { c }, reach * 2)
        local cx, cy = c % w, math.floor(c / w)
        for _ = 2, TUSK_TIMES do
            local lists = { {}, {}, {}, {}, {} }
            for dy = -reach, reach do
                for dx = -reach, reach do
                    local x, y = cx + dx, cy + dy
                    local d = dx * dx + dy * dy
                    if x >= 1 and x < w - 1 and y >= 1 and y < m.h - 1 and d >= TUSK_NEAR[1] * TUSK_NEAR[1] and d <= reach * reach then
                        local i = y * w + x
                        local ok = near[i] ~= nil and (m.coast[i] or 0) >= 2 and not m.road_line[i] and not m.any[i] and m.listed[i]
                        local around = 1
                        for ey = -1, 1 do
                            for ex = -1, 1 do
                                local j = i + ey * w + ex
                                ok = ok and not marker[j]
                                if m.hard[j] then
                                    around = 3
                                elseif m.any[j] and around == 1 then
                                    around = 2
                                end
                            end
                        end
                        if ok and around == 3 then
                            -- bare ground off the rooms' lists is a set piece's: none within 2 tiles
                            for ey = -2, 2 do
                                for ex = -2, 2 do
                                    local j = i + ey * w + ex
                                    if x + ex >= 0 and x + ex < w and m.pass[j] and not m.listed[j] and not m.any[j] then ok = false end
                                end
                            end
                        end
                        for _, o in ipairs(all) do ok = ok and dist2(m, i, o) >= TUSK_APART * TUSK_APART end
                        if ok then
                            local kind
                            if d <= TUSK_NEAR[2] * TUSK_NEAR[2] then
                                kind = m.road[i] and 4 or around
                            elseif not m.road[i] and around < 3 then
                                kind = 5
                            end
                            if kind then lists[kind][#lists[kind] + 1] = i end
                        end
                    end
                end
            end
            local list = {}
            for k = 1, #lists do
                if #lists[k] > 0 then list = lists[k]; break end
            end
            if #list > 0 then
                local i = list[rng(#list)]
                all[#all + 1] = i
                new[#new + 1] = i
            else
                missing = missing + 1
            end
        end
    end
    return new, missing, #camps
end

local function land_pass(root, entities, width, height)
    new_roads, new_saved = nil, nil
    if root.wormholeprefab ~= "wormhole" then return end   -- caves link tentacle pillars: nothing of theirs is touched
    local seed = G.tonumber(G.rawget(G, "SEED")) or 1
    if ROAD == "mix" and ROAD_STYLE == nil then
        local roll = make_rng(seed + 49979687)() * 100
        for _, kind in ipairs(ROAD_MIX) do
            STYLE = kind[1]
            roll = roll - kind[2]
            if roll < 0 then break end
        end
        log("road kind for this world, by its seed: %s", STYLE)
    end
    local markers = entities["wormhole_MARKER"]
    local do_wormholes = WORMHOLES and type(markers) == "table" and #markers >= 2
    local do_nests = NESTS and type(entities["moose_nesting_ground"]) == "table"
    local do_roads = ROAD and STYLE ~= "vanilla"
    -- a world with no tumbleweed spawner has no desert for them or is set to have none: it gets none
    local spawners = entities["tumbleweedspawner"]
    local do_tumble = TUMBLE > 0 and hooked and type(spawners) == "table" and #spawners > 0 and #spawners < TUMBLE
    if do_tumble then
        -- The game thins or thickens the list for a world set to other than "default" after this pass runs
        -- (map/forest_map.lua), so such a world is the game's to count.
        local set = level_set and level_set.tumbleweed
        if set ~= nil and set ~= "default" then
            log("tumbleweed spawners: %d, left so: the world is set to \"%s\" tumbleweeds", #spawners, tostring(set))
            do_tumble = false
        end
    end
    -- (the thousandths of a draw: two streams' first draws differ by a fixed step, so the whole of it would tie the
    -- bees' place to the kind of roads)
    local do_bees = BEES > 0 and make_rng(seed + 67867967)() * 1000 % 1 * 100 < BEES
    if not (do_wormholes or do_nests or SWAMP or do_roads or do_tumble or TUSKS > 0 or do_bees) then return end

    local t0 = G.os and G.os.clock and G.os.clock() or nil
    local m = read_map(entities, width, height)
    m.ROAD = G.WORLD_TILES.ROAD
    m.taken, m.cleared, m.banned, m.notes = {}, {}, {}, {}
    m.road_time = 0
    local function timed(fn, ...)   -- adds a road step's time to m.road_time
        local from = t0 and G.os.clock()
        local result = fn(...)
        if t0 then m.road_time = m.road_time + G.os.clock() - from end
        return result
    end
    if m.main == 0 then return end
    local lines = read_roads(m)
    read_biomes(m, root)
    log("options: wormhole_areas=%s island_wormhole=%s spread_nests=%s swamp_zones=%s killer_bees=%s tusk_overpopulation=%s tumbleweed_min=%s roads=%s; %d road points, %s", tostring(WORMHOLES), tostring(ISLAND), tostring(NESTS), tostring(SWAMP), tostring(BEES), tostring(TUSKS), tostring(TUMBLE), ROAD and STYLE or "false", m.road_points, m.biome_note)

    -- The killer bees before the roads: with their hives in a corner a road may go through the biome.
    if do_bees and not m.roads_read then
        log("killer bees: left as the game made them (the roads could not be read)")
    elseif do_bees then
        local ok, moves, info, said = G.pcall(function()
            local moves, info = plan_bees(m, root, entities, markers, make_rng(seed + 86028121))
            if moves == nil then return nil, info end
            local lines = { string.format("killer bees: on one side of their biome (%d tiles, %s): %d of its %d hives moved to a corner of %d tiles, %.1f tiles from the way through; %d bee hives moved out of it",
                info.tiles, info.sides >= 2 and string.format("a way through between %d sides", info.sides) or "a dead end",
                info.moved, info.hives, info.size, info.gap, info.out) }
            if DEBUG then
                local function list_of(set)
                    local list = {}
                    for i = 0, m.N - 1 do
                        if set[i] then list[#list + 1] = (i % m.w) .. "," .. math.floor(i / m.w) end
                    end
                    return table.concat(list, " ")
                end
                lines[2] = "killer bees: their corner: " .. list_of(info.corner)
                local way = {}
                for _, i in ipairs(info.way) do way[i] = true end
                lines[3] = "killer bees: the way past them: " .. list_of(way)
            end
            return moves, info, lines
        end)
        if ok and moves ~= nil then
            for _, mv in ipairs(moves) do
                local e = mv[1]
                mv[4], mv[5] = e.x, e.z
                e.x, e.z = mv[2], mv[3]
            end
            local indexed, err = G.pcall(index_entities, m, entities)   -- swapped in whole, or not at all
            if indexed then
                -- a tile left empty is a room's ground again, not a set piece's
                for _, mv in ipairs(moves) do
                    local i = math.floor(mv[5] / 4 + m.h / 2 + 0.5) * m.w + math.floor(mv[4] / 4 + m.w / 2 + 0.5)
                    if not m.any[i] then m.listed[i] = true end
                end
                -- no road into the corner, nor within reach of the bees of a hive at its edge
                m.bee_task, m.bee_corner = BEE.TASK, {}
                for i in pairs(info.corner) do
                    for dy = -BEE.ROAD + 1, BEE.ROAD - 1 do
                        for dx = -BEE.ROAD + 1, BEE.ROAD - 1 do
                            if dx * dx + dy * dy < BEE.ROAD * BEE.ROAD then m.bee_corner[i + dy * m.w + dx] = true end
                        end
                    end
                end
                for _, l in ipairs(said) do log("%s", l) end
            else
                for _, mv in ipairs(moves) do mv[1].x, mv[1].z = mv[4], mv[5] end
                log("error after the killer bee plan, they are put back as the game made them: %s", tostring(err))
            end
        elseif ok then
            log("killer bees: left as the game made them (%s)", tostring(info))
        else
            log("error in the killer bee plan, they are left as the game made them: %s", tostring(moves))
        end
    end

    -- The roads first, then the swamp, whose things keep off them and whose way through follows
    -- them; the rest is planned around where its dangers end up.
    local network
    if do_roads and hooked then network = timed(join_roads, m, root, entities, lines, make_rng(seed + 15485863)) end
    if SWAMP and not m.roads_read then
        log("swamp: left as the game made it (its roads could not be read)")
    elseif SWAMP then
        local rng = make_rng(seed + 104729)
        -- the plan, every new position and every line for the log, before a record changes
        local ok, moves, info, said = G.pcall(function()
            local moves, info = plan_swamp(m, entities, rng)
            if moves == nil then return nil, info end
            for _, mv in ipairs(moves) do
                -- within a tile as the game puts a room's things: up to 1 unit off its centre
                local x, z = world_xz(m, mv[2])
                mv[3] = math.floor((x + rng() * 2 - 1) * 100) / 100
                mv[4] = math.floor((z + rng() * 2 - 1) * 100) / 100
            end
            local lines = {
                string.format("swamp: %d tiles, %s; edge zone %d tiles (to %.1f tiles deep), middle zone %d (to %.1f), centre %d (to %.1f); %d tiles across a zone's line by chance",
                    info.tiles, info.sides >= 2 and string.format("a way through between %d sides", info.sides)
                        or info.sides == 1 and "a dead end with one side to the land" or "no way in from the land",
                    info.sizes[1], info.t1, info.sizes[2], info.t2, info.sizes[3], info.deepest, info.crossed),
                string.format("swamp: rearranged %d things (%s; %d merm groups, %d spider groups); %d in or beside set pieces left alone",
                    #moves, info.counts, info.groups[1], info.groups[2], info.left),
            }
            if DEBUG then
                local list = {}
                for _, i in ipairs(info.way) do list[#list + 1] = (i % m.w) .. "," .. math.floor(i / m.w) end
                lines[3] = string.format("swamp: set pieces: %d bare tiles off the rooms' lists, %d of its things off their tile's centre; the way through: %s",
                    info.bare, info.loose, table.concat(list, " "))
            end
            return moves, info, lines
        end)
        if ok and moves ~= nil then
            local hard, any, at = m.hard, m.any, m.at
            for _, mv in ipairs(moves) do
                local e = mv[1]
                mv[5], mv[6] = e.x, e.z
                e.x, e.z = mv[3], mv[4]
            end
            local indexed, err = G.pcall(index_entities, m, entities)
            if indexed then
                for _, l in ipairs(said) do log("%s", l) end
                m.swamp_ground = info.ground   -- arranged round its roads: no new one goes through it
            else
                for _, mv in ipairs(moves) do mv[1].x, mv[1].z = mv[5], mv[6] end
                m.hard, m.any, m.at = hard, any, at
                log("error after the swamp plan, the swamp is put back as the game made it: %s", tostring(err))
            end
        elseif ok then
            log("swamp: left as the game made it (%s)", tostring(info))
        else
            log("error in the swamp plan, the swamp is left as the game made it: %s", tostring(moves))
        end
    end

    -- The meme world of MacTusk camps, before the rest: wormholes and nests then keep their
    -- distance from the new camps as from any camp.
    if not (TUSKS >= 100 or (TUSKS > 0 and make_rng(seed + 15485863)() < TUSK_CHANCE)) then
        -- not this world
    elseif not m.roads_read then
        log("MacTusk overpopulation: the game's camps kept (the roads could not be read)")
    else
        local ok, new, missing, were = G.pcall(plan_tusks, m, make_rng(seed + 32452843), markers)
        if ok and new ~= nil then
            local list = entities["walrus_camp"]
            local n0 = #list
            for _, i in ipairs(new) do
                local x, z = world_xz(m, i)
                list[#list + 1] = { x = x, z = z }
            end
            local indexed, err = G.pcall(index_entities, m, entities)
            if indexed then
                m.new_camps = new
                log("MacTusk overpopulation: %d camps became %d (%d found no place)", were, were + #new, missing)
            else
                for k = #list, n0 + 1, -1 do list[k] = nil end   -- the index is as it was: it is swapped in whole
                log("error after the MacTusk plan, the game's camps kept: %s", tostring(err))
            end
        elseif ok then
            log("MacTusk overpopulation: the game's camps kept (%s)", tostring(missing))
        else
            log("error in the MacTusk plan, the game's camps kept: %s", tostring(new))
        end
    end

    safety(m)
    local ok_later, note = G.pcall(later, m, entities)
    if ok_later then
        m.later_note = note
    else
        log("error reading what the game builds on the islands later, no island wormhole: %s", tostring(note))
    end
    local rng = make_rng(seed + 7919)

    -- Each part is planned whole before anything is changed, so a part that fails or errors
    -- leaves the game's own placement as it was.
    local ends = {}
    local pairs_
    if do_wormholes then
        local ok, r, why = G.pcall(plan_wormholes, m, rng)
        if ok and r ~= nil then
            pairs_ = r
        else
            if ok then
                log("wormhole areas: the game's own wormholes kept (%s)", tostring(why))
            else
                log("error in the wormhole plan, the game's own wormholes kept: %s", tostring(r))
            end
            m.taken, m.cleared = {}, {}
        end
    end
    if pairs_ ~= nil then
        local new = {}
        for _, p in ipairs(pairs_) do
            for k = 1, 2 do
                local x, z = world_xz(m, p[k])
                new[#new + 1] = { x = x, z = z }
                ends[#ends + 1] = p[k]
            end
        end
        entities["wormhole_MARKER"] = new
        log("wormhole areas: %d areas, %d pairs in place of the game's %d wormholes", AREAS, #pairs_, #markers)
    elseif type(markers) == "table" then
        for _, e in ipairs(markers) do
            if type(e) == "table" and e.x and e.z then
                local tx, ty = math.floor(e.x / 4 + width / 2 + 0.5), math.floor(e.z / 4 + height / 2 + 0.5)
                if tx >= 2 and tx < width - 2 and ty >= 2 and ty < height - 2 then
                    ends[#ends + 1] = ty * width + tx
                    take(m, ty * width + tx, true)   -- a nest must not land on a wormhole that stays
                end
            end
        end
    end

    if network ~= nil and m.style.lead and pairs_ ~= nil then timed(lead_roads, m, network, ends) end

    if do_nests then
        local before = #m.cleared
        local ok, moves, stuck = G.pcall(plan_nests, m, entities, ends)
        if ok then
            for _, i in ipairs(stuck) do
                log("goose nest at %s stays beside another nest or a MacTusk camp: no room %d tiles from them", where(m, i), NEST_GAP[#NEST_GAP])
            end
            for _, mv in ipairs(moves) do
                local x, z = world_xz(m, mv[2])
                mv[1].x, mv[1].z = x, z
                log("goose nest moved from %s to %s, %d tiles from anything", where(m, mv[3]), where(m, mv[2]), mv[4])
            end
        else
            log("error in the goose nest plan, nests left where they were: %s", tostring(moves))
            for k = #m.cleared, before + 1, -1 do m.cleared[k] = nil end
        end
    end

    if do_tumble then
        local rng_t = make_rng(seed + 32452843)
        local ok, new, near, tight = G.pcall(plan_tumbleweeds, m, entities, rng_t)
        if ok and new ~= nil then
            local before = #spawners
            for _, e in ipairs(new) do spawners[#spawners + 1] = e end
            log("tumbleweed spawners: the game placed %d, %d added in the Dragonfly's desert to make %d%s%s", before, #new, #spawners,
                #new > 0 and string.format(", the nearest %.1f tiles from another", near) or "",
                tight > 0 and string.format(" (%d of them with no tile %d from every other)", tight, TUMBLE_GAP) or "")
            if #spawners < TUMBLE then log("tumbleweed spawners: no room for more than %d", #spawners) end
        elseif ok then
            log("tumbleweed spawners: %d, none added (%s)", #spawners, tostring(near))
        else
            log("error in the tumbleweed plan, the game's %d spawners stay as they are: %s", #spawners, tostring(new))
        end
    end

    local removed = clear_spots(m, entities, m.cleared)
    if removed > 0 then log("cleared %d plants and loose things from %d spots", removed, #m.cleared) end
    if network ~= nil and m.style.clear then timed(clear_roads, m, entities) end
    if t0 then log("land pass took %.1f s%s", G.os.clock() - t0, m.road_time > 0 and string.format(", the roads %.2f s of it", m.road_time) or "") end
end

-- The game fills in save.map.roads from its own list as the last thing Generate does, so the new
-- roads go in after it. Generate also runs for the caves, and again when a world is thrown away:
-- each run starts with no roads planned, and a run that plans none keeps the game's.
if (ROAD and STYLE ~= "vanilla") or TUMBLE > 0 then
    local found, forest_map = G.pcall(G.require, "map/forest_map")
    if found and type(forest_map) == "table" and type(forest_map.Generate) == "function" then
        hooked = true
        local vanilla_generate = forest_map.Generate
        local function finish(save, ...)
            if new_saved ~= nil and type(save) == "table" and type(save.map) == "table" then
                save.map.roads = new_saved
                log("roads: %d roads saved in place of the game's", #new_saved)
            end
            new_roads, new_saved, level_set = nil, nil, nil
            return save, ...
        end
        forest_map.Generate = function(...)   -- prefab, map_width, map_height, tasks, level, level_type
            new_roads, new_saved = nil, nil
            local level = G.select(5, ...)
            level_set = type(level) == "table" and type(level.overrides) == "table" and level.overrides or nil
            return finish(vanilla_generate(...))
        end
    else
        log("roads and tumbleweed spawners as the game makes them: the game's world generation was not found")
    end
end

local vanilla_swap = Graph.SwapOutWormholeMarkers
Graph.SwapOutWormholeMarkers = function(self, entities, width, height, ...)
    local ok, err = G.pcall(land_pass, self, entities, width, height)
    if not ok then log("error in the land pass: %s", tostring(err)) end
    return vanilla_swap(self, entities, width, height, ...)
end
