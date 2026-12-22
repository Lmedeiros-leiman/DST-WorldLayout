-- land_offline.lua <save file> [key=value ...]: run land.lua on a saved world, outside the game.
--   lua5.1 test/land_offline.lua ~/.cache/dsttest/out/<tag>_save.lua island_wormhole=100 seed=7
-- The save's wormholes are turned back into markers (the state land.lua sees in the game), the
-- pass runs, and the result is checked and printed: one "PAIR" line per wormhole pair and one
-- "NEST" line per goose nest, in tile coordinates. Exits nonzero when a check fails.
-- Options: wormhole_areas, island_wormhole, spread_nests (as in modinfo.lua), seed.
-- Roads come from the save (map.roads), served through a stand-in for WorldSim:GetRoad.
-- The game's scripts folder ($DST_SCRIPTS, default ~/.cache/dsttest/scripts) gives the spots the
-- game builds on later; without it that one check is skipped and says so.
-- Run from the mod's folder. A save is code: it is run with no globals.

local path = assert(arg[1], "usage: lua5.1 test/land_offline.lua <save file> [key=value ...]")
local opts = { wormhole_areas = true, island_wormhole = 1, spread_nests = true, debug_map = true }
local seed
for k = 2, #arg do
    local key, v = arg[k]:match("^([%w_]+)=(.*)$")
    assert(key, "bad option " .. arg[k])
    if v == "true" then v = true elseif v == "false" then v = false else v = assert(tonumber(v), "bad value " .. arg[k]) end
    if key == "seed" then seed = v else opts[key] = v end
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

-- goose nests as the game placed them. A nest with a pond beside it is a set piece.
local nests_before = {}
for _, e in ipairs(ents.moose_nesting_ground or {}) do
    local loose = true
    for _, p in ipairs(ents.pond or {}) do
        if (p.x - e.x) ^ 2 + (p.z - e.z) ^ 2 <= 6 * 6 then loose = false end   -- the layout: 5 units
    end
    nests_before[#nests_before + 1] = { e = e, x = e.x, z = e.z, loose = loose }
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
local ids = save.map.topology.ids
local site_x, site_y, room_of = {}, {}, {}
do
    local nraw_, n_ = decode(save.map.nodeidtilemap)
    local off_ = n_ - w * h * 2
    assert(off_ >= 0, "room map shorter than the map")
    for i = 0, w * h - 1 do
        local id = ids[nraw_[off_ + 2 * i + 1] + 256 * nraw_[off_ + 2 * i + 2]]
        if id ~= nil and is_land(tiles[i]) then
            room_of[i] = id
            if site_x[id] == nil then site_x[id], site_y[id] = {}, {} end
            site_x[id][#site_x[id] + 1] = i % w
            site_y[id][#site_y[id] + 1] = math.floor(i / w)
        end
    end
end
local function task_at(x, y)
    return room_of[y * w + x] and room_of[y * w + x]:match("^([^:]*)") or "?"
end

-- the save's roads, as WorldSim:GetRoad gives them: points in tiles
local roads = {}
for _, r in pairs(save.map.roads or {}) do
    local xs, ys = {}, {}
    for k = 2, #r do xs[#xs + 1] = r[k][1] / 4 + w / 2; ys[#ys + 1] = r[k][2] / 4 + h / 2 end
    roads[#roads + 1] = { r[1], xs, ys }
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

GLOBAL = {
    WorldSim = {
        GetTile = function(_, x, y) return tiles[y * w + x] end,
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
    rawget = rawget, pcall = pcall, tonumber = tonumber, os = os, next = next,
    require = function() end,   -- map/network: Graph is already here
}
GetModConfigData = function(name) return opts[name] end
local lines = {}
local real_print = print
print = function(s) lines[#lines + 1] = tostring(s); real_print(s) end
dofile("land.lua")
local root = { wormholeprefab = "wormhole", GetNodes = function()
    local nodes = {}
    for _, id in ipairs(ids) do nodes[id] = true end
    return nodes
end }
Graph.SwapOutWormholeMarkers(root, ents, w, h)
print = real_print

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
print(failed == 0 and "OK" or ("FAILED " .. failed))
os.exit(failed == 0 and 0 or 1)
