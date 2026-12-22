-- Land placement: wormhole areas, the rare island wormhole, goose nests spread out.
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

local G = GLOBAL

local WORMHOLES = GetModConfigData("wormhole_areas")
local ISLAND = GetModConfigData("island_wormhole") or 0   -- 0 never, 1 one world in 100, 100 always
local NESTS = GetModConfigData("spread_nests")
local DEBUG = GetModConfigData("debug_map")
if not (WORMHOLES or NESTS) then
    return
end
-- The game loads map/network (the Graph class) only when generation starts, after mods.
G.pcall(G.require, "map/network")
local Graph = G.rawget(G, "Graph")
if Graph == nil or Graph.SwapOutWormholeMarkers == nil then
    print("[WorldLayout] land placement off: the game's wormhole linking was not found")
    return
end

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

    -- tiles holding something that must not be built over, and where each prefab stands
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
-- The game reads them back with WorldSim:GetRoad(index, join_islands) when it saves the map:
-- road count, weight, and the points' x and y in tiles. Marks the tiles along them.
local function read_roads(m)
    local ws = G.WorldSim
    local w, h = m.w, m.h
    local road = {}
    local points = 0
    local index, count = 0, 1
    while index < count do
        local ok, num, _, xs, ys = G.pcall(ws.GetRoad, ws, index, false)
        if not ok or type(num) ~= "number" or type(xs) ~= "table" or type(ys) ~= "table" then
            log("error reading the roads, wormholes and nests are placed without regard to them: %s", tostring(num))
            break
        end
        count = math.min(num, 1000)
        -- a road of fewer than 3 points is never saved, so never drawn (forest_map.lua keeps
        -- roads of at least 3 to 5 points)
        for k = 1, (#xs >= 3) and #xs or 0 do
            local x1, y1 = xs[k], ys[k]
            local x2, y2 = xs[k + 1] or x1, ys[k + 1] or y1
            if type(x1) == "number" and type(y1) == "number" and type(x2) == "number" and type(y2) == "number" then
                points = points + 1
                local steps = math.max(1, math.ceil(math.max(math.abs(x2 - x1), math.abs(y2 - y1)) * 2))
                for st = 0, steps do
                    local tx = math.floor(x1 + (x2 - x1) * st / steps + 0.5)
                    local ty = math.floor(y1 + (y2 - y1) * st / steps + 0.5)
                    for dy = -ROAD_CLEAR, ROAD_CLEAR do
                        for dx = -ROAD_CLEAR, ROAD_CLEAR do
                            local nx, ny = tx + dx, ty + dy
                            if nx >= 0 and nx < w and ny >= 0 and ny < h then road[ny * w + nx] = true end
                        end
                    end
                end
            end
        end
        index = index + 1
    end
    m.road, m.road_points = road, points
end

-- Biomes. The world is made of tasks ("Speak to the king", "Badlands"...), each a group of
-- rooms that can have different turf: what a player calls a biome is the task. Every room is a
-- node of the graph, named "task:number:room", and WorldSim:GetPointsForSite(id) gives its
-- tiles (the game populates rooms with it). m.biome[tile] is a number per task. When that
-- can't be read, the turf stands in for the biome.
local function read_biomes(m, root)
    local w, h = m.w, m.h
    local biome, keys, names, count, mapped = {}, {}, {}, 0, 0
    local ok, err = G.pcall(function()
        local ws = G.WorldSim
        for id in pairs(root:GetNodes(true)) do
            local task = tostring(id):match("^([^:]*)")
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
    m.biome, m.biomes, m.biome_names = biome, count, names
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
local function walk(m, sources, limit)
    local w, pass = m.w, m.pass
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
                if #sub > 0 then return sub[rng(#sub)] end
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
            local new = pool[rng(math.min(#pool, OTHER_POOL))][1]
            mine[far] = new
            for k, e in ipairs(ends_all) do
                if e == old then ends_all[k] = new end
            end
            for k, e in ipairs(m.cleared) do
                if e == old then table.remove(m.cleared, k); break end
            end
            take(m, new)
        else
            m.notes[#m.notes + 1] = string.format("wormhole areas: the area around %s keeps its three wormholes in one biome (no other within reach)", where(m, centre))
        end
    end
    return mine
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
    local centres, away, ends, why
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
        local ends_all, failed = {}, nil
        m.taken, m.cleared, m.notes = {}, {}, {}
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
    for _, note in ipairs(m.notes) do log("%s", note) end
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
        take(m, spot, true)
        log("island wormhole: pair %s now leads to %s at %s", string.char(64 + pair), name, where(m, spot))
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

local function land_pass(root, entities, width, height)
    if root.wormholeprefab ~= "wormhole" then return end   -- caves link tentacle pillars: nothing of theirs is touched
    local markers = entities["wormhole_MARKER"]
    local do_wormholes = WORMHOLES and type(markers) == "table" and #markers >= 2
    local do_nests = NESTS and type(entities["moose_nesting_ground"]) == "table"
    if not (do_wormholes or do_nests) then return end

    local t0 = G.os and G.os.clock and G.os.clock() or nil
    local m = read_map(entities, width, height)
    m.ROAD = G.WORLD_TILES.ROAD
    m.taken, m.cleared, m.banned, m.notes = {}, {}, {}, {}
    if m.main == 0 then return end
    read_roads(m)
    read_biomes(m, root)
    safety(m)
    local ok_later, note = G.pcall(later, m, entities)
    if ok_later then
        m.later_note = note
    else
        log("error reading what the game builds on the islands later, no island wormhole: %s", tostring(note))
    end
    local seed = G.tonumber(G.rawget(G, "SEED")) or 1
    local rng = make_rng(seed + 7919)

    log("options: wormhole_areas=%s island_wormhole=%s spread_nests=%s; %d road points, %s", tostring(WORMHOLES), tostring(ISLAND), tostring(NESTS), m.road_points, m.biome_note)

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

    local removed = clear_spots(m, entities, m.cleared)
    if removed > 0 then log("cleared %d plants and loose things from %d spots", removed, #m.cleared) end
    if t0 then log("land pass took %.1f s", G.os.clock() - t0) end
end

local vanilla_swap = Graph.SwapOutWormholeMarkers
Graph.SwapOutWormholeMarkers = function(self, entities, width, height, ...)
    local ok, err = G.pcall(land_pass, self, entities, width, height)
    if not ok then log("error in the land pass: %s", tostring(err)) end
    return vanilla_swap(self, entities, width, height, ...)
end
