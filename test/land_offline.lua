-- land_offline.lua <save file> [key=value ...]: run land.lua on a saved world, outside the game.
--   lua5.1 test/land_offline.lua ~/.cache/dsttest/out/<tag>_save.lua island_wormhole=100 seed=7
-- The save's wormholes are turned back into markers (the state land.lua sees in the game), the
-- pass runs, and the result is checked and printed: one "PAIR" line per wormhole pair and one
-- "NEST" line per goose nest, in tile coordinates. Exits nonzero when a check fails.
-- Options: wormhole_areas, island_wormhole, spread_nests, swamp_zones, killer_bees, tusk_overpopulation, tumbleweed_min, roads (as in modinfo.lua), seed,
-- style=vanilla|joined|rings (one road style for the run, whatever the option says).
-- tumbleweed_setting=rare|often|... is the world's own tumbleweed setting, handed to the wrapped Generate in its level.
-- roads=mix|joined|rings|false as the option has it (mix: joined, rings or the game's own, by the seed); true stands for joined.
-- plant=1 makes a 6x6 square of the swamp a set piece's ground (off the rooms' lists), to check
-- that nothing in or beside it is moved. With swamp_zones on, a swamp the pass leaves as the
-- game made it fails the run, unless swamp_left=1 says this world's swamp is one it can't do.
-- With killer_bees=100 a world with their biome fails when they are left in place, unless bees_left=1 says so too.
-- Roads come from the save (map.roads), served through a stand-in for WorldSim:GetRoad; the roads
-- the pass puts in the save in their place are the ones every distance to a road is checked against.
-- The game's scripts folder ($DST_SCRIPTS, default ~/.cache/dsttest/scripts) gives the spots the
-- game builds on later; without it that one check is skipped and says so.
-- Run from the mod's folder. A save is code: it is run with no globals.

local path = assert(arg[1], "usage: lua5.1 test/land_offline.lua <save file> [key=value ...]")
local opts = { wormhole_areas = true, island_wormhole = 1, spread_nests = true, swamp_zones = true, killer_bees = 50, tusk_overpopulation = 1, roads = true, debug_map = true, tumbleweed_min = 5 }
local seed, plant, swamp_left, bees_left, style, tumbleweed_setting
for k = 2, #arg do
    local key, v = arg[k]:match("^([%w_]+)=(.*)$")
    assert(key, "bad option " .. arg[k])
    if key == "style" then style = v elseif key == "tumbleweed_setting" then tumbleweed_setting = v elseif key == "roads" and v ~= "true" and v ~= "false" then opts.roads = v elseif v == "true" then v = true elseif v == "false" then v = false else v = assert(tonumber(v), "bad value " .. arg[k]) end
    if key == "seed" then seed = v elseif key == "plant" then plant = v elseif key == "swamp_left" then swamp_left = v elseif key == "bees_left" then bees_left = v elseif key == "style" then ROAD_STYLE = style elseif key ~= "tumbleweed_setting" then opts[key] = v end
end

local fh = assert(io.open(path, "rb"))
local src = fh:read("*a"):gsub("%z", "")
fh:close()
assert(src:byte(1) ~= 27, "not a text save")
local chunk = assert(loadstring(src))
setfenv(chunk, {})
local save = chunk()
local w, h = save.map.width, save.map.height

-- tiles: base64 of a header followed by w*h little-endian uint16, row by row
local B = {}
do
    local abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    for i = 1, #abc do B[abc:byte(i)] = i - 1 end
end
local function decode(s)
    local out, n = {}, 0
    local acc, bits = 0, 0
    for i = 1, #s do
        local v = B[s:byte(i)]
        if v then
            acc = acc * 64 + v; bits = bits + 6
            if bits >= 8 then
                bits = bits - 8
                local byte = math.floor(acc / 2 ^ bits)
                acc = acc - byte * 2 ^ bits
                n = n + 1; out[n] = byte
            end
        end
    end
    return out, n
end
local raw, nraw = decode(save.map.tiles)
local off = nraw - w * h * 2
assert(off >= 0, "tile data shorter than the map")
local tiles = {}
for i = 0, w * h - 1 do tiles[i] = raw[off + 2 * i + 1] + 256 * raw[off + 2 * i + 2] end

-- the game's land test (constants.lua tile ranges)
local function is_land(t)
    return (t >= 2 and t <= 127) or (t >= 256 and t <= 10497)
end

-- back to the state before the game links the markers
local ents = save.ents
local old = ents.wormhole or {}
local markers = {}
for _, e in ipairs(old) do markers[#markers + 1] = { x = e.x, z = e.z } end
ents.wormhole = nil
ents.wormhole_MARKER = #markers > 0 and markers or nil
local original = {}   -- copies: the pass must not change a marker it keeps
for k, e in ipairs(markers) do original[k] = { x = e.x, z = e.z } end

-- MacTusk camps as the game placed them
local camps_before = {}
for _, e in ipairs(ents.walrus_camp or {}) do camps_before[#camps_before + 1] = e end

-- goose nests as the game placed them. A nest with a pond beside it is a set piece.
local nests_before = {}
for _, e in ipairs(ents.moose_nesting_ground or {}) do
    local loose = true
    for _, p in ipairs(ents.pond or {}) do
        if (p.x - e.x) ^ 2 + (p.z - e.z) ^ 2 <= 6 * 6 then loose = false end   -- the layout: 5 units
    end
    nests_before[#nests_before + 1] = { e = e, x = e.x, z = e.z, loose = loose }
end

-- the swamp's things as the game placed them
local SWAMP_THINGS = { "marsh_tree", "marsh_bush", "tentacle", "reeds", "pond_mos", "mermhouse", "spiderden" }
local swamp_before, swamp_count = {}, {}
local tumble_before = {}   -- the game's tumbleweed spawners, as they stood
for _, e in ipairs(ents.tumbleweedspawner or {}) do tumble_before[#tumble_before + 1] = { e = e, x = e.x, z = e.z } end
for _, p in ipairs(SWAMP_THINGS) do
    swamp_count[p] = #(ents[p] or {})
    for _, e in ipairs(ents[p] or {}) do swamp_before[#swamp_before + 1] = { e = e, prefab = p, x = e.x, z = e.z } end
end

local Graph = {}
function Graph.SwapOutWormholeMarkers(self, entities)   -- as map/network.lua links them
    local list, first = {}, nil
    for _, d in ipairs(entities.wormhole_MARKER or {}) do
        if first == nil then first = d else list[#list + 1] = { first, d }; first = nil end
    end
    entities.wormhole_MARKER = nil
    self.pairs = list
end

-- the save's rooms: which tiles each one has (map.nodeidtilemap holds, per tile, the place of
-- the room's name in map.topology.ids), served through stand-ins for Graph:GetNodes and
-- WorldSim:GetPointsForSite
-- A room no longer lists a tile the game put something on (graphnode.lua: ReserveTile), so
-- those are left out here too. The squares the game took off for set pieces are not in a save.
local ids = save.map.topology.ids
local site_x, site_y, room_of = {}, {}, {}
local poly_x, poly_y = {}, {}   -- and their outlines, for WorldSim:GetSitePolygon
local holds = {}   -- tiles with something on them, before the pass
for _, list in pairs(ents) do
    for _, e in ipairs(list) do
        if type(e) == "table" and e.x and e.z then
            holds[math.floor(e.z / 4 + h / 2 + 0.5) * w + math.floor(e.x / 4 + w / 2 + 0.5)] = true
        end
    end
end
do
    local nraw_, n_ = decode(save.map.nodeidtilemap)
    local off_ = n_ - w * h * 2
    assert(off_ >= 0, "room map shorter than the map")
    for i = 0, w * h - 1 do
        local id = ids[nraw_[off_ + 2 * i + 1] + 256 * nraw_[off_ + 2 * i + 2]]
        if id ~= nil and is_land(tiles[i]) then room_of[i] = id end
    end
end
local function task_at(x, y)
    return room_of[y * w + x] and room_of[y * w + x]:match("^([^:]*)") or "?"
end
-- plant=1: the first 6x6 square of swamp with at least 4 of the swamp's things and 8 empty tiles
local planted = {}   -- its tiles
if plant then
    local thing = {}
    for _, b in ipairs(swamp_before) do
        thing[math.floor(b.z / 4 + h / 2 + 0.5) * w + math.floor(b.x / 4 + w / 2 + 0.5)] = true
    end
    local found
    for y = 8, h - 15 do
        for x = 8, w - 15 do
            if not found then
                local n, empty, all = 0, 0, true
                for dy = 0, 5 do
                    for dx = 0, 5 do
                        local i = (y + dy) * w + x + dx
                        all = all and task_at(x + dx, y + dy) == "Squeltch"
                        if thing[i] then n = n + 1 end
                        if not holds[i] then empty = empty + 1 end
                    end
                end
                if all and n >= 4 and empty >= 8 then found = { x, y } end
            end
        end
    end
    assert(found, "plant: no 6x6 square of swamp with 4 things in it")
    for dy = 0, 5 do
        for dx = 0, 5 do planted[(found[2] + dy) * w + found[1] + dx] = true end
    end
    print(string.format("PLANT a set piece's ground at %d,%d to %d,%d", found[1], found[2], found[1] + 5, found[2] + 5))
end
for i, id in pairs(room_of) do
    if not holds[i] and not planted[i] then
        if site_x[id] == nil then site_x[id], site_y[id] = {}, {} end
        site_x[id][#site_x[id] + 1] = i % w
        site_y[id][#site_y[id] + 1] = math.floor(i / w)
    end
end

-- the save's roads, as WorldSim:GetRoad gives them: points in tiles
local roads = {}
for _, r in pairs(save.map.roads or {}) do
    local xs, ys = {}, {}
    for k = 2, #r do xs[#xs + 1] = r[k][1] / 4 + w / 2; ys[#ys + 1] = r[k][2] / 4 + h / 2 end
    roads[#roads + 1] = { r[1], xs, ys }
end
local game_roads = roads
local function same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
local function copied(t)
    if type(t) ~= "table" then return t end
    local c = {}
    for k, v in pairs(t) do c[k] = copied(v) end
    return c
end
local roads_before = copied(save.map.roads)
-- how many of each prefab there were, and which stood where
local count_before, stood = {}, {}
for prefab, list in pairs(ents) do
    count_before[prefab] = #list
    for _, e in ipairs(list) do
        if type(e) == "table" and e.x and e.z then stood[e] = { prefab, e.x, e.z } end
    end
end
-- tiles from the centre of tile x,y to the nearest road line
local function road_dist(x, y)
    local best = math.huge
    for _, r in ipairs(roads) do
        local xs, ys = r[2], r[3]
        for k = 1, #xs do
            local ax, ay = xs[k], ys[k]
            local bx, by = xs[k + 1] or ax, ys[k + 1] or ay
            local vx, vy = bx - ax, by - ay
            local len2 = vx * vx + vy * vy
            local t = len2 > 0 and math.max(0, math.min(1, ((x - ax) * vx + (y - ay) * vy) / len2)) or 0
            local d = math.sqrt((ax + vx * t - x) ^ 2 + (ay + vy * t - y) ^ 2)
            if d < best then best = d end
        end
    end
    return best
end

-- the game's own Generate, as far as the pass is concerned: the land pass near its end, then the save
local root
local forest_map = { Generate = function(prefab, ...)
    GLOBAL.Graph.SwapOutWormholeMarkers(root, ents, w, h)
    return { ents = ents, map = { prefab = prefab, width = w, height = h, roads = save.map.roads } }, ...
end }
modimport = function(name) dofile(name) end

GLOBAL = {
    WorldSim = {
        GetTile = function(_, x, y) return tiles[y * w + x] end,
        GetSitePolygon = function(_, id) return poly_x[id], poly_y[id] end,
        GetPointsForSite = function(_, id) return site_x[id] or {}, site_y[id] or {}, {} end,
        GetRoad = function(_, index)
            local r = roads[index + 1]
            if r == nil then return #roads, 0, {}, {} end
            return #roads, r[1], r[2], r[3]
        end,
    },
    WORLD_TILES = save.map.world_tile_map,
    IsLandTile = is_land,
    Graph = Graph, SEED = seed or (save.meta and save.meta.seed) or 1,
    rawget = rawget, pcall = pcall, error = error, tonumber = tonumber, os = os, next = next,
    setmetatable = setmetatable, select = select,
    require = function(name) return name == "map/forest_map" and forest_map or nil end,   -- map/network: Graph is already here
}
GetModConfigData = function(name) return opts[name] end
local lines = {}
local real_print = print
print = function(s) lines[#lines + 1] = tostring(s); real_print(s) end
dofile("land.lua")
local no_roads = {}   -- rooms the game keeps roads out of
root = { wormholeprefab = "wormhole", GetNodes = function()
    local nodes = {}
    for k, id in ipairs(ids) do nodes[id] = { id = id, data = { tags = save.map.topology.nodes[k].tags } } end
    return nodes
end }
local hooded = {}     -- those of Uncompromising Mode's Hooded Forest: the mod's roads may take them where the forest is a way through
local canopy = {}     -- every room of that forest, road-free or not
for k, id in ipairs(ids) do
    local shut, open = false, false
    for _, t in pairs(save.map.topology.nodes[k].tags or {}) do shut, open = shut or t == "RoadPoison", open or t == "hoodedcanopy" end
    no_roads[id], hooded[id], canopy[id] = shut or nil, shut and open or nil, open or nil
end
for k, id in ipairs(ids) do
    poly_x[id], poly_y[id] = {}, {}
    for j, p in ipairs(save.map.topology.nodes[k].poly) do poly_x[id][j], poly_y[id][j] = p[1] / 4 + w / 2, p[2] / 4 + h / 2 end
end
local function forest_said()   -- what the pass said of the Hooded Forest: "through", "edge" or nil
    for _, l in ipairs(lines) do
        if l:find("the Hooded Forest", 1, true) then return l:find("lies between", 1, true) and "through" or "edge" end
    end
end
local made, second, third = forest_map.Generate("forest", "two", "three", nil, { overrides = { tumbleweed = tumbleweed_setting } })
print = real_print
assert(second == "two" and third == "three", "the wrapped Generate lost a return value")
if forest_said() == "through" then
    for id in pairs(hooded) do no_roads[id] = nil end
end
-- the killer bees' corner and the way past them, when the pass made one; the rest of their biome is then any ground for a road
local bee_corner, bee_way
for _, l in ipairs(lines) do
    for name, list in l:gmatch("killer bees: (their corner): (.*)") do bee_corner = list end
    for name, list in l:gmatch("killer bees: (the way past them): (.*)") do bee_way = list end
end
if bee_corner then
    local function set_of(list)
        local set = {}
        for x, y in list:gmatch("(%d+),(%d+)") do set[y * w + x] = true end
        return set
    end
    bee_corner, bee_way = set_of(bee_corner), set_of(bee_way)
    for _, id in ipairs(ids) do
        if id:match("^([^:]*)") == "Killer bees!" then no_roads[id] = nil end
    end
end
-- from here on `roads` are the saved ones
roads = {}
for _, r in pairs(made.map.roads) do
    local xs, ys = {}, {}
    for k = 2, #r do xs[#xs + 1] = r[k][1] / 4 + w / 2; ys[#ys + 1] = r[k][2] / 4 + h / 2 end
    roads[#roads + 1] = { r[1], xs, ys }
end

---------------------------------------------------------------------------
-- Checks
---------------------------------------------------------------------------

local failed = 0
local function check(ok, ...)
    if not ok then failed = failed + 1; print("FAIL " .. string.format(...)) end
end
local function tile_of(e)
    return math.floor(e.x / 4 + w / 2 + 0.5), math.floor(e.z / 4 + h / 2 + 0.5)
end
for _, l in ipairs(lines) do
    check(not l:find("error", 1, true), "the pass logged an error: %s", l)
end

local kept = false
for _, l in ipairs(lines) do
    if l:find("own wormholes kept", 1, true) then kept = true end
end
local island, island_x, island_y = nil, nil, nil
for _, l in ipairs(lines) do
    if island == nil then
        island, island_x, island_y = l:match("island wormhole: pair %u now leads to (.-) at (%d+),(%d+)")
    end
end
island_x, island_y = tonumber(island_x), tonumber(island_y)
local function on_island(e)
    return island ~= nil and e[1] == island_x and e[2] == island_y
end
if opts.wormhole_areas and kept then
    -- the game's own markers, untouched and in their order
    check(#root.pairs == math.floor(#original / 2), "%d pairs after keeping %d markers", #root.pairs, #original)
    for k, p in ipairs(root.pairs) do
        local a, b = original[2 * k - 1], original[2 * k]
        check(a and b and p[1].x == a.x and p[1].z == a.z and p[2].x == b.x and p[2].z == b.z, "kept pair %d is not the game's", k)
    end
end
if opts.wormhole_areas and not kept and #markers >= 2 then
    check(#root.pairs == 6, "%d pairs, expected 6", #root.pairs)
    local ends = {}
    local shore = 0   -- ends with water on a corner: only the island end may have that
    for _, p in ipairs(root.pairs) do
        for k = 1, 2 do
            local x, y = tile_of(p[k])
            ends[#ends + 1] = { x, y }
            local whole = true
            for dy = -1, 1 do
                for dx = -1, 1 do
                    whole = whole and is_land(tiles[(y + dy) * w + x + dx])
                end
            end
            if not whole then shore = shore + 1 end
            check(is_land(tiles[y * w + x]) and is_land(tiles[y * w + x - 1]) and is_land(tiles[y * w + x + 1])
                and is_land(tiles[(y - 1) * w + x]) and is_land(tiles[(y + 1) * w + x]),
                "wormhole at %d,%d: water beside it", x, y)
            check(tiles[y * w + x] ~= save.map.world_tile_map.MONKEY_DOCK, "wormhole at %d,%d stands on a dock", x, y)
        end
    end
    check(shore <= (island and 1 or 0), "%d wormholes have water on a corner", shore)
    for a = 1, #ends do
        for b = a + 1, #ends do
            local d2 = (ends[a][1] - ends[b][1]) ^ 2 + (ends[a][2] - ends[b][2]) ^ 2
            check(d2 >= 14 * 14 or on_island(ends[a]) or on_island(ends[b]), "wormholes at %d,%d and %d,%d are %d tiles apart",
                ends[a][1], ends[a][2], ends[b][1], ends[b][2], math.sqrt(d2))
        end
    end
    local found = 0
    for _, e in ipairs(ends) do
        if on_island(e) then found = found + 1 end
        check(road_dist(e[1], e[2]) >= 1.5, "wormhole at %d,%d is %.1f tiles from a road", e[1], e[2], road_dist(e[1], e[2]))
    end
    check(found == (island and 1 or 0), "%d wormholes stand where the island wormhole was logged", found)
    -- out of reach of meteor showers (67 units from the spawner) and of tallbirds (16 units from a nest)
    for _, p in ipairs(root.pairs) do
        for k = 1, 2 do
            for _, sp in ipairs(ents.meteorspawner or {}) do
                local d = math.sqrt((sp.x - p[k].x) ^ 2 + (sp.z - p[k].z) ^ 2)
                check(d > 67, "wormhole at %d,%d (units) is %.1f units from a meteor spawner", p[k].x, p[k].z, d)
            end
            for _, tb in ipairs(ents.tallbirdnest or {}) do
                local d = math.sqrt((tb.x - p[k].x) ^ 2 + (tb.z - p[k].z) ^ 2)
                check(d > 16, "wormhole at %d,%d (units) is %.1f units from a tallbird nest", p[k].x, p[k].z, d)
            end
            -- and of a MacTusk hunting party: 20 tiles from the camp (not the island end, across the water)
            local x, y = tile_of(p[k])
            for _, c in ipairs(ents.walrus_camp or {}) do
                local cx, cy = tile_of(c)
                check((cx - x) ^ 2 + (cy - y) ^ 2 > 20 * 20 or on_island({ x, y }), "wormhole at %d,%d is %.1f tiles from a MacTusk camp",
                    x, y, math.sqrt((cx - x) ^ 2 + (cy - y) ^ 2))
            end
        end
    end
    -- every two areas linked once: the areas come from the pass's own record of each end, and
    -- the logged ends must be the ones that came out
    local linked, links = {}, 0
    for _, l in ipairs(lines) do
        local letter, a, b, x1, y1, x2, y2 = l:match("wormhole pair (%u), areas (%d) and (%d): (%d+),(%d+) %b() <%-> (%d+),(%d+)")
        if letter then
            links = links + 1
            a, b = tonumber(a), tonumber(b)
            local key = math.min(a, b) * 10 + math.max(a, b)
            check(a ~= b and a >= 1 and b <= 4 and not linked[key], "pair %s links areas %d and %d again or to itself", letter, a, b)
            linked[key] = true
            local p = root.pairs[letter:byte() - 64]
            local ax, ay = tile_of(p[1])
            local bx, by = tile_of(p[2])
            check(ax == tonumber(x1) and ay == tonumber(y1) and bx == tonumber(x2) and by == tonumber(y2),
                "pair %s in the log is not the pair that came out", letter)
        end
    end
    check(links == 6, "%d pair lines in the log, expected 6", links)
    -- to look at, not checked: the biome (task, from the save) of each area's three ends
    local of_area = { {}, {}, {}, {} }
    for _, l in ipairs(lines) do
        local a, b, x1, y1, x2, y2 = l:match("wormhole pair %u, areas (%d) and (%d): (%d+),(%d+) %b() <%-> (%d+),(%d+)")
        if a then
            table.insert(of_area[tonumber(a)], task_at(tonumber(x1), tonumber(y1)) .. " @" .. x1 .. "," .. y1)
            table.insert(of_area[tonumber(b)], task_at(tonumber(x2), tonumber(y2)) .. " @" .. x2 .. "," .. y2)
        end
    end
    for a = 1, 4 do print(string.format("AREA %d: %s", a, table.concat(of_area[a], " | "))) end
    -- every area reaches three others: each end's partner is far away
    for _, p in ipairs(root.pairs) do
        local ax, ay = tile_of(p[1])
        local bx, by = tile_of(p[2])
        check((ax - bx) ^ 2 + (ay - by) ^ 2 >= 30 * 30, "pair %d,%d <-> %d,%d is a short hop", ax, ay, bx, by)
    end
    -- nothing that matters stands on a wormhole's tile
    local at = {}
    for _, e in ipairs(ends) do at[e[2] * w + e[1]] = true end
    for prefab, list in pairs(ents) do
        if prefab ~= "wormhole_MARKER" then
            for _, e in ipairs(list) do
                if type(e) == "table" and e.x and e.z then
                    local x, y = tile_of(e)
                    check(not at[y * w + x], "%s shares a tile with a wormhole at %d,%d", prefab, x, y)
                end
            end
        end
    end
    if opts.island_wormhole >= 100 then check(island ~= nil, "island wormhole forced on but not placed") end
    if opts.island_wormhole == 0 then check(island == nil, "island wormhole off but placed") end
end
-- No wormhole on what the game builds on the islands later: the Scion's arena on Pearl's island
-- and Pearl's new home on Moon Quay. The spots are the game's own: its two scripts are run
-- against stand-ins and turn their tables themselves, so land.lua's copy of them is not trusted.
do
    local scripts = os.getenv("DST_SCRIPTS") or (os.getenv("HOME") .. "/.cache/dsttest/scripts")
    local function copy(t)
        if type(t) ~= "table" then return t end
        local c = {}
        for k, v in pairs(t) do c[k] = copy(v) end
        return c
    end
    local any = {}   -- stands for everything of the game the scripts only store or call
    setmetatable(any, { __index = function() return any end, __call = function() return any end, __newindex = function() end })
    -- runs a component's script and its constructor; nil when the scripts folder is not there
    local function component(name, more)
        local fn = loadfile(scripts .. "/components/" .. name .. ".lua")
        if fn == nil then return nil end
        local env = { TILE_SCALE = 4, RADIANS = 180 / math.pi, FRAMES = 1 / 30, deepcopy = copy, Class = function(ctor) return ctor end,
            TheWorld = setmetatable({ ismastersim = true }, { __index = function() return any end }),
            ipairs = ipairs, pairs = pairs, next = next, math = math, table = table, assert = assert, print = function() end }
        for k, v in pairs(more or {}) do env[k] = v end
        setfenv(fn, setmetatable(env, { __index = function() return any end }))
        local self = {}
        fn()(self, any)
        return self
    end
    local function angle(a, b)   -- as the game reads it: from a to b, degrees
        a, b = (ents[a] or {})[1], (ents[b] or {})[1]
        if a == nil or b == nil then return nil end
        local tx, ty = tile_of(b)
        return math.atan2(b.z - a.z, b.x - a.x) * 180 / math.pi, tx, ty
    end
    local function seg_dist(x, z, p, q)
        local vx, vz = q[1] - p[1], q[2] - p[2]
        local len2 = vx * vx + vz * vz
        local t = len2 > 0 and math.max(0, math.min(1, ((x - p[1]) * vx + (z - p[2]) * vz) / len2)) or 0
        return math.sqrt((p[1] + vx * t - x) ^ 2 + (p[2] + vz * t - z) ^ 2)
    end
    local things = {}   -- { name, radius, point, point or nil }
    local turned = {}

    local a, tx, ty = angle("hermitcrab_marker", "beebox_hermit")
    local wall_src = io.open(scripts .. "/componentutil.lua")
    if a ~= nil and wall_src ~= nil then
        local wall = assert(loadstring("return " .. wall_src:read("*a"):match("WAGPUNK_ARENA_COLLISION_DATA = (%b{})")))()
        wall_src:close()
        local arena = component("wagpunk_arena_manager", { WAGPUNK_ARENA_COLLISION_DATA = wall })
        arena.storedangle_pearl = a
        arena:ApplyAllRotationTransformations()
        local ox, oz = (tx - w / 2) * 4, (ty - h / 2) * 4
        local big = { wagboss_robot = 3.5 }
        for prefab, list in pairs(arena.ARENA_ENTITIES) do
            if prefab ~= "wagpunk_floor_placerindicator" then   -- the floor the players lay, not a thing
                for _, v in ipairs(list) do things[#things + 1] = { prefab, big[prefab] or 0, { ox + v[1], oz + v[2] } } end
            end
        end
        local ws = arena.WALLSPOTS
        for k = 1, #ws do
            local v, n = ws[k], ws[k % #ws + 1]
            things[#things + 1] = { "the arena's wall", 0, { ox + v[1], oz + v[2] }, { ox + n[1], oz + n[2] } }
        end
        turned[#turned + 1] = string.format("arena %.0f", a)
    end
    a, tx, ty = angle("monkeyqueen", "monkeyisland_portal")
    if a ~= nil then
        local home = component("hermitcrab_relocation_manager")
        if home ~= nil then
            home.storedangle_monkey = a
            home:ApplyAllRotationTransformations()
            local ox, oz = (tx - w / 2) * 4, (ty - h / 2) * 4
            local big = { hermithouse = 3, meatrack_hermit = 1.5, beebox_hermit = 1.5, hermitcrab_lure_marker = 1 }
            for prefab, list in pairs(home.PEARLSETPIECE_MONKEYISLAND) do
                -- left out: the island's centre mark and her fishing marks out in the water, which clear nothing
                if prefab ~= "hermitcrab_marker" and prefab ~= "hermitcrab_marker_fishing" then
                    for _, v in ipairs(list) do things[#things + 1] = { "Pearl's " .. prefab, big[prefab] or 0, { ox + v[1], oz + v[2] } } end
                end
            end
            turned[#turned + 1] = string.format("home %.0f", a)
        end
    end
    if #things == 0 then
        print("LATER not checked: no game scripts in " .. scripts)
    else
        local least, what = math.huge, "?"
        for _, p in ipairs(root.pairs or {}) do
            for k = 1, 2 do
                for _, th in ipairs(things) do
                    local d = seg_dist(p[k].x, p[k].z, th[3], th[4] or th[3]) - th[2]
                    if d < least then least, what = d, th[1] end
                    check(d >= 6 - 1e-6, "wormhole at %d,%d (units) is %.1f units from %s, which the game builds later", p[k].x, p[k].z, d, th[1])
                end
            end
        end
        -- and the tiles land.lua kept free (it lists them when it places an island wormhole) are the
        -- ones around the game's spots: every land tile nearer than 6 units to one is listed, and no
        -- listed tile is farther than 7 (land.lua also counts the small things' own size, up to 1)
        local listed, n_listed = nil, 0
        for _, l in ipairs(lines) do
            local body = l:match("island wormhole: tiles kept free: (.*)")
            if body then
                listed = {}
                for x, y in body:gmatch("(%d+),(%d+)") do listed[y * w + x] = true; n_listed = n_listed + 1 end
            end
        end
        if listed ~= nil then
            local near, missed, wide = {}, 0, 0
            for _, th in ipairs(things) do
                local a, b = th[3], th[4] or th[3]
                local x0, y0 = tile_of({ x = math.min(a[1], b[1]) - 12, z = math.min(a[2], b[2]) - 12 })
                local x1, y1 = tile_of({ x = math.max(a[1], b[1]) + 12, z = math.max(a[2], b[2]) + 12 })
                for y = math.max(0, y0), math.min(h - 1, y1) do
                    for x = math.max(0, x0), math.min(w - 1, x1) do
                        local d = seg_dist((x - w / 2) * 4, (y - h / 2) * 4, a, b) - th[2]
                        local i = y * w + x
                        if near[i] == nil or d < near[i] then near[i] = d end
                    end
                end
            end
            for i, d in pairs(near) do
                if d < 6 - 1e-6 and is_land(tiles[i]) and not listed[i] then missed = missed + 1 end
            end
            for i in pairs(listed) do
                if near[i] == nil or near[i] > 7 + 1e-6 then wide = wide + 1 end
            end
            check(missed == 0, "%d land tiles within 6 units of what the game builds later are not kept free", missed)
            check(wide == 0, "%d tiles kept free are more than 7 units from anything the game builds later", wide)
            print(string.format("LATER %d tiles kept free, all and only those around the game's spots: %s", n_listed, (missed == 0 and wide == 0) and "yes" or "NO"))
        end
        print(string.format("LATER %d spots of the game's (%s), nearest wormhole %.1f units from %s", #things, table.concat(turned, ", "), least, what))
    end
end
for _, p in ipairs(root.pairs or {}) do
    local ax, ay = tile_of(p[1])
    local bx, by = tile_of(p[2])
    print(string.format("PAIR %d %d %d %d", ax, ay, bx, by))
end

-- MacTusk overpopulation: with the meme on, four more camps packed around each camp of the game's.
do
    local said, were, now, missing
    for _, l in ipairs(lines) do
        local a, b, c = l:match("MacTusk overpopulation: (%d+) camps became (%d+) %((%d+) found no place%)")
        if a then said, were, now, missing = l, tonumber(a), tonumber(b), tonumber(c) end
    end
    local camps = ents.walrus_camp or {}
    local old = {}
    for _, e in ipairs(camps_before) do old[e] = true end
    -- the mainland: the biggest piece of land, tiles joined on all 8 sides
    local piece, main, main_size = {}, nil, 0
    for s = 0, w * h - 1 do
        if is_land(tiles[s]) and piece[s] == nil then
            local q, qh = { s }, 1
            piece[s] = s
            while qh <= #q do
                local i = q[qh]; qh = qh + 1
                local x = i % w
                for dy = -1, 1 do
                    for dx = -1, 1 do
                        local j = i + dy * w + dx
                        if x + dx >= 0 and x + dx < w and j >= 0 and j < w * h and is_land(tiles[j]) and piece[j] == nil then piece[j] = s; q[#q + 1] = j end
                    end
                end
            end
            if #q > main_size then main, main_size = s, #q end
        end
    end
    local mainland = 0
    for _, e in ipairs(camps_before) do
        local x, y = tile_of(e)
        if piece[y * w + x] == main then mainland = mainland + 1 end
    end
    local kept = 0
    for _, e in ipairs(camps) do if old[e] then kept = kept + 1 end end
    check(kept == #camps_before, "%d of the game's %d MacTusk camps are still there", kept, #camps_before)
    if opts.tusk_overpopulation == 0 then check(said == nil, "MacTusk overpopulation off but done") end
    if said == nil then
        check(#camps == #camps_before, "%d MacTusk camps before, %d after, and the pass said nothing", #camps_before, #camps)
        check(opts.tusk_overpopulation ~= 100 or mainland == 0, "MacTusk overpopulation forced but not done (%d camps on the mainland)", mainland)
    else
        check(were == mainland, "the pass counts %d camps on the mainland, the world has %d", were, mainland)
        check(now == were * 5 - missing and #camps - #camps_before == now - were, "the pass says %d camps became %d (%d without a place), the world has %d more than before", were, now, missing, #camps - #camps_before)
        check(now > were, "MacTusk overpopulation added no camp")
        local standing = {}
        for _, list in pairs(ents) do
            for _, e in ipairs(list) do
                if type(e) == "table" and e.x and e.z then
                    local x, y = tile_of(e)
                    standing[y * w + x] = (standing[y * w + x] or 0) + 1
                end
            end
        end
        for _, p in ipairs(root.pairs or {}) do   -- the wormholes are not in ents here
            for k = 1, 2 do
                local x, y = tile_of(p[k])
                standing[y * w + x] = (standing[y * w + x] or 0) + 1
            end
        end
        local far, near, tight, added = 0, math.huge, 0, 0
        for _, e in ipairs(camps) do
            if not old[e] then
                local x, y = tile_of(e)
                check(piece[y * w + x] == main, "new MacTusk camp at %d,%d is not on the mainland", x, y)
                check(standing[y * w + x] == 1, "new MacTusk camp at %d,%d shares its tile with %d things", x, y, (standing[y * w + x] or 0) - 1)
                check(road_dist(x, y) >= 1, "new MacTusk camp at %d,%d is %.1f tiles from a road", x, y, road_dist(x, y))
                local home = math.huge
                for _, o in ipairs(camps_before) do
                    local ox, oy = tile_of(o)
                    home = math.min(home, math.sqrt((ox - x) ^ 2 + (oy - y) ^ 2))
                end
                added = added + 1
                if home <= 4.01 then tight = tight + 1 end
                check(home >= 2 and home <= 8.01, "new MacTusk camp at %d,%d is %.1f tiles from the nearest camp of the game's", x, y, home)
                far = math.max(far, home)
                for _, o in ipairs(camps) do
                    if o ~= e then
                        local ox, oy = tile_of(o)
                        local d = math.sqrt((ox - x) ^ 2 + (oy - y) ^ 2)
                        near = math.min(near, d)
                        check(d >= 2, "new MacTusk camp at %d,%d is %.1f tiles from another camp", x, y, d)
                    end
                end
            end
        end
        check(tight * 2 >= added, "only %d of the %d new MacTusk camps are within 4 tiles of a camp of the game's", tight, added)
        print(string.format("TUSKS %d camps became %d (%d without a place); %d of the %d new within 4 tiles of one of the game's, at most %.1f, camps at least %.1f apart", were, now, missing, tight, added, far, near))
    end
end

-- The swamp's zones. What the pass logged is used for two things only: how deep it says its
-- zones are, and the way through; the swamp, its border and the depths are worked out here.
do
    local zones, cleared, left, crossed
    local FUZZ = 2   -- land.lua's ZONE_FUZZ: tiles each side of a zone's line where a tile falls to either zone
    local way = {}
    local t1, t2
    for _, l in ipairs(lines) do
        local a, b = l:match("swamp: %d+ tiles, .- edge zone %d+ tiles %(to ([%d.]+) tiles deep%), middle zone %d+ %(to ([%d.]+)%)")
        if a then zones, t1, t2 = l, tonumber(a), tonumber(b) end
        crossed = crossed or tonumber(l:match("(%d+) tiles across a zone's line by chance"))
        local body = l:match("swamp: set pieces: .- the way through: (.*)")
        if body then
            for x, y in body:gmatch("(%d+),(%d+)") do way[#way + 1] = y * w + x end
        end
        cleared = (cleared or 0) + (tonumber(l:match("cleared (%d+) plants")) or tonumber(l:match("took (%d+) plants")) or 0)
        left = left or l:match("swamp: left as the game made it %((.*)%)")
    end
    local there = {}   -- still in the world: the wormholes and nests clear plants from their spots
    for _, p in ipairs(SWAMP_THINGS) do
        for _, e in ipairs(ents[p] or {}) do there[e] = true end
    end
    local moved = {}
    for _, b in ipairs(swamp_before) do
        if there[b.e] and (b.e.x ~= b.x or b.e.z ~= b.z) then moved[#moved + 1] = b end
    end
    check(opts.swamp_zones or #moved == 0, "%d of the swamp's things moved with the option off", #moved)
    check(zones ~= nil or #moved == 0, "%d of the swamp's things moved but the pass logged no zones", #moved)
    if opts.swamp_zones then
        check(zones ~= nil or (swamp_left and left ~= nil), "the swamp was not rearranged: %s", left or "the pass said nothing about it")
        check(zones == nil or #moved > 0, "the pass logged zones and moved nothing")
        if left then print("SWAMP left as the game made it: " .. left) end
    end
    -- nothing added, nothing taken away (the wormholes and nests clear plants from their spots)
    for _, p in ipairs(SWAMP_THINGS) do
        local now = #(ents[p] or {})
        if p == "marsh_tree" or p == "marsh_bush" then
            check(now <= swamp_count[p] and swamp_count[p] - now <= (cleared or 0), "%d %s before, %d after", swamp_count[p], p, now)
        else
            check(now == swamp_count[p], "%d %s before, %d after", swamp_count[p], p, now)
        end
    end
    if zones ~= nil then
        local T = save.map.world_tile_map
        -- the swamp: the marsh of its rooms and all the marsh joined to it
        local swamp, border, q0 = {}, {}, {}
        for i, id in pairs(room_of) do
            if id:match("^([^:]*)") == "Squeltch" and tiles[i] == T.MARSH then swamp[i] = true; q0[#q0 + 1] = i end
        end
        while #q0 > 0 do
            local i = table.remove(q0)
            for _, j in ipairs({ i - 1, i + 1, i - w, i + w }) do
                if tiles[j] == T.MARSH and not swamp[j] then swamp[j] = true; q0[#q0 + 1] = j end
            end
        end
        local n_swamp = 0
        for i in pairs(swamp) do
            n_swamp = n_swamp + 1
            local edge = false
            for dy = -1, 1 do
                for dx = -1, 1 do edge = edge or not swamp[i + dy * w + dx] end
            end
            if edge then border[#border + 1] = i end
        end
        -- depth: steps (8 ways) inside the swamp from its border and the way through.
        -- The pass walks with a diagonal step counting 1.5, so its depth is 1 to 1.5 times this.
        local depth, q = {}, {}
        for _, i in ipairs(border) do depth[i] = 0; q[#q + 1] = i end
        for _, i in ipairs(way) do
            check(swamp[i], "the way through leaves the swamp at %d,%d", i % w, math.floor(i / w))
            if depth[i] == nil then depth[i] = 0; q[#q + 1] = i end
        end
        local qh = 1
        while qh <= #q do
            local i = q[qh]; qh = qh + 1
            for dy = -1, 1 do
                for dx = -1, 1 do
                    local j = i + dy * w + dx
                    if swamp[j] and depth[j] == nil then depth[j] = depth[i] + 1; q[#q + 1] = j end
                end
            end
        end
        -- A swamp that is the only land between two parts of the mainland must get a way through
        -- that reaches both. The parts: land without the swamp, pieces of 400 tiles or more that
        -- touch the swamp along 3 tiles or more.
        do
            local part, parts = {}, {}
            for i = 0, w * h - 1 do
                if is_land(tiles[i]) and not swamp[i] and part[i] == nil then
                    local q2, qh2 = { i }, 1
                    part[i] = #parts + 1
                    local touch = 0
                    while qh2 <= #q2 do
                        local c = q2[qh2]; qh2 = qh2 + 1
                        if swamp[c - 1] or swamp[c + 1] or swamp[c - w] or swamp[c + w] then touch = touch + 1 end
                        for dy = -1, 1 do
                            for dx = -1, 1 do
                                local j = c + dy * w + dx
                                if j >= 0 and j < w * h and is_land(tiles[j]) and not swamp[j] and part[j] == nil then
                                    part[j] = #parts + 1; q2[#q2 + 1] = j
                                end
                            end
                        end
                    end
                    parts[#parts + 1] = { size = #q2, touch = touch }
                end
            end
            local reached, sides = {}, 0
            for _, i in ipairs(way) do
                for _, j in ipairs({ i - 1, i + 1, i - w, i + w }) do
                    if part[j] then reached[part[j]] = true end
                end
            end
            local missed = 0
            for k, p in ipairs(parts) do
                if p.size >= 400 and p.touch >= 3 then
                    sides = sides + 1
                    if not reached[k] then missed = missed + 1 end
                end
            end
            if sides >= 2 then
                check(zones:find("a way through", 1, true) ~= nil, "the swamp lies between %d parts of the land but got no way through", sides)
                check(missed == 0, "the way through does not reach %d of the %d parts of the land the swamp lies between", missed, sides)
            end
            print(string.format("SWAMP lies between %d parts of the land%s", sides, sides >= 2 and ": the only land from one to another" or ""))
        end
        local function nearest(i, list)   -- tiles, in a straight line
            local best = math.huge
            local x, y = i % w, math.floor(i / w)
            for _, j in ipairs(list) do
                local d = (j % w - x) ^ 2 + (math.floor(j / w) - y) ^ 2
                if d < best then best = d end
            end
            return math.sqrt(best)
        end
        -- everything standing now, by tile
        local standing = {}
        for prefab, list in pairs(ents) do
            for _, e in ipairs(list) do
                if type(e) == "table" and e.x and e.z then
                    local x, y = tile_of(e)
                    standing[y * w + x] = (standing[y * w + x] or 0) + 1
                end
            end
        end
        local is_moved = {}
        for _, b in ipairs(moved) do is_moved[b.e] = true end
        local of, bigs = {}, {}
        for _, p in ipairs(SWAMP_THINGS) do of[p] = {} end
        local least = { tentacle = math.huge, mermhouse = math.huge, spiderden = math.huge }
        for _, b in ipairs(moved) do
            local x, y = tile_of(b.e)
            local i = y * w + x
            of[b.prefab][#of[b.prefab] + 1] = i
            check(swamp[i] and tiles[i] == T.MARSH, "%s moved to %d,%d: not marsh in the swamp", b.prefab, x, y)
            check(standing[i] == 1, "%s moved to %d,%d, where %d things stand", b.prefab, x, y, standing[i] or 0)
            check(road_dist(x, y) >= 1.5, "%s moved to %d,%d, %.1f tiles from a road", b.prefab, x, y, road_dist(x, y))
            local cx, cz = (x - w / 2) * 4, (y - h / 2) * 4
            check(math.abs(b.e.x - cx) <= 1.01 and math.abs(b.e.z - cz) <= 1.01, "%s moved to %d,%d stands %.2f,%.2f off the tile's centre",
                b.prefab, x, y, b.e.x - cx, b.e.z - cz)
            if least[b.prefab] ~= nil then
                -- off the border and the way through: a walking depth of 3 tiles is 2.8 in a straight line
                local d = math.min(nearest(i, border), nearest(i, way))
                least[b.prefab] = math.min(least[b.prefab], d)
                check(d >= 2.8, "%s moved to %d,%d, %.1f tiles from the swamp's border or the way through", b.prefab, x, y, d)
                -- the zones' borders are fuzzy: FUZZ tiles into the edge zone at most, and never its first 3 tiles
                check((depth[i] or 0) * 1.5 >= math.max(3, t1 - FUZZ) - 1e-6, "%s moved to %d,%d in the edge zone (depth %d, the zone goes to %.1f)", b.prefab, x, y, depth[i] or 0, t1)
                if b.prefab ~= "tentacle" then
                    -- 6 walking tiles from the way through is 5.6 in a straight line
                    check(nearest(i, way) >= 5.6, "%s moved to %d,%d, %.1f tiles from the way through", b.prefab, x, y, nearest(i, way))
                end
            end
            if b.prefab == "pond_mos" or b.prefab == "mermhouse" or b.prefab == "spiderden" then bigs[#bigs + 1] = i end
        end
        for a = 1, #bigs do
            for b = a + 1, #bigs do
                local d = nearest(bigs[a], { bigs[b] })
                check(d >= 3, "ponds, merm houses or spider dens at %d,%d and %d,%d are %.1f tiles apart", bigs[a] % w, math.floor(bigs[a] / w),
                    bigs[b] % w, math.floor(bigs[b] / w), d)
            end
        end
        -- trees and bushes at the edges, tentacles further in, reeds deepest
        local function median(list)
            local d = {}
            for _, i in ipairs(list) do d[#d + 1] = depth[i] or 0 end
            table.sort(d)
            return d[math.ceil(#d / 2)] or 0
        end
        local plants = {}
        for _, p in ipairs({ "marsh_tree", "marsh_bush" }) do
            for _, i in ipairs(of[p]) do plants[#plants + 1] = i end
        end
        local at_edge = 0
        for _, i in ipairs(plants) do
            if (depth[i] or 0) < t1 + FUZZ then at_edge = at_edge + 1 end
        end
        check(#plants == 0 or at_edge >= 0.75 * #plants, "%d of %d trees and bushes in the edge zone or its fuzzy border", at_edge, #plants)
        check((crossed or 0) > 0, "the zones' borders are not fuzzy: no tile across a zone's line")
        check(#plants == 0 or #of.tentacle == 0 or median(of.tentacle) > median(plants), "tentacles (depth %d) are no deeper than trees and bushes (%d)",
            median(of.tentacle), median(plants))
        check(#of.reeds == 0 or #of.tentacle == 0 or median(of.reeds) >= median(of.tentacle), "reeds (depth %d) are less deep than tentacles (%d)",
            median(of.reeds), median(of.tentacle))
        local guarded = 0
        for _, i in ipairs(of.reeds) do
            check((depth[i] or 0) * 1.5 >= math.max(3, t1 - FUZZ) - 1e-6, "reeds moved to %d,%d in the edge zone", i % w, math.floor(i / w))
            local d = math.min(nearest(i, border), nearest(i, way))
            check(d >= 2.8, "reeds moved to %d,%d, %.1f tiles from the swamp's border or the way through", i % w, math.floor(i / w), d)
            if nearest(i, of.tentacle) <= 3 then guarded = guarded + 1 end
        end
        check(#of.tentacle < #of.reeds or guarded >= 0.95 * #of.reeds, "%d of %d reeds have a tentacle within 3 tiles", guarded, #of.reeds)
        -- merm houses and spider dens in groups, a spider group beside a merm group
        local function grouped(list)
            local n = 0
            for a, i in ipairs(list) do
                local rest = {}
                for b, j in ipairs(list) do
                    if a ~= b then rest[#rest + 1] = j end
                end
                if nearest(i, rest) <= 8 then n = n + 1 end
            end
            return n
        end
        check(#of.mermhouse < 2 or grouped(of.mermhouse) >= 0.8 * #of.mermhouse, "%d of %d merm houses have another within 8 tiles", grouped(of.mermhouse), #of.mermhouse)
        check(#of.spiderden < 2 or grouped(of.spiderden) >= 0.8 * #of.spiderden, "%d of %d spider dens have another within 8 tiles", grouped(of.spiderden), #of.spiderden)
        local rivals = math.huge
        for _, i in ipairs(of.mermhouse) do rivals = math.min(rivals, nearest(i, of.spiderden)) end
        check(#of.mermhouse == 0 or #of.spiderden == 0 or rivals <= 12, "the nearest spider den is %.1f tiles from a merm house", rivals)
        -- Set pieces' things stand where their layout says, a room's within 1 unit of its tile's
        -- centre: none of the swamp's things that stood further off was moved, nor anything within
        -- 2 tiles of one (or of such a pond), and nothing was moved there.
        local set_piece, n_set = {}, 0
        for _, prefab in ipairs({ "marsh_tree", "marsh_bush", "tentacle", "reeds", "pond_mos", "mermhouse", "spiderden", "pond" }) do
            for _, e in ipairs(ents[prefab] or {}) do
                if type(e) == "table" and e.x and e.z and not is_moved[e] then
                    local x, y = tile_of(e)
                    if swamp[y * w + x] and (math.abs(e.x - (x - w / 2) * 4) > 1.011 or math.abs(e.z - (y - h / 2) * 4) > 1.011) then
                        n_set = n_set + 1
                        for dy = -2, 2 do
                            for dx = -2, 2 do set_piece[(y + dy) * w + x + dx] = true end
                        end
                    end
                end
            end
        end
        local beside = 0
        for _, b in ipairs(swamp_before) do
            local bx, by = math.floor(b.x / 4 + w / 2 + 0.5), math.floor(b.z / 4 + h / 2 + 0.5)
            local off = math.abs(b.x - (bx - w / 2) * 4) > 1.011 or math.abs(b.z - (by - h / 2) * 4) > 1.011
            local stood = set_piece[by * w + bx]
            if stood and swamp[by * w + bx] then beside = beside + 1 end
            if there[b.e] then
                check(not (off or stood) or (b.e.x == b.x and b.e.z == b.z), "%s at %d,%d, in or beside a set piece, was moved", b.prefab, bx, by)
                local x, y = tile_of(b.e)
                check((b.e.x == b.x and b.e.z == b.z) or not set_piece[y * w + x], "%s moved to %d,%d, beside a set piece's thing", b.prefab, x, y)
            end
        end
        print(string.format("SETPIECES %d of the swamp's things off their tile's centre, %d in or beside them, none moved", n_set, beside))
        -- a set piece's ground (plant=1): nothing on or next to its bare tiles moved, nothing moved there
        local kept, n_planted = 0, 0
        for i in pairs(planted) do
            n_planted = n_planted + 1
            if not holds[i] then
                for _, b in ipairs(swamp_before) do
                    local bx, by = math.floor(b.x / 4 + w / 2 + 0.5), math.floor(b.z / 4 + h / 2 + 0.5)
                    local near = math.abs(bx - i % w) <= 1 and math.abs(by - math.floor(i / w)) <= 1
                    if near then
                        kept = kept + 1
                        check(b.e.x == b.x and b.e.z == b.z, "%s at %d,%d beside a set piece's ground was moved", b.prefab, bx, by)
                    end
                    local x, y = tile_of(b.e)
                    check(near or math.abs(x - i % w) > 1 or math.abs(y - math.floor(i / w)) > 1, "%s moved to %d,%d beside a set piece's ground", b.prefab, x, y)
                end
            end
        end
        if n_planted > 0 then
            check(kept > 0, "the planted set piece had nothing beside it to keep")
            local said = 0
            for _, l in ipairs(lines) do said = tonumber(l:match("(%d+) in or beside set pieces left alone")) or said end
            check(said > 0, "the pass left nothing alone beside the planted set piece")
        end
        print(string.format("SWAMP %d tiles, %d way tiles; moved %d of %d; trees and bushes in the edge zone %d of %d; nearest to border or way: tentacle %.1f, merm house %.1f, spider den %.1f tiles; depth (median) trees %d, tentacles %d, reeds %d; reeds with a tentacle within 3 tiles %d of %d; merm house to nearest den %.1f",
            n_swamp, #way, #moved, #swamp_before, at_edge, #plants, least.tentacle, least.mermhouse, least.spiderden,
            median(plants), median(of.tentacle), median(of.reeds), guarded, #of.reeds, rivals))
    end
end

-- The killer bees' corner: where the hives stand now, against the ways into their biome worked out here from the
-- rooms (not with the pass's sides), and what else moved.
do
    local said, left
    for _, l in ipairs(lines) do
        said = said or l:match("killer bees: on one side")
        left = left or l:match("killer bees: left as the game made them %((.*)%)")
    end
    local biome, hives, moved_any = {}, 0, 0
    for i, id in pairs(room_of) do if id:match("^([^:]*)") == "Killer bees!" then biome[i] = true end end
    for e, from in pairs(stood) do
        if (from[1] == "wasphive" or from[1] == "beehive") and (e.x ~= from[2] or e.z ~= from[3]) then moved_any = moved_any + 1 end
    end
    if not said then
        check(moved_any == 0, "%d bee hives moved, and the pass said nothing of it", moved_any)
        if opts.killer_bees >= 100 then
            print("BEES left: " .. tostring(left))
            check(next(biome) == nil or bees_left, "the killer bees were left where they are")
        end
    else
        check(opts.killer_bees > 0, "the killer bees moved with the option off")
        local gate = {}   -- the biome's tiles that touch other land, but for a stray tile of another room
        for i in pairs(biome) do
            for _, j in ipairs({ i - 1, i + 1, i - w, i + w }) do
                if room_of[j] and not biome[j] then gate[#gate + 1] = i; break end
            end
        end
        local function near(x, y, list)
            local best = math.huge
            for _, i in ipairs(list) do best = math.min(best, math.sqrt((i % w - x) ^ 2 + (math.floor(i / w) - y) ^ 2)) end
            return best
        end
        local way = {}
        for i in pairs(bee_way) do way[#way + 1] = i end
        local at, to_gate, to_way, to_road, strays, apart, n_at = {}, math.huge, math.huge, math.huge, 0, math.huge, {}
        local corner_yellow, valley_yellow = 0, 0
        for e, from in pairs(stood) do
            local x, y = tile_of(e)
            local i = y * w + x
            local fx, fy = math.floor(from[2] / 4 + w / 2 + 0.5), math.floor(from[3] / 4 + h / 2 + 0.5)
            local did = e.x ~= from[2] or e.z ~= from[3]
            if from[1] == "wasphive" and biome[fy * w + fx] then
                hives = hives + 1
                if bee_corner[i] then
                    at[#at + 1] = { x, y }
                    to_gate, to_way, to_road = math.min(to_gate, near(x, y, gate)), math.min(to_way, near(x, y, way)), math.min(to_road, road_dist(x, y))
                    check(is_land(tiles[i]) and biome[i], "killer bee hive at %d,%d is not in its biome", x, y)
                else
                    strays = strays + 1
                    check(not did, "killer bee hive moved to %d,%d, out of the corner", x, y)
                end
                if did then check(math.abs(e.x / 4 + w / 2 - x) <= 0.2526 and math.abs(e.z / 4 + h / 2 - y) <= 0.2526, "killer bee hive off its tile's centre at %d,%d", x, y) end
            elseif from[1] == "wasphive" then
                check(not did, "a killer bee hive of another biome moved from %d,%d", fx, fy)
            elseif from[1] == "beehive" then
                if did then check(biome[fy * w + fx] and not bee_corner[i], "bee hive moved from %d,%d to %d,%d", fx, fy, x, y) end
                if bee_corner[i] then corner_yellow = corner_yellow + 1 elseif biome[i] then valley_yellow = valley_yellow + 1 end
            end
            if did and from[1] == "wasphive" or from[1] ~= "wasphive" then n_at[i] = (n_at[i] or 0) + 1 end
        end
        for a = 1, #at do
            check((n_at[at[a][2] * w + at[a][1]] or 0) <= 1, "killer bee hive on a tile with another thing at %d,%d", at[a][1], at[a][2])
            for b = 1, a - 1 do apart = math.min(apart, math.sqrt((at[a][1] - at[b][1]) ^ 2 + (at[a][2] - at[b][2]) ^ 2)) end
        end
        check(#at > 0 and strays <= hives / 10, "%d of %d killer bee hives are not in the corner", strays, hives)
        check(to_way >= 4, "a killer bee hive %.1f tiles from the way past them", to_way)
        check(to_road >= 2.5, "a killer bee hive %.1f tiles from a road", to_road)
        for k, r in ipairs(roads) do
            for j = 1, #r[2] do
                check(not bee_corner[math.floor(r[3][j] + 0.5) * w + math.floor(r[2][j] + 0.5)], "road %d goes into the killer bees' corner", k)
            end
        end
        print(string.format("BEES %d hives, %d in the corner, %d not; nearest to a way in %.1f, to the way past %.1f, to a road %.1f; bee hives in the corner %d, in the rest %d; hives %.1f apart",
            hives, #at, strays, to_gate, to_way, to_road, corner_yellow, valley_yellow, apart))
    end
end

-- The roads. Worked out here from the saved roads, the tiles and the rooms, not with roads.lua's code.
do
    local PORTAL_NEAR, AREA_NEAR = 6, 8    -- roads.lua's promises, in tiles
    local LOOP_AREA = 200
    -- what a road may take away, and what has no body to walk around
    local PLANT, OPEN = {}, {}
    for p in ([[evergreen evergreen_sparse evergreen_normal evergreen_tall evergreen_short deciduoustree twiggytree marsh_tree
        grass sapling twigs flint rocks cutgrass flower flower_evil berrybush berrybush2 berrybush_juicy marsh_bush fireflies
        red_mushroom green_mushroom blue_mushroom carrot_planted cactus oasis_cactus houndbone rock1 rock2 rock_flintless rock_moon
        rock_ice goldnugget succulent_plant marbletree burntground_faded scorchedground driftwood_log driftwood_small1 driftwood_small2
        seashell moon_tree sapling_moon rock_avocado_bush moonglass_rock bullkelp_beachedroot dead_sea_bones hooded_fern]]):gmatch("%S+") do PLANT[p] = true end
    for p in ([[spawnpoint_multiplayer spawnpoint_master deerspawningground meteorspawner buzzardspawner tumbleweedspawner marshmist
        grassgekko beefalo babybeefalo lightninggoat rabbit perd ghost backupcatcoonden bigshadowtentacle beefaloherd spawnpoint
        extracanopyspawner lightrays_canopy]]):gmatch("%S+") do OPEN[p] = true end

    -- nothing but plants and loose things is gone, and no more than the pass said
    local gone, said = 0, 0
    for _, l in ipairs(lines) do
        said = said + (tonumber(l:match("cleared (%d+) plants")) or tonumber(l:match("took (%d+) plants")) or 0)
    end
    for prefab, n in pairs(count_before) do
        -- the tumbleweed spawners and the MacTusk camps may be more than they were: they have their own checks
        if prefab ~= "wormhole_MARKER" and prefab ~= "tumbleweedspawner" and prefab ~= "walrus_camp" then
            local now = #(ents[prefab] or {})
            check(now == n or (PLANT[prefab] and now < n), "%d %s before, %d after", n, prefab, now)
            gone = gone + n - now
        end
    end
    check(gone == said, "%d things gone, the pass said %d", gone, said)

    local kept_line
    for _, l in ipairs(lines) do kept_line = kept_line or l:match("the game's roads kept %((.*)%)") end
    local replaced = made.map.roads ~= save.map.roads
    check(same(save.map.roads, roads_before), "the game's own list of roads was changed in place")
    if type(opts.roads) == "string" and style == nil then   -- the option names the style, or lets the seed pick
        for _, l in ipairs(lines) do style = style or l:match("road kind for this world, by its seed: (%a+)") or l:match("options: .- roads=(%a+);") end
        if opts.roads == "mix" then check(style == "joined" or style == "rings" or style == "vanilla", "the mix gave style %s", tostring(style))
        else check(style == opts.roads, "option roads=%s, the pass used %s", opts.roads, tostring(style)) end
    end
    if not opts.roads or style == "vanilla" then
        check(not replaced and same(made.map.roads, roads_before), "roads changed with the option off or the vanilla style")
        for _, l in ipairs(lines) do check(not l:find("] roads:", 1, true), "the road step spoke with the option off: %s", l) end
    else
        check(replaced, "the roads were not rewritten: %s", kept_line or "the pass said nothing about it")
    end
    if replaced then
        local N = w * h
        -- the mainland: the biggest land mass, 8 ways
        local main, size = {}, 0
        do
            local seen = {}
            for s = 0, N - 1 do
                if is_land(tiles[s]) and not seen[s] then
                    local q, k, part = { s }, 1, { [s] = true }
                    seen[s] = true
                    while k <= #q do
                        local i = q[k]; k = k + 1
                        for dy = -1, 1 do
                            for dx = -1, 1 do
                                local j = i + dy * w + dx
                                if j >= 0 and j < N and is_land(tiles[j]) and not seen[j] then seen[j] = true; part[j] = true; q[#q + 1] = j end
                            end
                        end
                    end
                    if #q > size then main, size = part, #q end
                end
            end
        end
        -- The Hooded Forest is a way through for certain when, with it taken out, the mainland falls into two or more
        -- big parts that each touch it: then the pass must have said so (a forced "edge" would cut such a part off).
        -- Worked out from the turf, not with the pass's count of sides.
        do
            local n_turf, turf, most = {}, nil, 0
            for i, id in pairs(room_of) do
                if canopy[id] then
                    n_turf[tiles[i]] = (n_turf[tiles[i]] or 0) + 1
                    if n_turf[tiles[i]] > most then turf, most = tiles[i], n_turf[tiles[i]] end
                end
            end
            if turf ~= nil then
                local function forest(i) return main[i] and (tiles[i] == turf or canopy[room_of[i]]) end
                local seen, parts = {}, 0
                for s0 in pairs(main) do
                    if not seen[s0] and not forest(s0) then
                        local q, k, touch = { s0 }, 1, {}
                        seen[s0] = true
                        while k <= #q do
                            local i = q[k]; k = k + 1
                            for _, j in ipairs({ i - 1, i + 1, i - w, i + w }) do
                                if forest(j) then touch[j] = true
                                elseif main[j] and not seen[j] then seen[j] = true; q[#q + 1] = j end
                            end
                        end
                        local t = 0
                        for _ in pairs(touch) do t = t + 1 end
                        if #q >= 400 and t >= 6 then parts = parts + 1 end
                    end
                end
                check(parts < 2 or forest_said() == "through", "the Hooded Forest parts the mainland in %d, the pass said %s", parts, tostring(forest_said()))
            end
        end
        local function samples(r, fn)   -- 20 to a tile
            for k = 1, #r[2] - 1 do
                local x1, y1, x2, y2 = r[2][k], r[3][k], r[2][k + 1], r[3][k + 1]
                local n = math.max(1, math.ceil(math.max(math.abs(x2 - x1), math.abs(y2 - y1)) * 20))
                for s = 0, n do fn(x1 + (x2 - x1) * s / n, y1 + (y2 - y1) * s / n) end
            end
        end
        local function tile(x, y) return math.floor(y + 0.5) * w + math.floor(x + 0.5) end
        local was, on = {}, {}
        -- rings keep none of the game's roads, so nothing is excused for having been one
        if style ~= "rings" then
            for _, r in ipairs(game_roads) do samples(r, function(x, y) was[tile(x, y)] = true end) end
        end
        local shut = {}   -- ground of the rooms the game keeps roads out of
        for i, id in pairs(room_of) do if no_roads[id] then shut[i] = true end end
        -- a joined road may cross such a room to join two pieces, when the pass says it did; never the Oasis desert,
        -- nor a Hooded Forest at the edge of the land
        local crossings = 0
        for _, l in ipairs(lines) do crossings = tonumber(l:match("roads: (%d+) of the new stretches cross ground")) or crossings end
        local off, inside, crossed = 0, 0, 0
        for k, r in ipairs(roads) do
            check(type(r[1]) == "number" and #r[2] >= 3, "road %d has weight %s and %d points", k, tostring(r[1]), #r[2])
            local last
            samples(r, function(x, y)
                local i = tile(x, y)
                if i ~= last then
                    last = i
                    on[i] = true
                    if not main[i] then off = off + 1; check(off > 3, "road %d is off the mainland at %d,%d", k, i % w, math.floor(i / w)) end
                    if shut[i] and not was[i] then
                        if crossings > 0 and tostring(room_of[i]):match("^([^:]*)") ~= "Lightning Bluff" and not hooded[room_of[i]] then crossed = crossed + 1
                        else
                            inside = inside + 1
                            check(inside > 3, "road %d goes into %s at %d,%d, where the game puts none", k, room_of[i], i % w, math.floor(i / w))
                        end
                    end
                end
            end)
        end
        check(off == 0 and inside == 0, "%d road tiles off the mainland, %d in rooms without roads", off, inside)
        check((crossings > 0) == (crossed > 0), "the pass said %d crossings of rooms without roads, %d road tiles are in such rooms", crossings, crossed)
        check(roads[1] ~= nil and (roads[1][1] == 3 or game_roads[1][1] ~= 3), "the main road is not the first any more")

        -- pieces: roads that share a point
        local piece, at = {}, {}
        local function top(k) while piece[k] ~= k do k = piece[k] end return k end
        local meet = {}   -- roads' lines that go through each point
        for k, r in ipairs(roads) do
            piece[k] = k
            for j = 1, #r[2] do
                local key = string.format("%.2f,%.2f", r[2][j], r[3][j])
                if at[key] then piece[top(k)] = top(at[key]) else at[key] = k end
                meet[key] = (meet[key] or 0) + ((j == 1 or j == #r[2]) and 1 or 2)
            end
        end
        local n_pieces = 0
        for k in ipairs(roads) do if top(k) == k then n_pieces = n_pieces + 1 end end
        local before, first_after, after, portal
        local joined = style == nil or style == "joined"   -- the other styles drop roads on purpose
        for _, l in ipairs(lines) do
            local a, b = l:match("roads: (%d+) pieces joined into (%d+)")
            if a then before, first_after = tonumber(a), tonumber(b) end
            after = tonumber(l:match("; (%d+) pieces, %d+ tiles in the end")) or tonumber(l:match("roads: style .-; (%d+) pieces,")) or after
            portal = portal or l:match("spawn portal: ([^;]*);")
        end
        after = after or first_after
        check(n_pieces == after, "the roads are in %d pieces, the pass said %s", n_pieces, tostring(after))
        for key, n in pairs(meet) do check(n <= 6, "%d roads meet at %s", n, key) end

        -- Open ground: 3 tiles wide, on the mainland, off the rooms without roads, nothing that stays on
        -- it. No two pieces of road may have it between them, nor the portal or a wormhole area and a road.
        local cobbled, cobbled_len = {}, 0   -- the stretches saved as road, not trail
        for _, r in ipairs(roads) do
            for k = 1, r[1] == 3 and #r[2] - 1 or 0 do
                local s = { r[2][k], r[3][k], r[2][k + 1], r[3][k + 1] }
                cobbled[#cobbled + 1] = s
                cobbled_len = cobbled_len + math.sqrt((s[3] - s[1]) ^ 2 + (s[4] - s[2]) ^ 2)
            end
        end
        local function to_cobbles(x, y)
            local best = math.huge
            for _, s in ipairs(cobbled) do
                local vx, vy = s[3] - s[1], s[4] - s[2]
                local l2 = vx * vx + vy * vy
                local t = l2 > 0 and math.max(0, math.min(1, ((x - s[1]) * vx + (y - s[2]) * vy) / l2)) or 0
                best = math.min(best, (s[1] + vx * t - x) ^ 2 + (s[2] + vy * t - y) ^ 2)
            end
            return math.sqrt(best)
        end
        local taken = {}
        for prefab, list in pairs(ents) do
            if not OPEN[prefab] then
                for _, e in ipairs(list) do
                    if type(e) == "table" and e.x and e.z then
                        local x, y = e.x / 4 + w / 2, e.z / 4 + h / 2
                        local i = tile(x, y)
                        local dx, dy = math.abs(x - i % w) * 4, math.abs(y - math.floor(i / w)) * 4
                        -- a set piece's plant stands off its tile's centre and stays
                        if not PLANT[prefab] or dx > 1.011 or dy > 1.011 or e.id or e.scenario then taken[i] = prefab
                        else
                            check(not on[i], "%s left standing on a road at %d,%d", prefab, i % w, math.floor(i / w))
                            check(to_cobbles(x, y) > 0.6, "%s left standing on a cobbled road's edge at %d,%d", prefab, i % w, math.floor(i / w))
                        end
                    end
                end
            end
        end
        -- A set piece's plants stand off their tile's centre or carry an id: the road step takes none of them.
        -- (The clearing round a wormhole does.)
        do
            local here, worms = {}, {}
            for _, list in pairs(ents) do for _, e in ipairs(list) do here[e] = true end end
            for _, p in ipairs(root.pairs or {}) do
                for k = 1, 2 do worms[#worms + 1] = { tile_of(p[k]) } end
            end
            for e, from in pairs(stood) do
                local x, y = from[2] / 4 + w / 2, from[3] / 4 + h / 2
                local tx, ty = math.floor(x + 0.5), math.floor(y + 0.5)
                if not here[e] and from[1] ~= "wormhole_MARKER" and on[ty * w + tx]
                    and (math.abs(x - tx) * 4 > 1.011 or math.abs(y - ty) * 4 > 1.011 or e.id or e.scenario) then
                    local near = false
                    for _, p in ipairs(worms) do near = near or (math.abs(p[1] - tx) <= 2 and math.abs(p[2] - ty) <= 2) end
                    check(near, "a set piece's %s was taken off the road at %.1f,%.1f", from[1], x, y)
                end
            end
        end
        local left = 0
        for i in pairs(on) do
            if taken[i] then
                if was[i] then left = left + 1 else check(false, "a new road runs over %s at %d,%d", taken[i], i % w, math.floor(i / w)) end
            end
        end
        local open = {}
        for i in pairs(main) do
            local ok = true
            for dy = -1, 1 do
                for dx = -1, 1 do
                    local j = i + dy * w + dx
                    ok = ok and main[j] and not shut[j] and not taken[j]
                end
            end
            open[i] = ok
        end
        local function reach(from)   -- open tiles reached from the given tiles and from within 2 of them
            local seen, q, k = {}, {}, 1
            for _, i in ipairs(from) do
                for dy = -2, 2 do
                    for dx = -2, 2 do
                        local j = i + dy * w + dx
                        if open[j] and not seen[j] then seen[j] = true; q[#q + 1] = j end
                    end
                end
            end
            while k <= #q do
                local i = q[k]; k = k + 1
                for _, j in ipairs({ i - 1, i + 1, i - w, i + w }) do
                    if open[j] and not seen[j] then seen[j] = true; q[#q + 1] = j end
                end
            end
            return seen
        end
        local tiles_of_piece = {}
        for k, r in ipairs(roads) do
            local t = tiles_of_piece[top(k)] or {}
            tiles_of_piece[top(k)] = t
            samples(r, function(x, y) if t[#t] ~= tile(x, y) then t[#t + 1] = tile(x, y) end end)
        end
        local apart = {}
        for k in pairs(tiles_of_piece) do apart[#apart + 1] = k end
        for a = 1, joined and #apart - 1 or 0 do
            local seen = reach(tiles_of_piece[apart[a]])
            for b = a + 1, #apart do
                local met
                for _, i in ipairs(tiles_of_piece[apart[b]]) do if seen[i] then met = i end end
                check(met == nil, "two pieces of road have open ground between them, near %d,%d", (met or 0) % w, math.floor((met or 0) / w))
            end
        end
        local function to_road(e)
            local x, y = tile_of(e)
            return road_dist(x, y), y * w + x
        end
        local all_on = {}
        for i in pairs(on) do all_on[#all_on + 1] = i end
        local from_roads
        local function served(what, ends, near, quiet)
            local best, reachable = math.huge, false
            for _, e in ipairs(ends) do
                local d, i = to_road(e)
                best = math.min(best, d)
                if d > near then
                    from_roads = from_roads or reach(all_on)
                    for dy = -4, 4 do
                        for dx = -4, 4 do reachable = reachable or from_roads[i + dy * w + dx] end
                    end
                end
            end
            check(quiet or best <= near + 0.75 or not reachable, "%s is %.1f tiles from a road, with open ground to it", what, best)
            return best
        end
        local p = (ents.multiplayer_portal or ents.spawnpoint_master or {})[1]
        -- the rings style says so when no ring had room by the portal
        local no_portal_ring = false
        for _, l in ipairs(lines) do no_portal_ring = no_portal_ring or (l:find("rings, .- none by the spawn portal") ~= nil) end
        local portal_at = p and served("the spawn portal", { p }, PORTAL_NEAR, no_portal_ring) or -1
        if portal == "led there" or portal == "had one" then check(portal_at <= PORTAL_NEAR + 0.75, "the pass says the portal has a road, it is %.1f tiles away", portal_at) end
        -- The joined roads' main road: cobbled, as long as the pass said, by the portal and, when it said so, by the Pig King.
        if joined then
            local long, king
            for _, l in ipairs(lines) do
                local n = l:match("a main road of (%d+) tiles, cobbled")
                if n then long, king = tonumber(n), l:find("to the Pig King", 1, true) ~= nil end
            end
            check((long ~= nil) == (#cobbled > 0) and math.abs((long or 0) - cobbled_len) <= 1.5, "the pass said a main road of %s tiles, %.0f are cobbled", tostring(long), cobbled_len)
            check(long ~= nil or portal_at > PORTAL_NEAR + 0.75, "the portal has a road, but there is no main road")
            for _, e in ipairs({ long and p or false, king and (ents.pigking or {})[1] or false }) do
                if e then
                    local x, y = tile_of(e)
                    check(to_cobbles(x, y) <= 13, "the main road passes %.1f tiles from %s", to_cobbles(x, y), e == p and "the portal" or "the Pig King")
                end
            end
        end
        -- The Moon Stone gets a road where its ground takes one: Uncompromising Mode's Hooded Forest. Its room in
        -- the game is road-free, and there the pass leads none to it.
        local stone, stone_said = (ents.moonbase or {})[1], nil
        for _, l in ipairs(lines) do stone_said = stone_said or l:match("Moon Stone: ([^;]*);") end
        if stone ~= nil then
            local x, y = tile_of(stone)
            local room
            for r = 0, 3 do   -- the Moon Stone stands on its set piece: the room is that of the listed tiles round it
                for dy = -r, r do
                    for dx = -r, r do room = room or room_of[(y + dy) * w + x + dx] end
                end
            end
            if joined and hooded[room] and not no_roads[room] then
                local at = served("the Moon Stone", { stone }, PORTAL_NEAR)
                check(stone_said ~= nil or at <= PORTAL_NEAR + 0.75, "the pass said nothing of a road to the Moon Stone in the Hooded Forest, %.1f tiles from one", at)
                if stone_said == "led there" then check(at <= PORTAL_NEAR + 0.75, "the pass says it led a road to the Moon Stone, it is %.1f tiles away", at) end
            elseif no_roads[room] then
                check(stone_said == nil, "the pass spoke of a road to a Moon Stone in a road-free room: %s", tostring(stone_said))
            end
        end
        local area_at = {}
        if opts.wormhole_areas and not kept and #markers >= 2 then
            local of = { {}, {}, {}, {} }
            for _, l in ipairs(lines) do
                local letter, a, b = l:match("wormhole pair (%u), areas (%d) and (%d)")
                if letter then
                    local pr = root.pairs[letter:byte() - 64]
                    for k, area in ipairs({ a, b }) do
                        local x, y = tile_of(pr[k])
                        if main[y * w + x] then table.insert(of[tonumber(area)], pr[k]) end
                    end
                end
            end
            for a = 1, joined and 4 or 0 do area_at[a] = string.format("%.1f", served("wormhole area " .. a, of[a], AREA_NEAR)) end
        else
            -- the game's own wormholes stay where they are: no new road over them
            for _, e in ipairs(original) do
                local x, y = tile_of(e)
                check(not on[y * w + x] or was[y * w + x], "a new road runs over the game's wormhole at %d,%d", x, y)
            end
        end

        -- loops: land shut in by road, 4 ways. A sharp corner where two roads meet shuts in a few tiles.
        local len_game, len_new = 0, 0
        for pass, list in ipairs({ game_roads, roads }) do
            for _, r in ipairs(list) do
                for k = 1, #r[2] - 1 do
                    local d = math.sqrt((r[2][k + 1] - r[2][k]) ^ 2 + (r[3][k + 1] - r[3][k]) ^ 2)
                    if pass == 1 then len_game = len_game + d else len_new = len_new + d end
                end
            end
        end
        local small, big = 0, 0
        do
            local seen, q, k = {}, { 0 }, 1
            local function flood()
                while k <= #q do
                    local i = q[k]; k = k + 1
                    local x = i % w
                    for n = 1, 4 do
                        local j = n == 1 and (x > 0 and i - 1) or n == 2 and (x < w - 1 and i + 1) or n == 3 and i - w or n == 4 and i + w
                        if j and j >= 0 and j < N and not on[j] and not seen[j] then seen[j] = true; q[#q + 1] = j end
                    end
                end
                return #q
            end
            seen[0] = true
            flood()
            for i = 0, N - 1 do
                if not on[i] and not seen[i] then
                    seen[i] = true
                    q, k = { i }, 1
                    local n = flood()
                    if n >= LOOP_AREA then big = big + 1 end
                    if n >= 15 and n < LOOP_AREA * 0.8 then small = small + 1 end
                end
            end
        end
        if style == "rings" then
            -- every road a closed one on its own, apart from the others, one of them by the portal
            local task_size = {}
            for i, id in pairs(room_of) do
                local task = main[i] and tostring(id):match("^([^:]*)")
                if task then task_size[task] = (task_size[task] or 0) + 1 end
            end
            -- How deep each tile lies in its biome, 1 on the biome's edge. A small biome's tiles are no edge.
            local big_of, tdepth, queue = {}, {}, {}
            for i, id in pairs(room_of) do
                local task = main[i] and tostring(id):match("^([^:]*)")
                if task and task_size[task] >= 400 then big_of[i] = task end
            end
            for i, task in pairs(big_of) do
                for _, j in ipairs({ i - 1, i + 1, i - w, i + w }) do
                    if not main[j] or (big_of[j] and big_of[j] ~= task) then tdepth[i] = 1 end
                end
                if tdepth[i] then queue[#queue + 1] = i end
            end
            local at = 1
            while at <= #queue do
                local i = queue[at]; at = at + 1
                for dy = -1, 1 do
                    for dx = -1, 1 do
                        local j = i + dy * w + dx
                        if big_of[j] == big_of[i] and tdepth[j] == nil then tdepth[j] = tdepth[i] + 1; queue[#queue + 1] = j end
                    end
                end
            end
            check(n_pieces == #roads, "style rings: %d roads in %d pieces", #roads, n_pieces)
            check(#roads >= 2, "style rings: %d roads, under two the game's roads should stay", #roads)
            -- no stretch of a loop meets another but its two neighbours
            local function side(px, py, qx, qy, rx, ry) return (qx - px) * (ry - py) - (qy - py) * (rx - px) end
            local function between(px, py, qx, qy, rx, ry) return math.min(px, qx) <= rx and rx <= math.max(px, qx) and math.min(py, qy) <= ry and ry <= math.max(py, qy) end
            for k, r in ipairs(roads) do
                local xs, ys, n, bad = r[2], r[3], #r[2] - 1, nil
                for a = 1, n do
                    for b = a + 2, n do
                        if not (a == 1 and b == n) and not bad then
                            local ax, ay, bx, by, cx, cy, dx, dy = xs[a], ys[a], xs[a + 1], ys[a + 1], xs[b], ys[b], xs[b + 1], ys[b + 1]
                            local d1, d2, d3, d4 = side(cx, cy, dx, dy, ax, ay), side(cx, cy, dx, dy, bx, by), side(ax, ay, bx, by, cx, cy), side(ax, ay, bx, by, dx, dy)
                            if (d1 * d2 < 0 and d3 * d4 < 0) or (d1 == 0 and between(cx, cy, dx, dy, ax, ay)) or (d2 == 0 and between(cx, cy, dx, dy, bx, by))
                                or (d3 == 0 and between(ax, ay, bx, by, cx, cy)) or (d4 == 0 and between(ax, ay, bx, by, dx, dy)) then bad = { a, b } end
                        end
                    end
                end
                check(bad == nil, "style rings: road %d crosses itself, stretches %s", k, bad and (bad[1] .. " and " .. bad[2]) or "")
            end
            local of, clash = {}, false
            for k, r in ipairs(roads) do
                local n = #r[2]
                check(r[2][1] == r[2][n] and r[3][1] == r[3][n], "style rings: road %d is not closed", k)
                -- a loop keeps to one biome (the part of a room's name before the first colon); one under 400
                -- tiles, like the clearing round the portal, counts as part of a neighbour
                local tasks, kinds = {}, 0
                samples(r, function(x, y)
                    local task = room_of[tile(x, y)] and tostring(room_of[tile(x, y)]):match("^([^:]*)")
                    if task and not tasks[task] and task_size[task] >= 400 then tasks[task] = true; kinds = kinds + 1 end
                end)
                check(kinds == 1, "style rings: road %d runs through %d biomes", k, kinds)
                -- and goes round most of that biome: of its tiles 4 deep or more, half at least lie inside the loop
                local mine = next(tasks)
                local deep, held = 0, 0
                for i, task in pairs(big_of) do
                    if task == mine and (tdepth[i] or 0) >= 4 then
                        deep = deep + 1
                        local x, y = i % w, math.floor(i / w)
                        local odd, l = false, n - 1
                        for j = 1, n - 1 do
                            if (r[3][j] > y) ~= (r[3][l] > y) and x < (r[2][l] - r[2][j]) * (y - r[3][j]) / (r[3][l] - r[3][j]) + r[2][j] then odd = not odd end
                            l = j
                        end
                        if odd then held = held + 1 end
                    end
                end
                check(held >= 0.5 * deep, "style rings: road %d goes round %d of the %d tiles deep in its biome", k, held, deep)
                samples(r, function(x, y)
                    local i = tile(x, y)
                    for dy = -5, 5 do
                        for dx = -5, 5 do
                            local o = of[i + dy * w + dx]
                            if o and o ~= k and not clash then clash = true; check(false, "style rings: roads %d and %d within 5 tiles at %d,%d", o, k, i % w, math.floor(i / w)) end
                        end
                    end
                end)
                samples(r, function(x, y) of[tile(x, y)] = k end)
            end
            check(big >= #roads, "style rings: %d roads, %d loops round %d tiles or more", #roads, big, LOOP_AREA)
            -- (the pass measures from tile to tile, this from the portal itself: a tile's difference is none)
            check(not (no_portal_ring and portal_at < PORTAL_NEAR - 1) and not (not no_portal_ring and portal_at > PORTAL_NEAR + 0.75),
                "style rings: the portal is %.1f tiles from a road, the pass said %s", portal_at, no_portal_ring and "none there" or "nothing")
        end
        check(small == 0, "%d loops of road round 15 to %d tiles of land", small, LOOP_AREA * 0.8)
        local len, len0 = len_new, len_game
        local stay = 0
        for i in pairs(on) do if was[i] then stay = stay + 1 end end
        local n_on, n_was = 0, 0
        for _ in pairs(on) do n_on = n_on + 1 end
        for _ in pairs(was) do n_was = n_was + 1 end
        -- Loose ends of roads that lead nowhere: no landmark, sinkhole, pig house, MacTusk camp, grave or wormhole
        -- within 10 tiles. Loops with a wormhole within 8 tiles, and with a landmark within 6.
        do
            local PLACES = { "pigking", "oasislake", "antlion_spawner", "moonbase", "critterlab", "statueglommer", "resurrectionstone",
                "mandrake_planted", "sculpture_rook", "sculpture_knight", "sculpture_bishop", "terrariumchest", "charlie_stage_post",
                "junk_pile_big", "statueharp_hedgespawner", "beequeenhive", "dragonfly_spawner", "storage_robot", "balatro_machine",
                "multiplayer_portal", "widowwebspawner", "veteranshrine", "wixie_clock", "wixie_piano", "wixie_wardrobe",
                "cave_entrance", "pighouse", "walrus_camp", "gravestone" }
            local places, worms = {}, {}
            for _, name in ipairs(PLACES) do
                for _, e in ipairs(ents[name] or {}) do places[#places + 1] = { e.x / 4 + w / 2, e.z / 4 + h / 2, name } end
            end
            for _, pr in ipairs(root.pairs or {}) do
                for k = 1, 2 do local x, y = tile_of(pr[k]); worms[#worms + 1] = { x, y } end
            end
            local function near(list, x, y, r)
                for _, q in ipairs(list) do if (q[1] - x) ^ 2 + (q[2] - y) ^ 2 <= r * r then return true end end
                return false
            end
            if joined then
                local ends, nowhere = 0, 0
                for _, r in ipairs(roads) do
                    for _, j in ipairs({ 1, #r[2] }) do
                        if meet[string.format("%.2f,%.2f", r[2][j], r[3][j])] == 1 then
                            ends = ends + 1
                            if not near(places, r[2][j], r[3][j], 10) and not near(worms, r[2][j], r[3][j], 10) then nowhere = nowhere + 1 end
                        end
                    end
                end
                print(string.format("ENDS %d, that lead nowhere %d", ends, nowhere))
            elseif style == "rings" then
                local with, mark = 0, 0
                for _, r in ipairs(roads) do
                    local a, b = false, false
                    samples(r, function(x, y) a = a or near(worms, x, y, 8); b = b or near(places, x, y, 6) end)
                    with, mark = with + (a and 1 or 0), mark + (b and 1 or 0)
                end
                print(string.format("LOOPS %d, with a wormhole %d, with a place %d", #roads, with, mark))
                for _, l in ipairs(lines) do   -- (the pass counts within 7 tiles; an end by two loops can have gone to an island since)
                    local n = tonumber(l:match("(%d+) of the %d+ loops of road have a wormhole beside them"))
                    check(n == nil or with >= n, "the pass said %s loops have a wormhole beside them, %d have", tostring(n), with)
                end
            end
        end
        -- killer bee hives a road wakes (2.5 tiles), and how many of them the game's own roads woke already
        local function wakes(list)
            local by = {}
            for _, r in ipairs(list) do
                samples(r, function(x, y)
                    for n, e in ipairs(ents.wasphive or {}) do
                        by[n] = by[n] or (x - e.x / 4 - w / 2) ^ 2 + (y - e.z / 4 - h / 2) ^ 2 <= 2.5 ^ 2 or nil
                    end
                end)
            end
            return by
        end
        local by_new, by_game, woken = 0, 0, wakes(game_roads)
        for n in pairs(wakes(roads)) do
            if woken[n] then by_game = by_game + 1 else by_new = by_new + 1 end
        end
        print(string.format("HIVES by a road %d, by the game's roads too %d", by_new + by_game, by_game))
        print(string.format("ROADS %d (the game: %d), pieces %d (%s), length %.0f (%.0f), %d%% of the game's road tiles kept, portal %.1f, areas %s, over things that stay %d, small loops %d, in rooms without roads %d",
            #roads, #game_roads, n_pieces, tostring(before), len, len0, 100 * stay / math.max(1, n_was), portal_at, table.concat(area_at, " "), left, small, crossed))
    end
end

-- how much of each biome (task) is turf a goose nest may move onto
local task_share = {}
do
    local T = save.map.world_tile_map
    local all, good = {}, {}
    for i, id in pairs(room_of) do
        local task = id:match("^([^:]*)")
        all[task] = (all[task] or 0) + 1
        if tiles[i] == T.GRASS or tiles[i] == T.FOREST or tiles[i] == T.DECIDUOUS then good[task] = (good[task] or 0) + 1 end
    end
    for task, n in pairs(all) do task_share[task] = (good[task] or 0) / n end
end
local nests = {}
for _, nb in ipairs(nests_before) do
    local e = nb.e
    local x, y = tile_of(e)
    local n = { x, y, moved = (e.x ~= nb.x or e.z ~= nb.z), loose = nb.loose }
    nests[#nests + 1] = n
    print(string.format("NEST %d %d", x, y))
    check(is_land(tiles[y * w + x]), "goose nest at %d,%d is on water", x, y)
    check(not n.moved or opts.spread_nests, "goose nest moved to %d,%d with the option off", x, y)
    if n.moved then
        local name
        for k, v in pairs(save.map.world_tile_map) do
            if v == tiles[y * w + x] then name = k end
        end
        check(name == "GRASS" or name == "FOREST" or name == "DECIDUOUS", "goose nest moved to %d,%d onto %s", x, y, tostring(name))
        check(road_dist(x, y) >= 1.5, "goose nest moved to %d,%d, %.1f tiles from a road", x, y, road_dist(x, y))
        for _, sp in ipairs(ents.meteorspawner or {}) do
            local d = math.sqrt((sp.x - e.x) ^ 2 + (sp.z - e.z) ^ 2)
            check(d > 67, "goose nest moved to %d,%d, %.1f units from a meteor spawner", x, y, d)
        end
        for _, p in ipairs(root.pairs or {}) do
            for k = 1, 2 do
                local wx, wy = tile_of(p[k])
                check((wx - x) ^ 2 + (wy - y) ^ 2 >= 15 * 15, "goose nest moved to %d,%d, %.1f tiles from a wormhole", x, y,
                    math.sqrt((wx - x) ^ 2 + (wy - y) ^ 2))
            end
        end
        -- not onto a patch of grass in a biome of other ground (a desert): land.lua asks for 10% of
        -- the biome on such turf, counted a little differently, so this fails under 7%
        local task = task_at(x, y)
        if task_share[task] ~= nil then
            check(task_share[task] >= 0.07, "goose nest moved to %d,%d in %s, %.0f%% of it goose ground", x, y, task, task_share[task] * 100)
        end
    end
end
check(#nests == #(ents.moose_nesting_ground or {}), "the number of goose nests changed")
-- nests and MacTusk camps keep apart: 20 tiles at the least for a nest that moved; any nest left
-- nearer than 40 to another or to a camp must be one the pass said had no room
if opts.spread_nests then
    local stays = 0
    for _, l in ipairs(lines) do
        if l:find("goose nest at", 1, true) and l:find("stays", 1, true) then stays = stays + 1 end
    end
    local camps = {}
    for _, e in ipairs(ents.walrus_camp or {}) do camps[#camps + 1] = { tile_of(e) } end
    local close, moved_n, pond_moved = 0, 0, 0
    for a = 1, #nests do
        if nests[a].moved then
            moved_n = moved_n + 1
            if not nests[a].loose then pond_moved = pond_moved + 1 end
        end
        local near = false
        for b = 1, #nests do
            local d2 = (nests[a][1] - nests[b][1]) ^ 2 + (nests[a][2] - nests[b][2]) ^ 2
            if a ~= b and d2 < 40 * 40 then
                near = true
                -- two that both stayed this close: the pass must have said one had no room
                check(nests[a].moved or nests[b].moved or stays > 0, "goose nests at %d,%d and %d,%d both stayed, %d tiles apart",
                    nests[a][1], nests[a][2], nests[b][1], nests[b][2], math.sqrt(d2))
            end
            check(a == b or d2 >= 20 * 20 or not nests[a].moved, "goose nest moved to %d,%d, %d tiles from the one at %d,%d",
                nests[a][1], nests[a][2], math.sqrt(d2), nests[b][1], nests[b][2])
        end
        for _, c in ipairs(camps) do
            local d2 = (nests[a][1] - c[1]) ^ 2 + (nests[a][2] - c[2]) ^ 2
            if d2 < 40 * 40 then
                near = true
                check(nests[a].moved or stays > 0, "goose nest at %d,%d stayed %d tiles from a MacTusk camp", nests[a][1], nests[a][2], math.sqrt(d2))
            end
            check(d2 >= 20 * 20 or not nests[a].moved, "goose nest moved to %d,%d, %d tiles from a MacTusk camp", nests[a][1], nests[a][2], math.sqrt(d2))
        end
        if near and not nests[a].moved then close = close + 1 end
    end
    print(string.format("NESTS %d, moved %d (with a pond: %d), unmoved with company within 40 tiles: %d, said to have no room: %d",
        #nests, moved_n, pond_moved, close, stays))
end
-- Tumbleweed spawners: none of the game's is touched, and a world with fewer than the option asks for gets
-- more, in the rooms of the Dragonfly's desert the game puts them in (map/rooms/forest/DLCrooms.lua)
do
    local ROOMS = { BGBadlands = true, Badlands = true, BuzzardyBadlands = true }
    local now = ents.tumbleweedspawner or {}
    local want = opts.tumbleweed_min or 0
    local said, said_near, short, tight, left
    for _, l in ipairs(lines) do
        said = said or l:match("tumbleweed spawners: the game placed %d+, (%d+) added")
        said_near = said_near or l:match("tumbleweed spawners: .- the nearest ([%d.]+) tiles from another")
        tight = tight or l:find("with no tile 12 from every other", 1, true) ~= nil
        left = left or l:find("tumbleweed spawners: %d+, left so: the world is set to") ~= nil
        short = short or l:find("tumbleweed spawners: no room for more", 1, true) ~= nil or l:find("none added", 1, true) ~= nil
    end
    local set_other = tumbleweed_setting ~= nil and tumbleweed_setting ~= "default"
    for k, b in ipairs(tumble_before) do
        check(now[k] == b.e and b.e.x == b.x and b.e.z == b.z, "tumbleweed spawner %d of the game's was moved or dropped", k)
    end
    local added = #now - #tumble_before
    if want == 0 or #tumble_before == 0 or #tumble_before >= want or set_other then
        check(added == 0, "%d tumbleweed spawners added where none was due: the game placed %d, the option asks for %d, the world is set to %s",
            added, #tumble_before, want, tostring(tumbleweed_setting))
        check(not set_other or want == 0 or #tumble_before == 0 or #tumble_before >= want or left, "the pass did not say it left a world set to %s alone", tostring(tumbleweed_setting))
    else
        check(#now == want or (short and #now < want), "%d tumbleweed spawners, the option asks for %d and the pass did not say why", #now, want)
        check((tonumber(said) or 0) == added, "the pass said %s tumbleweed spawners added, %d were", tostring(said), added)
    end
    local nearest = math.huge
    for k = #tumble_before + 1, #now do
        local x, y = tile_of(now[k])
        local id = room_of[y * w + x]
        check(id ~= nil and id:match("^([^:]*)") == "Badlands" and ROOMS[id:match("([^:]*)$")] == true,
            "tumbleweed spawner added at %d,%d in %s", x, y, tostring(id))
        check(not holds[y * w + x], "tumbleweed spawner added at %d,%d on a tile that held something", x, y)
        local dry = true
        for dy = -1, 1 do
            for dx = -1, 1 do dry = dry and is_land(tiles[(y + dy) * w + x + dx]) end
        end
        check(dry, "tumbleweed spawner added at %d,%d beside the water", x, y)
        local own = math.huge   -- from where they stand, not from their tiles' centres
        for j = 1, k - 1 do
            own = math.min(own, math.sqrt((now[j].x - now[k].x) ^ 2 + (now[j].z - now[k].z) ^ 2) / 4)
        end
        nearest = math.min(nearest, own)
        -- one inside the 12 tiles had no tile that far, and then stands on its tile's centre, not nearer still
        check(own >= 12 or (tight and (now[k].x / 4 + w / 2) % 1 == 0 and (now[k].z / 4 + h / 2) % 1 == 0),
            "tumbleweed spawner added at %.2f,%.2f, %.2f tiles from another: off its tile's centre, or the pass did not say it had no room", now[k].x, now[k].z, own)
    end
    if added > 0 then
        check(math.abs(nearest - (tonumber(said_near) or -1)) < 0.06, "the nearest added tumbleweed spawner is %.2f tiles from another, the pass said %s", nearest, tostring(said_near))
    end
    print(string.format("TUMBLE the game placed %d, now %d (the option asks for %d)%s", #tumble_before, #now, want,
        added > 0 and string.format("; the nearest added one %.1f tiles from another", nearest) or ""))
end

-- $ROAD_DUMP: a file to write the roads' points and everything standing now to, for tools
if os.getenv("ROAD_DUMP") then
    local out = assert(io.open(os.getenv("ROAD_DUMP"), "w"))
    for k, r in ipairs(roads) do
        for j = 1, #r[2] do out:write(string.format("road%d %.3f %.3f\n", k, r[2][j], r[3][j])) end
    end
    for prefab, list in pairs(ents) do
        for _, e in ipairs(list) do
            if type(e) == "table" and e.x and e.z then out:write(string.format("ent:%s %.2f %.2f\n", prefab, e.x, e.z)) end
        end
    end
    for _, p in ipairs(root.pairs or {}) do
        for k = 1, 2 do out:write(string.format("ent:wormhole %.2f %.2f\n", p[k].x, p[k].z)) end
    end
    out:close()
end
-- $SWAMP_DUMP: a file to write the swamp's things to as they stand now ("prefab x y" in tiles), with the
-- way through and the roads' points, for pictures
if os.getenv("SWAMP_DUMP") then
    local out = assert(io.open(os.getenv("SWAMP_DUMP"), "w"))
    for _, b in ipairs(swamp_before) do
        local x, y = tile_of(b.e)
        out:write(string.format("%s %d %d\n", b.prefab, x, y))
    end
    for _, l in ipairs(lines) do
        for x, y in (l:match("the way through: (.*)") or ""):gmatch("(%d+),(%d+)") do out:write(string.format("way %s %s\n", x, y)) end
    end
    for k, r in ipairs(roads) do
        for j = 1, #r[2] do out:write(string.format("road%d %.2f %.2f\n", k, r[2][j], r[3][j])) end
    end
    out:close()
end
print(failed == 0 and "OK" or ("FAILED " .. failed))
os.exit(failed == 0 and 0 or 1)
