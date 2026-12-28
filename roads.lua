-- The road-writer: turns the game's roads into one network. land.lua calls it.
--
-- The game draws its roads as about 15 separate lines in about 8 pieces that mostly stay inside
-- one biome, and most of their ends stop in open ground. This keeps the game's lines where they
-- are good and changes the rest:
--   tidy   loops round a small patch of land are cut, the worst zigzags straightened, stubs dropped
--   mend   a stretch that runs over something that must stay is led around it
--   join   the pieces are joined over open land, with a road to the spawn portal
--   lead   a road goes to each wormhole area (after the areas are chosen)
--   clear  plants and loose things on a road's line are removed
-- A road is only a list of points in the save (map/forest_map.lua: save.map.roads); it paints no
-- turf. New stretches stay on the mainland, off everything that must stay, and out of the rooms
-- the game keeps its own roads out of (tag RoadPoison: the Oasis desert, the bee and goose
-- blockers, the Moon Stone's room, the lunar islands).
--
-- What a style does. "joined" is the default, "vanilla" leaves the game's roads untouched, the others
-- are shapes for themed worlds. branch and lead (a number): tiles a new branch may be long. A
-- file loaded before land.lua can set ROAD_STYLE to one of these names.
--
-- Everything here works on a network of its own: g.V is a list of points { x, y } in tiles, g.E a
-- list of stretches { a, b, weight, new, road } between two of them. Nothing outside it changes.

local G = GLOBAL

ROADS = {}
ROADS.STYLES = {
    vanilla = {},
    joined = { tidy = true, mend = true, join = true, cross = true, ends = true, lead = true, clear = true, main = true },
    -- none of the game's roads: a few closed loops that touch nothing, each along the edge of one biome
    rings = { shape = "rings", clear = true },
}

local LOOP_AREA = 200      -- tiles: a loop round less land than this is cut
local LOOP_THIN = 2.5      -- and one with less land than this per tile of its road: two roads side by side
local LOOP_LONG = 170       -- tiles: no loop round so little land is looked for beyond this length
local BEND_RATIO = 2.4     -- a run of road this many times longer than the straight line between its ends is a zigzag
local BEND_SPAN = 6        -- stretches in such a run, at most
local BEND_MIN = 5         -- tiles between its two ends, at least
local STUB = 10            -- tiles: a side road that ends nowhere sooner than this is dropped
local STEP = 13            -- tiles between two points of a new road, at most (the game's are 6 to 15 apart)
local THING_GAP = 2.5      -- world units from the line of a new road to the middle of a thing that stays
local HIVE_KEEP = 3        -- tiles round a killer bee hive (its bees come out at 2.5) that a new road keeps off where it can:
local HIVE_BEES = 2.5      -- and no straight piece of it cuts nearer than this where the way found goes round
local HIVE_COST = 200      -- such a tile costs this much more, about what 35 tiles of plain ground do
local PORTAL_NEAR = 6      -- tiles from a road to the spawn portal
local MAIN_NEAR = 12       -- tiles from the spawn portal or the Pig King to the point of the network the main road starts from
local MAIN_SPUR = 20       -- tiles along the main road from such an end within which it may go on from a junction
local MAIN_ARM = 15        -- tiles: the main road goes on from an end when the way on is this long at least
local STAY_NEAR = { "pigking", "dragonfly_spawner" }   -- the game leads a road to these: one within PORTAL_NEAR stays so
local MOVES = 12           -- tiles tried for a point of a road that stands on something
local TOUCH = 2            -- tiles
local HAIRPIN = 0.6        -- cosine: two stretches that meet at less than about 53 degrees double back
local RING_LONG = 2.6      -- a leg of the ring may be this many times the straight line
local RINGS_IN = 4         -- tiles from a biome's edge to the road that loops round it
local RINGS_STEP = 8       -- tiles between two points such a loop is drawn through, about
local RINGS_MOST = { 4, 7 }   -- loops in a world, at most: between these
local RINGS_GAP = 6        -- tiles between two of them, at least
local RINGS_LAND = 240     -- tiles of land inside one, at least
local RINGS_SHARE = 0.6    -- of a biome's land that deep the loop goes round, at least: else it would leave out a whole arm
local RINGS_SMALL = 400    -- tiles: a biome under this counts as part of its biggest neighbour
local RINGS_BEND = 45      -- tiles the portal, or a biome's landmark, may be from the biome's loop for the loop to bend in to it
local AREA_NEAR = 8        -- tiles from a road to the nearest wormhole of an area
local WORM_KEEP = 3        -- tiles around a wormhole a new road keeps off (the wormhole rule asks for 2)
local JOIN_ELSEWHERE = 14  -- tiles longer a way may be to start from a road's loose end and not from its middle
local JOIN_TRIES = 4       -- times the joining is done over when a way turns out not to be drawable
local LINK_LONG = 60       -- tiles: a loose end is joined to a road within this, when
local LINK_GAIN = 120      -- the walk between the two along the roads is this long or more
local LINKS = 4            -- of these at most
local PLACE_NEAR = 10      -- tiles: a road's loose end with a place worth the walk (m.places) this near leads somewhere
local PLACE_REACH = 25     -- one without goes on to such a place no road comes near, over this many tiles of plain ground at most
local PLACE_TRIES = 20     -- tiles beside such places tried for a way that can be drawn
local PLACE_STUB = 20      -- and goes, back to the last junction, when there is none and it is shorter than this
local MARGIN = 2           -- tiles kept off ground that was closed to the leads (the rearranged swamp)
-- Tasks whose road-free rooms no road ever enters. The other road-free rooms (the bee and goose blockers, the
-- Moon Stone's room) may be crossed by a road that joins two pieces nothing else can join.
local NEVER_CROSS = { ["Lightning Bluff"] = true }
-- The rooms of Uncompromising Mode's Hooded Forest, a whole biome that mod keeps roads out of. That holds where the
-- forest is an edge of the land, and there no road crosses its road-free rooms either. Where it lies between two
-- parts of the land (m.through, told by land.lua) the mod's roads take it as any ground: else the land beyond it
-- is cut off from the roads.
ROADS.THROUGH_TAG = "hoodedcanopy"

-- things with no body to walk around: animals, and marks the game spawns from. A road may run over them.
local OPEN = {}
for _, p in ipairs({ "spawnpoint_multiplayer", "spawnpoint_master", "deerspawningground", "meteorspawner", "buzzardspawner",
    "tumbleweedspawner", "marshmist", "grassgekko", "beefalo", "babybeefalo", "lightninggoat", "rabbit", "perd", "ghost",
    "backupcatcoonden", "bigshadowtentacle", "beefaloherd", "spawnpoint", "wormhole_MARKER",
    "extracanopyspawner", "lightrays_canopy",   -- Uncompromising Mode: the shade and the light rays of the Hooded Forest
}) do OPEN[p] = true end

local floor, sqrt, abs, max, min, huge = math.floor, math.sqrt, math.abs, math.max, math.min, math.huge

---------------------------------------------------------------------------
-- The game's roads, and lines in general
---------------------------------------------------------------------------

-- The game's roads as WorldSim:GetRoad gives them: { weight, xs, ys } each, points in tiles, only
-- those of 3 points or more (the save leaves shorter ones out). Or nil and why not.
function ROADS.read()
    local ws = G.WorldSim
    local lines = {}
    local index, count = 0, 1
    while index < count do
        local ok, num, weight, xs, ys = G.pcall(ws.GetRoad, ws, index, false)
        if not ok or type(num) ~= "number" or type(xs) ~= "table" or type(ys) ~= "table" then return nil, tostring(num) end
        count = min(num, 1000)
        if #xs >= 3 and #ys >= #xs then
            -- the save gives the first road weight 3 whatever the game says (forest_map.lua)
            lines[#lines + 1] = { index == 0 and 3 or weight or 1, xs, ys }
        end
        index = index + 1
    end
    return lines
end

local FINE = 20            -- samples to a tile where every tile a line touches counts; 2 where a tile more or less doesn't matter

-- calls fn(tile x, tile y) along the line from x1,y1 to x2,y2, `fine` samples to a tile
local function along(x1, y1, x2, y2, fine, fn)
    local steps = max(1, math.ceil(max(abs(x2 - x1), abs(y2 - y1)) * fine))
    local lx, ly
    for s = 0, steps do
        local x, y = floor(x1 + (x2 - x1) * s / steps + 0.5), floor(y1 + (y2 - y1) * s / steps + 0.5)
        if x ~= lx or y ~= ly then
            lx, ly = x, y
            if fn(x, y) == false then return false end
        end
    end
    return true
end

-- What a stretch from x1,y1 to x2,y2 would run over that no road may, or nil. new: a stretch the plan adds
-- (one of the game's may stand where the game put it).
local function over(m, new, x1, y1, x2, y2)
    local why
    along(x1, y1, x2, y2, FINE, function(x, y)
        local i = y * m.w + x
        if new and m.poison[i] and not m.was_road[i] and (m.never[i] or not (m.crossed and m.crossed[i])) then why = "ground the game keeps roads out of"
        elseif new and m.things[i] and #m.things[i] > 0 and not m.was_road[i] then why = "something that stays"
        elseif not m.pass[i] and not m.was_road[i] then why = "ground off the mainland" end
        return why == nil
    end)
    return why
end

-- the tiles within r of the lines (0: the tiles they run over), and how many points they have
function ROADS.tiles(m, lines, r)
    local w, h = m.w, m.h
    local out, points = {}, 0
    for _, l in ipairs(lines) do
        local xs, ys = l[2], l[3]
        for k = 1, #xs do
            points = points + 1
            along(xs[k], ys[k], xs[k + 1] or xs[k], ys[k + 1] or ys[k], r == 0 and FINE or 2, function(x, y)
                for ny = max(0, y - r), min(h - 1, y + r) do
                    for nx = max(0, x - r), min(w - 1, x + r) do out[ny * w + nx] = true end
                end
            end)
        end
    end
    return out, points
end

-- Per tile, the stretches of the lines that pass within a tile of it: { x1, y1, x2, y2, weight } each.
function ROADS.stretches(m, lines)
    local w, h, out = m.w, m.h, {}
    for _, l in ipairs(lines) do
        local xs, ys = l[2], l[3]
        for k = 1, #xs - 1 do
            local seg, seen = { xs[k], ys[k], xs[k + 1], ys[k + 1], l[1] }, {}
            along(xs[k], ys[k], xs[k + 1], ys[k + 1], 2, function(x, y)
                for ny = max(0, y - 1), min(h - 1, y + 1) do
                    for nx = max(0, x - 1), min(w - 1, x + 1) do
                        local i = ny * w + nx
                        if not seen[i] then
                            seen[i] = true
                            local t = out[i]
                            if t == nil then t = {}; out[i] = t end
                            t[#t + 1] = seg
                        end
                    end
                end
            end)
        end
    end
    return out
end

-- the lines as the save has them (forest_map.lua): { weight, { x, z }, ... } in world units, cut to 0.1
function ROADS.to_save(map, lines)
    local out = {}
    for _, l in ipairs(lines) do
        local r = { l[1] }
        for k = 1, #l[2] do
            r[#r + 1] = { floor((l[2][k] - map.width / 2) * 40 + 1e-6) / 10, floor((l[3][k] - map.height / 2) * 40 + 1e-6) / 10 }
        end
        out[#out + 1] = r
    end
    return out
end

---------------------------------------------------------------------------
-- The network
---------------------------------------------------------------------------

-- points are cut to 0.1 units, as the save has them, so what is checked here is what is saved
local function cut(v, size)
    return floor((v - size / 2) * 40 + 1e-6) / 40 + size / 2
end

local function vertex(g, x, y)
    g.V[#g.V + 1] = { x = cut(x, g.w), y = cut(y, g.h), e = {} }
    return #g.V
end

local function other(e, v) return e.a == v and e.b or e.a end

local function edge_between(g, a, b)
    for _, e in ipairs(g.V[a].e) do
        if other(e, a) == b then return e end
    end
end

local function connect(g, a, b, weight, new, road)
    if a == b or edge_between(g, a, b) then return end
    local e = { a = a, b = b, weight = weight, new = new, road = road }
    g.E[#g.E + 1] = e
    table.insert(g.V[a].e, e)
    table.insert(g.V[b].e, e)
    return e
end

local function drop(g, e)
    e.dead = true
    for _, v in ipairs({ e.a, e.b }) do
        local list = g.V[v].e
        for k = #list, 1, -1 do
            if list[k] == e then table.remove(list, k) end
        end
    end
end

local function live(g)
    local out = {}
    for _, e in ipairs(g.E) do
        if not e.dead then out[#out + 1] = e end
    end
    g.E = out
    return out
end

local function dist(g, a, b)
    local p, q = g.V[a], g.V[b]
    return sqrt((p.x - q.x) ^ 2 + (p.y - q.y) ^ 2)
end

local function total(g)
    local len = 0
    for _, e in ipairs(g.E) do len = len + dist(g, e.a, e.b) end
    return len
end

-- how far point x,y is from stretch e, and how far along it (0 to 1)
local function off_edge(g, e, x, y)
    local p, q = g.V[e.a], g.V[e.b]
    local vx, vy = q.x - p.x, q.y - p.y
    local len2 = vx * vx + vy * vy
    local t = len2 > 0 and max(0, min(1, ((x - p.x) * vx + (y - p.y) * vy) / len2)) or 0
    return sqrt((p.x + vx * t - x) ^ 2 + (p.y + vy * t - y) ^ 2), t
end

-- a point on stretch e at t: one of its ends when that is within 2 tiles (exact: on the same spot), else e is split there
local function split(g, e, t, exact)
    local len, snap = dist(g, e.a, e.b), exact and 0.05 or 2
    if t * len < snap then return e.a end
    if (1 - t) * len < snap then return e.b end
    local p, q = g.V[e.a], g.V[e.b]
    local v = vertex(g, p.x + (q.x - p.x) * t, p.y + (q.y - p.y) * t)
    local a, b = e.a, e.b
    drop(g, e)
    connect(g, a, v, e.weight, e.new, e.road)
    connect(g, v, b, e.weight, e.new, e.road)
    return v
end

-- gives crossing stretches a point where they cross
-- Two points can stand on one spot (lay makes its points without looking for one that is there),
-- and a stretch that ends on such a spot "crosses" the stretch ending at the other point. Leading
-- it to that point makes it cross the first one's stretches the same way, and back, without end:
-- so a stretch whose end stands on the crossing's point and is tied to it has met it.
-- The count is a last resort for a case this doesn't know: the plan fails and the game's roads
-- stay. It is a rule of thumb for the sparse roads the game makes (a settled crossing adds four
-- stretches at most, and those networks have far fewer crossings than stretches); a dense grid of
-- roads could reach it and still settle.
local function cross(g)
    local k, most = 1, #g.E * 5 + 500
    local function met(p, v) return dist(g, p, v) < 0.05 and edge_between(g, p, v) ~= nil end
    while k <= #g.E do
        if #g.E > most then G.error("the roads' crossings do not settle") end
        local e = g.E[k]
        for j = 1, k - 1 do
            local f = g.E[j]
            if e.dead then break end
            if not f.dead and e.a ~= f.a and e.a ~= f.b and e.b ~= f.a and e.b ~= f.b then
                local p, q, r, s = g.V[e.a], g.V[e.b], g.V[f.a], g.V[f.b]
                local dx, dy, fx, fy = q.x - p.x, q.y - p.y, s.x - r.x, s.y - r.y
                local det = dx * fy - dy * fx
                if abs(det) > 1e-9 then
                    local t = ((r.x - p.x) * fy - (r.y - p.y) * fx) / det
                    local u = ((r.x - p.x) * dy - (r.y - p.y) * dx) / det
                    if t >= 0 and t <= 1 and u >= 0 and u <= 1 then
                        -- The crossing's point is an end of f when one is near, and e bends to go through it. Not
                        -- when the bend takes e over ground no road may run over: then f is split where they cross.
                        local near = u * dist(g, f.a, f.b) < 2 and r or (1 - u) * dist(g, f.a, f.b) < 2 and s or nil
                        local m = g.m
                        local v = split(g, f, u, m ~= nil and near ~= nil and (over(m, e.new, p.x, p.y, near.x, near.y) ~= nil
                            or over(m, e.new, near.x, near.y, q.x, q.y) ~= nil))
                        local a, b = e.a, e.b
                        if v ~= a and v ~= b and not met(a, v) and not met(b, v) then
                            drop(g, e)
                            connect(g, a, v, e.weight, e.new, e.road)
                            connect(g, v, b, e.weight, e.new, e.road)
                        end
                    end
                end
            end
        end
        k = k + 1
    end
    live(g)
end

-- the network of the game's lines: points two lines share become one
local function build(m, lines)
    local g = { V = {}, E = {}, w = m.w, h = m.h, m = m }   -- m: the ground, for cross
    local at = {}
    -- a stretch stays off the road-free ground that none of the game's roads runs over
    local function clean(x1, y1, x2, y2)
        return along(x1, y1, x2, y2, FINE, function(x, y)
            local i = y * m.w + x
            return not (m.poison[i] and not m.was_road[i])
        end)
    end
    for k, l in ipairs(lines) do
        local last
        for j = 1, #l[2] do
            local x, y = l[2][j], l[3][j]
            local v
            for _, c in ipairs(at) do   -- a hundred or two points: no need for more than a plain search
                local p = g.V[c]
                -- (the point moves to the one that is there: not when its stretches would then touch such ground)
                if abs(p.x - x) < 1 and abs(p.y - y) < 1 and (last == nil or clean(g.V[last].x, g.V[last].y, p.x, p.y))
                    and (j == #l[2] or clean(p.x, p.y, l[2][j + 1], l[3][j + 1])) then v = c; break end
            end
            if v == nil then v = vertex(g, x, y); at[#at + 1] = v end
            if last ~= nil then connect(g, last, v, l[1], false, k) end
            last = v
        end
    end
    cross(g)
    return g
end

-- which piece each point is in; how many pieces
local function pieces(g)
    local of, n = {}, 0
    for v = 1, #g.V do
        if of[v] == nil and #g.V[v].e > 0 then
            n = n + 1
            of[v] = n
            local stack = { v }
            while #stack > 0 do
                local c = table.remove(stack)
                for _, e in ipairs(g.V[c].e) do
                    local o = other(e, c)
                    if of[o] == nil then of[o] = n; stack[#stack + 1] = o end
                end
            end
        end
    end
    return of, n
end

-- shortest way along the roads from point a to b, stretch `without` left out: its length and its points; nil beyond limit
local function road_way(g, a, b, without, limit)
    local d, from, done = { [a] = 0 }, {}, {}
    while true do
        local c
        for v, dv in pairs(d) do
            if not done[v] and (c == nil or dv < d[c] or (dv == d[c] and v < c)) then c = v end
        end
        if c == nil or d[c] > limit then return nil end
        if c == b then break end
        done[c] = true
        for _, e in ipairs(g.V[c].e) do
            if e ~= without then
                local o = other(e, c)
                local nd = d[c] + dist(g, c, o)
                if d[o] == nil or nd < d[o] then d[o] = nd; from[o] = c end
            end
        end
    end
    local way, c = { b }, b
    while c ~= a do c = from[c]; way[#way + 1] = c end
    return d[b], way
end

-- the run of stretches from point v along e to the next point that is not a plain bend: its points and stretches
local function run_from(g, v, e)
    local pts, es, c = { v }, {}, v
    while true do
        es[#es + 1] = e
        c = other(e, c)
        pts[#pts + 1] = c
        if c == v or #g.V[c].e ~= 2 then return pts, es end
        e = g.V[c].e[1] == e and g.V[c].e[2] or g.V[c].e[1]
    end
end

---------------------------------------------------------------------------
-- Where a new road may go
---------------------------------------------------------------------------

-- Is the point in a room's outline, the lists WorldSim:GetSitePolygon gives?
function ROADS.inside(px, py, x, y)
    local odd, l = false, #px
    for k = 1, #px do
        if (py[k] > y) ~= (py[l] > y) and x < (px[l] - px[k]) * (y - py[k]) / (py[l] - py[k]) + px[k] then odd = not odd end
        l = k
    end
    return odd
end

-- m.step[tile]: what a tile costs to run a road over (absent: closed), m.things[tile]: the points of
-- things that must stay. The cost wanders by chance over patches of a dozen tiles, so a new road bends
-- the way the game's do and doesn't run dead straight.
local function ground(m, entities, root, clutter, rng)
    local w, h, N = m.w, m.h, m.N
    -- Rooms the game keeps roads out of. A room's list leaves out the tiles something stands on, so those
    -- are told by the room's outline, a little widened.
    local poison, hard = {}, {}
    for id, node in pairs(root:GetNodes(true)) do
        local tags = type(node) == "table" and node.data and node.data.tags
        local shut = false
        local open = false
        for _, t in ipairs(type(tags) == "table" and tags or {}) do shut, open = shut or t == "RoadPoison", open or t == ROADS.THROUGH_TAG end
        -- (with the killer bees gathered in a corner, told by land.lua, the rest of their biome is any ground)
        if shut and not (open and m.through) and tostring(id):match("^([^:]*)") ~= (m.bee_task or 0) then
            -- (an edge forest is not crossed either: a road-free room of it is road-free for good)
            local never = NEVER_CROSS[tostring(id):match("^([^:]*)")] or open
            local xs, ys = G.WorldSim:GetPointsForSite(id)
            for k = 1, type(xs) == "table" and #xs or 0 do
                local i = floor(ys[k]) * w + floor(xs[k])
                poison[i], hard[i] = true, hard[i] or never
            end
            local px, py = G.WorldSim:GetSitePolygon(id)
            local x0, x1, y0, y1 = huge, -huge, huge, -huge
            for k = 1, #px do
                x0, x1, y0, y1 = min(x0, px[k]), max(x1, px[k]), min(y0, py[k]), max(y1, py[k])
            end
            local function inside(x, y) return ROADS.inside(px, py, x, y) end
            for y = max(0, floor(y0)), min(h - 1, math.ceil(y1)) do
                for x = max(0, floor(x0)), min(w - 1, math.ceil(x1)) do
                    local i = y * w + x
                    if m.pass[i] and not (m.listed and m.listed[i]) and not poison[i] and (inside(x, y) or inside(x - 0.4, y)
                        or inside(x + 0.4, y) or inside(x, y - 0.4) or inside(x, y + 0.4)) then poison[i], hard[i] = true, never end
                end
            end
        end
    end

    for i in pairs(m.bee_corner or {}) do poison[i], hard[i] = true, true end

    local things, plant = {}, {}
    for prefab, list in pairs(entities) do
        if type(list) == "table" and not OPEN[prefab] then
            for _, e in ipairs(list) do
                if type(e) == "table" and e.x and e.z then
                    local x, y = e.x / 4 + w / 2, e.z / 4 + h / 2
                    local tx, ty = floor(x + 0.5), floor(y + 0.5)
                    local i = ty * w + tx
                    if tx >= 0 and tx < w and ty >= 0 and ty < h and m.pass[i] then
                        if ROADS.removable(clutter, prefab, e, x - tx, y - ty) then
                            plant[i] = true
                        else
                            local t = things[i]
                            if t == nil then t = {}; things[i] = t end
                            t[#t + 1] = x
                            t[#t + 1] = y
                        end
                    end
                end
            end
        end
    end
    local sting, hives = {}, {}
    for _, e in ipairs(type(entities.wasphive) == "table" and entities.wasphive or {}) do
        if type(e) == "table" and e.x and e.z then
            local tx, ty = floor(e.x / 4 + w / 2 + 0.5), floor(e.z / 4 + h / 2 + 0.5)
            hives[#hives + 1] = { e.x / 4 + w / 2, e.z / 4 + h / 2 }
            for dy = -HIVE_KEEP, HIVE_KEEP do
                for dx = -HIVE_KEEP, HIVE_KEEP do
                    local x, y = tx + dx, ty + dy
                    if dx * dx + dy * dy <= HIVE_KEEP * HIVE_KEEP and x >= 0 and x < w and y >= 0 and y < h then sting[y * w + x] = true end
                end
            end
        end
    end
    -- the bare ground of a set piece: off the rooms' lists with nothing standing on it
    if m.listed ~= nil then
        for i = 0, N - 1 do
            if m.pass[i] and not m.listed[i] and not m.any[i] and things[i] == nil then things[i] = {} end
        end
    end

    local PATCH = 12
    local gw = floor(w / PATCH) + 2
    local lattice = {}
    for k = 0, gw * (floor(h / PATCH) + 2) do lattice[k] = rng() end
    local step, cross_step = {}, {}
    for y = 1, h - 2 do
        local gy = y / PATCH
        local y0 = floor(gy)
        local fy = gy - y0
        for x = 1, w - 2 do
            local i = y * w + x
            if m.pass[i] and things[i] == nil and not hard[i] then
                local gx = x / PATCH
                local x0 = floor(gx)
                local fx = gx - x0
                local k = y0 * gw + x0
                local wander = (lattice[k] * (1 - fx) + lattice[k + 1] * fx) * (1 - fy)
                    + (lattice[k + gw] * (1 - fx) + lattice[k + gw + 1] * fx) * fy
                local c = 3 + floor(wander * 7)
                local coast = m.coast[i]
                if coast <= 3 then c = c + (coast == 1 and 24 or coast == 2 and 10 or 4) end
                if plant[i] then c = c + 4 end
                if sting[i] then c = c + HIVE_COST end
                if things[i - 1] or things[i + 1] or things[i - w] or things[i + w] then c = c + 4 end
                -- ground the game keeps roads out of is closed, and dear to the one road that may cross it
                if poison[i] then cross_step[i] = c * 2 else step[i] = c end
            end
        end
    end
    m.step, m.things, m.poison, m.cross_step, m.never, m.hives = step, things, poison, cross_step, hard, hives
end

-- A plant or loose thing the road may take away: of the common kinds, a room's own and not a set
-- piece's. The game puts a room's thing within 1 unit of its tile's centre (graphnode.lua), a set
-- piece's where its layout says. dx, dy: tiles from the tile's centre.
function ROADS.removable(clutter, prefab, e, dx, dy)
    return clutter[prefab] and e.id == nil and e.scenario == nil and abs(dx) * 4 <= 1.011 and abs(dy) * 4 <= 1.011 or false
end

-- a straight stretch may be drawn from x1,y1 to x2,y2. near: the tiles of other roads it must not cross,
-- except within 2 tiles of its ends. close: it may pass closer than THING_GAP to things
local function open_line(m, x1, y1, x2, y2, shut, near, close)
    local w = m.w
    local gap = close and 0 or THING_GAP / 4
    local vx, vy = x2 - x1, y2 - y1
    local len2 = vx * vx + vy * vy
    local function free(x, y)
        local i = y * w + x
        -- closed ground, but for the tiles of the game's own road a new one starts from or ends at
        if (m.step[i] == nil or (shut and shut[i])) and not (m.was_road[i]
            and (max(abs(x - x1), abs(y - y1)) <= 1.5 or max(abs(x - x2), abs(y - y2)) <= 1.5)) then return false end
        if near and near[i] and max(abs(x - x1), abs(y - y1)) > 2 and max(abs(x - x2), abs(y - y2)) > 2 then return false end
        for dy = -1, 1 do
            for dx = -1, 1 do
                local t = m.things[i + dy * w + dx]
                for k = 1, t and #t or 0, 2 do
                    local u = len2 > 0 and max(0, min(1, ((t[k] - x1) * vx + (t[k + 1] - y1) * vy) / len2)) or 0
                    if (x1 + vx * u - t[k]) ^ 2 + (y1 + vy * u - t[k + 1]) ^ 2 < gap * gap then return false end
                end
            end
        end
    end
    -- looked at a hair's breadth on both sides of the line: cutting its points to 0.1 units moves it a little
    local len = max(1e-6, sqrt(len2))
    local ox, oy = -vy / len * 0.04, vx / len * 0.04
    return along(x1 + ox, y1 + oy, x2 + ox, y2 + oy, FINE, free) and along(x1 - ox, y1 - oy, x2 - ox, y2 - oy, FINE, free)
end

-- Cheapest ways over open ground from every source at once. sources: { tile, label, start cost }.
-- on_road: tiles of roads, never walked over (a source among them only starts). Returns the cost, the
-- label and the tile before, per tile.
local function spread(m, sources, on_road, shut, limit)
    local w, step = m.w, m.step
    local d, label, from = {}, {}, {}
    local buckets, top = {}, 0
    local function push(i, c)
        local b = buckets[c]
        if b == nil then b = {}; buckets[c] = b end
        b[#b + 1] = i
        if c > top then top = c end
    end
    for _, s in ipairs(sources) do
        local i, c = s[1], s[3]
        if d[i] == nil or c < d[i] then d[i], label[i] = c, s[2]; push(i, c) end
    end
    limit = limit or huge
    local DX, DY = { 1, -1, 0, 0, 1, 1, -1, -1 }, { 0, 0, 1, -1, 1, -1, 1, -1 }
    local c = 0
    while c <= top do
        local b = buckets[c]
        if b then
            buckets[c] = nil
            for k = 1, #b do
                local i = b[k]
                if d[i] == c then
                    for n = 1, 8 do
                        local j = i + DY[n] * w + DX[n]
                        local s = step[j]
                        if s ~= nil and not on_road[j] and not (shut and shut[j]) then
                            local nc = c + (n <= 4 and 2 or 3) * s
                            if nc <= limit and (d[j] == nil or nc < d[j])
                                -- not between two closed tiles that touch at a corner
                                and (n <= 4 or (step[i + DX[n]] ~= nil and step[i + DY[n] * w] ~= nil
                                    and not on_road[i + DX[n]] and not on_road[i + DY[n] * w])) then
                                d[j], label[j], from[j] = nc, label[i], i
                                push(j, nc)
                            end
                        end
                    end
                end
            end
        end
        c = c + 1
    end
    return d, label, from
end

-- tile -> stretch, for the tiles the roads run over; and tile -> point for the points themselves
local function raster(m, g)
    local on, pt = {}, {}
    for _, e in ipairs(g.E) do
        if not e.dead then
            local p, q = g.V[e.a], g.V[e.b]
            along(p.x, p.y, q.x, q.y, 2, function(x, y)
                local i = y * m.w + x
                if on[i] == nil then on[i] = e end
            end)
        end
    end
    for v, p in ipairs(g.V) do
        if #p.e > 0 then
            local i = floor(p.y + 0.5) * m.w + floor(p.x + 0.5)
            if pt[i] == nil then pt[i] = v end
        end
    end
    return on, pt
end

-- whether the line from x1,y1 to x2,y2 passes near enough to a killer bee hive to bring its bees out.
-- but: a set of hives that don't count
local function by_hive(m, x1, y1, x2, y2, but)
    local vx, vy = x2 - x1, y2 - y1
    local len2 = vx * vx + vy * vy
    for n, c in ipairs(m.hives) do
        local t = len2 > 0 and max(0, min(1, ((c[1] - x1) * vx + (c[2] - y1) * vy) / len2)) or 0
        if (x1 + vx * t - c[1]) ^ 2 + (y1 + vy * t - c[2]) ^ 2 <= HIVE_BEES * HIVE_BEES and not (but and but[n]) then return true end
    end
    return false
end

-- points of a road along a way of tiles, from sx,sy to ex,ey: as far apart as STEP and the ground allow;
-- or nil and the tile it can't get to
local function points_along(m, way, sx, sy, ex, ey, shut, near)
    local w = m.w
    local arc = { 0 }
    for k = 2, #way do
        local diag = way[k] % w ~= way[k - 1] % w and floor(way[k] / w) ~= floor(way[k - 1] / w)
        arc[k] = arc[k - 1] + (diag and 1.4142 or 1)
    end
    local pts = {}
    local x, y, k = sx, sy, 1
    while k < #way do
        local pick
        local last = k + 1
        while last < #way and arc[last + 1] - arc[k] <= STEP do last = last + 1 end
        -- no short last hop: share what is left between two
        if last < #way and arc[#way] - arc[last] < STEP / 2 then
            while last > k + 1 and arc[last] - arc[k] > (arc[#way] - arc[k]) / 2 do last = last - 1 end
        end
        local function past(j)   -- the hives the way itself goes by up to its tile j: a line there may too
            local by = {}
            for n, c in ipairs(m.hives) do
                for i = k, j do
                    local tx, ty = way[i] % w, floor(way[i] / w)
                    if i == k then tx, ty = x, y elseif i == #way then tx, ty = ex, ey end   -- the ends stand off their tiles' centres
                    if (tx - c[1]) ^ 2 + (ty - c[2]) ^ 2 <= HIVE_BEES * HIVE_BEES then by[n] = true; break end
                end
            end
            return by
        end
        for j = last, k + 1, -1 do
            local tx, ty = way[j] % w, floor(way[j] / w)
            if j == #way then tx, ty = ex, ey end
            if (open_line(m, x, y, tx, ty, shut, near) and not by_hive(m, x, y, tx, ty, past(j))) or (j == k + 1 and open_line(m, x, y, tx, ty, shut, near, true)) then
                pick = j
                x, y = tx, ty
                break
            end
        end
        if pick == nil then return nil, way[k + 1] end
        k = pick
        if k < #way then pts[#pts + 1] = { x, y } end
    end
    return pts
end

-- a road through the points pts from point a to point b of the network
local function lay(g, a, b, pts, weight)
    local len, last = 0, a
    for _, p in ipairs(pts) do
        local v = vertex(g, p[1], p[2])
        connect(g, last, v, weight, true)
        len = len + dist(g, last, v)
        last = v
    end
    connect(g, last, b, weight, true)
    return len + dist(g, last, b)
end

-- A way round, from point a to point b, for a stretch or a run that has to go. nil when there is none
-- shorter than longest.
local function detour(m, g, a, b, near, longest, shut, room)
    local p, q = g.V[a], g.V[b]
    local straight = open_line(m, p.x, p.y, q.x, q.y, shut, near) and dist(g, a, b) <= STEP
    if straight and not by_hive(m, p.x, p.y, q.x, q.y) then return {}, dist(g, a, b) end
    local function none()   -- past the hive after all, when there is no way round it
        if straight then return {}, dist(g, a, b) end
    end
    local w = m.w
    room = room or 10   -- tiles outside the square of the two it may go
    local x0, x1 = min(p.x, q.x) - room, max(p.x, q.x) + room
    local y0, y1 = min(p.y, q.y) - room, max(p.y, q.y) + room
    local out = {}
    G.setmetatable(out, { __index = function(_, i)
        local x, y = i % w, floor(i / w)
        return x < x0 or x > x1 or y < y0 or y > y1 or (shut ~= nil and shut[i]) or false
    end })
    local s, t = floor(p.y + 0.5) * w + floor(p.x + 0.5), floor(q.y + 0.5) * w + floor(q.x + 0.5)
    if s == t then return none() end
    local on = {}
    for i in pairs(near) do on[i] = true end
    on[t] = nil
    local d, _, from = spread(m, { { s, 1, 0 } }, on, out)
    if d[t] == nil then return none() end
    local way, i = {}, t
    while i ~= nil do table.insert(way, 1, i); i = from[i] end
    local pts = points_along(m, way, p.x, p.y, q.x, q.y, shut, near)
    if pts == nil then return none() end
    local len, lx, ly = 0, p.x, p.y
    for _, c in ipairs(pts) do len = len + sqrt((c[1] - lx) ^ 2 + (c[2] - ly) ^ 2); lx, ly = c[1], c[2] end
    len = len + sqrt((q.x - lx) ^ 2 + (q.y - ly) ^ 2)
    if len > longest then return none() end
    return pts, len
end

-- the tiles of every road but the given stretches
local function tiles_but(m, g, but)
    local skip, on = {}, {}
    for _, e in ipairs(but) do skip[e] = true end
    for _, e in ipairs(g.E) do
        if not e.dead and not skip[e] then
            local p, q = g.V[e.a], g.V[e.b]
            along(p.x, p.y, q.x, q.y, 2, function(x, y) on[y * m.w + x] = true end)
        end
    end
    return on
end

---------------------------------------------------------------------------
-- tidy and mend
---------------------------------------------------------------------------

-- cuts every loop round less than LOOP_AREA of land, or thinner than LOOP_THIN: the longest run of road in it goes
local function cut_loops(g)
    local cut, k = 0, 1
    live(g)
    while k <= #g.E do
        local e = g.E[k]
        local len, way
        if not e.dead then len, way = road_way(g, e.a, e.b, e, LOOP_LONG) end
        if way ~= nil then
            local area = 0
            for j = 1, #way do
                local p, q = g.V[way[j]], g.V[way[j % #way + 1]]
                area = area + p.x * q.y - q.x * p.y
            end
            if abs(area) / 2 < max(LOOP_AREA, (len + dist(g, e.a, e.b)) * LOOP_THIN) then
                -- the loop's runs: between points where another road joins
                local n, joints = #way, {}
                for j = 1, n do
                    if #g.V[way[j]].e > 2 then joints[#joints + 1] = j end
                end
                local best, bl
                if #joints <= 1 then
                    -- a loop by itself opens at its longest stretch; one at the end of a road goes whole
                    for j = 1, n do
                        local s = edge_between(g, way[j], way[j % n + 1])
                        if #joints == 1 then
                            best = best or {}
                            best[#best + 1] = s
                        elseif bl == nil or dist(g, s.a, s.b) > bl then
                            best, bl = { s }, dist(g, s.a, s.b)
                        end
                    end
                else
                    for q = 1, #joints do
                        local run, rl, j = {}, 0, joints[q]
                        repeat
                            local s = edge_between(g, way[j], way[j % n + 1])
                            run[#run + 1] = s
                            rl = rl + dist(g, s.a, s.b) * (s.weight == 3 and 0.5 or 1)   -- the main road stays when it can
                            j = j % n + 1
                        until #g.V[way[j]].e > 2
                        if bl == nil or rl > bl then best, bl = run, rl end
                    end
                end
                for _, s in ipairs(best) do drop(g, s) end
                cut = cut + 1
            end
        end
        if e.dead or way == nil then k = k + 1 end
        if way ~= nil and not e.dead then
            -- the same stretch may close another loop
            local again = road_way(g, e.a, e.b, e, LOOP_LONG)
            if again == nil or again == len then k = k + 1 end
        end
    end
    live(g)
    return cut
end

-- replaces the worst zigzags with a shorter way
local function straighten(m, g)
    local done, tried = 0, {}
    while true do
        local best, br
        for _, e in ipairs(live(g)) do
            for _, v in ipairs({ e.a, e.b }) do
                -- from here on along plain bends
                local pts, es = { v }, {}
                local c, s, len = v, e, 0
                while #es < BEND_SPAN do
                    es[#es + 1] = s
                    len = len + dist(g, s.a, s.b)
                    c = other(s, c)
                    pts[#pts + 1] = c
                    local d = dist(g, v, c)
                    local ratio = len / max(d, 1e-6)
                    if #es >= 2 and c ~= v and d >= BEND_MIN and ratio >= BEND_RATIO and (br == nil or ratio > br)
                        and not tried[v .. ":" .. c] and edge_between(g, v, c) == nil then
                        best, br = { v, c, {}, len, s.weight }, ratio
                        for k, o in ipairs(es) do best[3][k] = o end
                    end
                    if c == v or #g.V[c].e ~= 2 then break end
                    s = g.V[c].e[1] == s and g.V[c].e[2] or g.V[c].e[1]
                end
            end
        end
        if best == nil then break end
        local a, b = best[1], best[2]
        tried[a .. ":" .. b], tried[b .. ":" .. a] = true, true
        local pts = detour(m, g, a, b, tiles_but(m, g, best[3]), best[4] * 0.75)
        if pts ~= nil then
            for _, s in ipairs(best[3]) do drop(g, s) end
            lay(g, a, b, pts, best[5])
            done = done + 1
        end
    end
    return done
end

-- Takes the point off a bend that doubles back: the two neighbours are joined instead. Joining two loose
-- ends that point the same way makes such bends.
local function hairpins(m, g, shut)
    local done, tried = 0, {}
    local v = 1
    while v <= #g.V do
        local p = g.V[v]
        local again = false
        if #p.e == 2 and not tried[v] then
            local e, f = p.e[1], p.e[2]
            local a, b = other(e, v), other(f, v)
            local ax, ay, bx, by = g.V[a].x - p.x, g.V[a].y - p.y, g.V[b].x - p.x, g.V[b].y - p.y
            local la, lb = dist(g, a, v), dist(g, b, v)
            if (ax * bx + ay * by) / max(1e-6, la * lb) > HAIRPIN then
                tried[v] = true
                if edge_between(g, a, b) == nil and (e.new or f.new) then
                    local pts = detour(m, g, a, b, tiles_but(m, g, { e, f }), (la + lb) * 0.8, shut)
                    if pts ~= nil then
                        drop(g, e)
                        drop(g, f)
                        lay(g, a, b, pts, min(e.weight, f.weight))
                        done, again = done + 1, true
                    end
                end
            end
        end
        v = again and 1 or v + 1
    end
    live(g)
    return done
end

-- A road that comes within TOUCH tiles of a point of another is led through that point.
local function touch(m, g)
    for v = 1, #g.V do
        local p = g.V[v]
        local k = 1
        while #p.e > 0 and k <= #g.E do
            local f = g.E[k]
            if not f.dead and f.a ~= v and f.b ~= v then
                local d, t = off_edge(g, f, p.x, p.y)
                local a, b = f.a, f.b
                -- not where the two only meet at the next point
                if d < TOUCH and t > 0 and t < 1 and dist(g, a, v) > 1 and dist(g, b, v) > 1
                    and edge_between(g, a, v) == nil and edge_between(g, b, v) == nil
                    and open_line(m, g.V[a].x, g.V[a].y, p.x, p.y, nil, nil, true) and open_line(m, p.x, p.y, g.V[b].x, g.V[b].y, nil, nil, true) then
                    drop(g, f)
                    connect(g, a, v, f.weight, true, f.road)
                    connect(g, v, b, f.weight, true, f.road)
                end
            end
            k = k + 1
        end
    end
    -- Two points of different roads that near each other become one: else the two roads run on side by side
    -- and shut in a strip of land no loop is seen round.
    for v = 1, #g.V do
        local p = g.V[v]
        for u = v + 1, #g.V do
            local q = g.V[u]
            if #p.e > 0 and #q.e > 0 and abs(p.x - q.x) < TOUCH and dist(g, v, u) < TOUCH and edge_between(g, v, u) == nil then
                local ok = true
                for _, e in ipairs(q.e) do
                    local o = other(e, u)
                    ok = ok and edge_between(g, v, o) == nil and open_line(m, g.V[o].x, g.V[o].y, p.x, p.y, nil, nil, true)
                end
                if ok then
                    local list = {}
                    for _, e in ipairs(q.e) do list[#list + 1] = e end
                    for _, e in ipairs(list) do
                        drop(g, e)
                        connect(g, other(e, u), v, e.weight, true, e.road)
                    end
                end
            end
        end
    end
    live(g)
end

-- drops side roads that end nowhere within STUB tiles of the road they leave
local function drop_stubs(g, keep)
    local n = 0
    for v = 1, #g.V do
        if #g.V[v].e == 1 and not keep[v] then
            local pts, es = run_from(g, v, g.V[v].e[1])
            local len = 0
            for _, s in ipairs(es) do len = len + dist(g, s.a, s.b) end
            if len < STUB and #g.V[pts[#pts]].e >= 3 then
                for _, s in ipairs(es) do drop(g, s) end
                n = n + 1
            end
        end
    end
    live(g)
    return n
end

-- the tile of something that must stay (or ground a road can't have) under stretch e, or nil
local function blocked(m, g, e)
    local p, q = g.V[e.a], g.V[e.b]
    local hit
    along(p.x, p.y, q.x, q.y, FINE, function(x, y)
        local i = y * m.w + x
        if (m.things[i] and #m.things[i] > 0) or not m.pass[i] then hit = i; return false end
    end)
    return hit
end

-- leads the roads around what stands on them. Returns stretches led around, stretches left.
local function mend(m, g)
    local done, w = 0, m.w
    -- points that stand on something: moved to the nearest open tile from which every stretch is open
    for v = 1, #g.V do
        local p = g.V[v]
        local i = floor(p.y + 0.5) * w + floor(p.x + 0.5)
        if #p.e > 0 and m.things[i] and #m.things[i] > 0 then
            local spots = {}
            for dy = -4, 4 do
                for dx = -4, 4 do
                    if m.step[i + dy * w + dx] ~= nil then spots[#spots + 1] = { dx, dy, dx * dx + dy * dy } end
                end
            end
            table.sort(spots, function(a, b)
                if a[3] ~= b[3] then return a[3] < b[3] end
                if a[1] ~= b[1] then return a[1] < b[1] end
                return a[2] < b[2]
            end)
            local near, moved = tiles_but(m, g, p.e), false
            for _, s in ipairs(spots) do
                local x, y = i % w + s[1], floor(i / w) + s[2]
                local ok = true
                for _, e in ipairs(p.e) do
                    local o = g.V[other(e, v)]
                    ok = ok and open_line(m, x, y, o.x, o.y, nil, near)
                end
                if ok then
                    p.x, p.y, moved = x, y, true
                    for _, e in ipairs(p.e) do e.new = true end
                    break
                end
            end
            -- else to a near one from which every stretch can be led around what is in its way
            local ox, oy = p.x, p.y
            for k = 1, moved and 0 or min(MOVES, #spots) do
                p.x, p.y = i % w + spots[k][1], floor(i / w) + spots[k][2]
                local ways = {}
                for _, e in ipairs(p.e) do
                    local pts = detour(m, g, e.a, e.b, tiles_but(m, g, { e }), dist(g, e.a, e.b) * 1.8 + 6)
                    if pts == nil then ways = nil; break end
                    ways[#ways + 1] = { e, pts }
                end
                if ways ~= nil then
                    for _, way in ipairs(ways) do
                        drop(g, way[1])
                        lay(g, way[1].a, way[1].b, way[2], way[1].weight)
                    end
                    moved = true
                    break
                end
                p.x, p.y = ox, oy
            end
            if moved then done = done + 1 end
        end
    end
    live(g)
    for k = 1, #g.E do   -- not the ones laid here
        local e = g.E[k]
        if blocked(m, g, e) then
            local pts = detour(m, g, e.a, e.b, tiles_but(m, g, { e }), dist(g, e.a, e.b) * 1.8 + 6)
            if pts ~= nil then
                local a, b, weight = e.a, e.b, e.weight
                drop(g, e)
                lay(g, a, b, pts, weight)
                done = done + 1
            end
        end
    end
    local left = 0
    for _, e in ipairs(live(g)) do
        if blocked(m, g, e) then left = left + 1 end
    end
    return done, left
end

---------------------------------------------------------------------------
-- join and lead
---------------------------------------------------------------------------

-- Joins the pieces of the network, and the goals to it: { name, { { tile, start cost }, ... } }, where a
-- road may end on any of a goal's tiles. The cheapest ways are taken first and none that would close a
-- circle, so the result is the least new road that joins everything the open ground lets it join.
-- Returns the number of ways laid, their length, which goals were reached, and the tiles no road could be
-- drawn over all the same (nil when there were none).
local function join_once(m, g, goals, shut, limit)
    local w = m.w
    local of, n = pieces(g)
    local on = raster(m, g)
    local sources = {}
    local per_tile = 2 * 6   -- the cost of a tile of road over plain ground, about
    for v, p in ipairs(g.V) do
        if #p.e > 0 then
            local i = floor(p.y + 0.5) * w + floor(p.x + 0.5)
            -- a loose end is the best place to go on from, a point with three roads the worst
            sources[#sources + 1] = { i, of[v], (#p.e == 1 and 0 or #p.e == 2 and 1 or 2) * JOIN_ELSEWHERE * per_tile }
        end
    end
    for i, e in pairs(on) do sources[#sources + 1] = { i, of[e.a], (JOIN_ELSEWHERE + 3) * per_tile } end
    local goal_at = {}
    for k, goal in ipairs(goals) do
        for _, t in ipairs(goal[2]) do
            if m.step[t[1]] ~= nil and not on[t[1]] and not (shut and shut[t[1]]) then
                sources[#sources + 1] = { t[1], n + k, t[2] * per_tile }
                goal_at[t[1]] = k
            end
        end
    end
    table.sort(sources, function(a, b)
        if a[3] ~= b[3] then return a[3] < b[3] end
        if a[1] ~= b[1] then return a[1] < b[1] end
        return a[2] < b[2]
    end)
    local d, label, from = spread(m, sources, on, shut, limit)
    -- where two pieces' reaches meet: the cheapest spot per pair
    local best, list = {}, {}
    for i = 0, m.N - 1 do
        local a = label[i]
        if a ~= nil then
            for k = 1, 4 do
                local j = i + (k == 1 and 1 or k == 2 and w or k == 3 and w + 1 or w - 1)
                local b = label[j]
                -- not between two closed tiles that touch at a corner, nor through a road that runs there
                local c = k == 3 and i + 1 or i - 1
                if b ~= nil and b ~= a and (k <= 2 or (m.step[c] and m.step[i + w] and not on[c] and not on[i + w])) then
                    local key = min(a, b) * 10000 + max(a, b)
                    local c = d[i] + d[j]
                    local s = best[key]
                    if s == nil then s = { c, i, j, key }; best[key] = s; list[#list + 1] = s
                    elseif c < s[1] then s[1], s[2], s[3] = c, i, j end
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a[1] ~= b[1] then return a[1] < b[1] end
        return a[4] < b[4]
    end)

    local group = {}
    for k = 1, n + #goals do group[k] = k end
    local function root_of(k)
        while group[k] ~= k do k = group[k] end
        return k
    end
    local near = {}
    for i in pairs(on) do near[i] = true end
    -- the network's point for the tile a way starts from
    local new_pt = {}   -- goal tiles that got a point
    local function attach(i)
        if goal_at[i] ~= nil and new_pt[i] == nil then new_pt[i] = vertex(g, i % w, floor(i / w)) end
        if new_pt[i] ~= nil then return new_pt[i] end
        local x, y = i % w, floor(i / w)
        local pick, pd, pt
        for _, e in ipairs(g.E) do
            if not e.dead then
                local dd, t = off_edge(g, e, x, y)
                if pd == nil or dd < pd then pick, pd, pt = e, dd, t end
            end
        end
        if pick == nil or pd > 4 then return nil end
        return split(g, pick, pt)
    end
    local laid, length, reached, stuck = 0, 0, {}, nil
    local used = {}   -- tiles of ways already laid here: a second one that meets them ends there
    for _, s in ipairs(list) do
        local a, b = root_of(label[s[2]]), root_of(label[s[3]])
        if a ~= b and (limit == nil or s[1] <= limit) then
            local way = {}
            local i = s[2]
            while i ~= nil do
                table.insert(way, 1, i)
                if used[i] then break end
                i = from[i]
            end
            i = s[3]
            while i ~= nil do
                way[#way + 1] = i
                if used[i] then break end
                i = from[i]
            end
            local mark_v, mark_e = #g.V, #g.E
            local va, vb = attach(way[1]), attach(way[#way])
            local pts, at
            if va ~= nil and vb ~= nil and va ~= vb then
                local p, q = g.V[va], g.V[vb]
                pts, at = points_along(m, way, p.x, p.y, q.x, q.y, shut, near)
                if pts == nil then stuck = stuck or {}; stuck[#stuck + 1] = at end
            end
            if pts ~= nil then
                length = length + lay(g, va, vb, pts, 1)
                laid = laid + 1
                group[a] = b
                for _, t in ipairs(way) do used[t] = true end
                -- the drawn line, for the ways after this one
                for k = mark_e + 1, #g.E do
                    local e = g.E[k]
                    if not e.dead then
                        local p, q = g.V[e.a], g.V[e.b]
                        along(p.x, p.y, q.x, q.y, 2, function(x, y) near[y * w + x] = true end)
                    end
                end
            end
        end
    end
    live(g)
    for k, goal in ipairs(goals) do
        for _, t in ipairs(goal[2]) do
            if new_pt[t[1]] ~= nil and goal_at[t[1]] == k and #g.V[new_pt[t[1]]].e > 0 then
                -- two ways that end on two tiles of one goal don't meet yet: another round joins them
                if reached[k] ~= nil and reached[k] ~= new_pt[t[1]] then stuck = stuck or {} end
                reached[k] = new_pt[t[1]]
            end
        end
    end
    cross(g)
    return laid, length, reached, stuck
end

-- join_once, and again with the tiles closed that no road could be drawn over
-- longest: tiles a way may be long
local function join(m, g, goals, shut, longest)
    local laid, length, reached = 0, 0, {}
    local off = {}
    for i in pairs(shut or {}) do off[i] = true end
    for _ = 1, JOIN_TRIES do
        local todo, of = {}, {}
        for k, goal in ipairs(goals) do
            if reached[k] == nil then todo[#todo + 1] = goal; of[#todo] = k end
        end
        local n, len, got, stuck = join_once(m, g, todo, off, longest and longest * 12)
        laid, length = laid + n, length + len
        for k, v in pairs(got) do reached[of[k]] = v end
        if stuck == nil then break end
        for _, i in ipairs(stuck) do off[i] = true end
    end
    return laid, length, reached
end

-- joins loose ends to a road close by over land that is far along the roads, so they go somewhere
local function link_ends(m, g, keep)
    local laid, length = 0, 0
    local w = m.w
    for v = 1, #g.V do
        if laid < LINKS and #g.V[v].e == 1 and not keep[v] then
            local on, pt = raster(m, g)
            local i = floor(g.V[v].y + 0.5) * w + floor(g.V[v].x + 0.5)
            local walk_on = {}
            for t in pairs(on) do walk_on[t] = true end
            local d, _, from = spread(m, { { i, 1, 0 } }, walk_on, nil, LINK_LONG * 2 * 6)
            -- points of the roads next to where it got, the cheapest first
            local spots = {}
            for t, o in pairs(pt) do
                if o ~= v then
                    local c, at
                    for dy = -1, 1 do
                        for dx = -1, 1 do
                            local j = t + dy * w + dx
                            if d[j] ~= nil and (c == nil or d[j] < c or (d[j] == c and j < at)) then c, at = d[j], j end
                        end
                    end
                    if c ~= nil then spots[#spots + 1] = { c + (#g.V[o].e == 1 and 0 or #g.V[o].e == 2 and 60 or 200), at, o } end
                end
            end
            table.sort(spots, function(a, b)
                if a[1] ~= b[1] then return a[1] < b[1] end
                return a[3] < b[3]
            end)
            for k = 1, min(3, #spots) do
                local at, o = spots[k][2], spots[k][3]
                if road_way(g, v, o, nil, LINK_GAIN) == nil then
                    local way, j = {}, at
                    while j ~= nil do table.insert(way, 1, j); j = from[j] end
                    way[#way + 1] = floor(g.V[o].y + 0.5) * w + floor(g.V[o].x + 0.5)
                    local pts = points_along(m, way, g.V[v].x, g.V[v].y, g.V[o].x, g.V[o].y, nil, walk_on)
                    if pts ~= nil then
                        length = length + lay(g, v, o, pts, 1)
                        laid = laid + 1
                        break
                    end
                end
            end
        end
    end
    live(g)
    return laid, length
end

-- tiles between a goal's middle and the nearest road tile
local function road_near(on, w, i, r)
    local best = huge
    local x, y = i % w, floor(i / w)
    for dy = -r, r do
        for dx = -r, r do
            if on[(y + dy) * w + x + dx] then best = min(best, sqrt(dx * dx + dy * dy)) end
        end
    end
    return best <= r and best or huge
end

-- the tiles from lo to hi tiles around i a road may end on
local function ring(m, i, lo, hi, cost, out)
    local w = m.w
    for dy = -hi, hi do
        for dx = -hi, hi do
            local r = sqrt(dx * dx + dy * dy)
            if r >= lo and r <= hi and m.step[i + dy * w + dx] ~= nil then out[#out + 1] = { i + dy * w + dx, cost } end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Out again
---------------------------------------------------------------------------

-- The joined roads' main road: the way along the roads from the spawn portal to the Pig King, and on past each
-- of its two ends to the farthest point of the network there is, over points the main road has not been to. The
-- portal and the Pig King mostly stand at the tip of a short branch, so it may go on from a junction near the
-- end too. The lines save its stretches as road (weight 3: the game's cobbles) whatever they were; the rest are
-- trails. Returns its stretches as a set, its length, whether it goes by the Pig King and how many of the two
-- ends it goes on past; nil when no road comes near the portal.
function ROADS.main_road(m, g)
    local w = m.w
    local function nearest(i)   -- the network's point nearest to tile i, within MAIN_NEAR
        local best, bd
        for v, p in ipairs(g.V) do
            if #p.e > 0 then
                local d = (p.x - i % w) ^ 2 + (p.y - floor(i / w)) ^ 2
                if bd == nil or d < bd then best, bd = v, d end
            end
        end
        if best ~= nil and bd <= MAIN_NEAR * MAIN_NEAR then return best end
    end
    local portal = (m.at["multiplayer_portal"] or m.at["spawnpoint_master"] or {})[1]
    local a = portal and nearest(portal)
    if a == nil then return nil end
    local wide, on, len = {}, { [a] = true }, 0   -- on: the points the main road goes through
    local function take(way)
        on[way[1]] = true
        for k = 2, #way do
            local e = edge_between(g, way[k - 1], way[k])
            if not wide[e] then wide[e] = true; len = len + dist(g, way[k - 1], way[k]) end
            on[way[k]] = true
        end
    end
    -- the way to the farthest point there is without meeting the main road again, from way's first point or one
    -- within MAIN_SPUR of it along the way
    local arms = 0
    local function arm(way)
        local d, prev, done, last = {}, {}, {}, nil
        local at = 0
        for i = 1, #way do
            if i > 1 then at = at + dist(g, way[i - 1], way[i]) end
            if at > MAIN_SPUR then break end
            d[way[i]] = 0
        end
        while true do
            local c
            for v, dv in pairs(d) do
                if not done[v] and (c == nil or dv < d[c] or (dv == d[c] and v < c)) then c = v end
            end
            if c == nil then break end
            done[c], last = true, c
            for _, e in ipairs(g.V[c].e) do
                local o = other(e, c)
                if not on[o] and (d[o] == nil or d[c] + dist(g, c, o) < d[o]) then d[o] = d[c] + dist(g, c, o); prev[o] = c end
            end
        end
        if d[last] < MAIN_ARM then return end
        local out, c = { last }, last
        while prev[c] ~= nil do c = prev[c]; out[#out + 1] = c end
        take(out)
        arms = arms + 1
        return out
    end
    local king = (m.at["pigking"] or {})[1]
    local k = king and nearest(king)
    local _, way
    if k ~= nil and k ~= a then _, way = road_way(g, a, k, nil, huge) end
    if way ~= nil then   -- from the Pig King to the portal
        take(way)
        arm(way)
    else
        k = nil
        way = arm({ a }) or { a }
    end
    local back = {}
    for i = #way, 1, -1 do back[#back + 1] = way[i] end
    arm(back)
    if len == 0 then return nil end
    return wide, len, k ~= nil, arms
end

-- The network as lines. At a point where several stretches meet, the two of one game road go on into
-- each other, then the two that make the straightest line. wide: the stretches to save as road, and no others; nil: as they are.
function ROADS.lines(g, wide)
    local function weight_of(e)
        if wide == nil then return e.weight end
        return wide[e] and 3 or e.weight == 3 and 1 or e.weight   -- what is left of the game's own cobbled road is a trail
    end
    local goes_on = {}   -- goes_on[e][v]: the stretch after e at point v
    for _, e in ipairs(g.E) do goes_on[e] = {} end
    for v, p in ipairs(g.V) do
        local pairs_ = {}
        for i = 1, #p.e do
            for j = i + 1, #p.e do
                local e, f = p.e[i], p.e[j]
                if weight_of(e) == weight_of(f) then
                    local a, b = g.V[other(e, v)], g.V[other(f, v)]
                    local ax, ay, bx, by = a.x - p.x, a.y - p.y, b.x - p.x, b.y - p.y
                    local cos = (ax * bx + ay * by) / max(1e-6, sqrt((ax * ax + ay * ay) * (bx * bx + by * by)))
                    -- (the main road goes on through any junction, however sharp)
                    if #p.e == 2 or cos < 0.5 or (wide ~= nil and wide[e] and wide[f]) then
                        pairs_[#pairs_ + 1] = { cos - (e.road ~= nil and e.road == f.road and 1 or 0), i, j }
                    end
                end
            end
        end
        table.sort(pairs_, function(a, b)
            if a[1] ~= b[1] then return a[1] < b[1] end
            if a[2] ~= b[2] then return a[2] < b[2] end
            return a[3] < b[3]
        end)
        for _, c in ipairs(pairs_) do
            local e, f = p.e[c[2]], p.e[c[3]]
            if goes_on[e][v] == nil and goes_on[f][v] == nil then goes_on[e][v], goes_on[f][v] = f, e end
        end
    end
    local main, side, taken = {}, {}, {}   -- the main road first, as the game has it
    local function trace(e, v)
        local xs, ys = { g.V[v].x }, { g.V[v].y }
        local weight, new = weight_of(e), true
        while e ~= nil and not taken[e] do
            taken[e] = true
            new = new and e.new
            v = other(e, v)
            xs[#xs + 1], ys[#ys + 1] = g.V[v].x, g.V[v].y
            e = goes_on[e][v]
        end
        if #xs == 2 then   -- the game draws no road of two points
            table.insert(xs, 2, cut((xs[1] + xs[2]) / 2, g.w))
            table.insert(ys, 2, cut((ys[1] + ys[2]) / 2, g.h))
        end
        local list = weight == 3 and main or side
        list[#list + 1] = { weight, xs, ys }
    end
    for pass = 1, 2 do   -- last the lines that go round and round
        for _, e in ipairs(g.E) do
            for _, v in ipairs({ e.a, e.b }) do
                if not taken[e] and (pass == 2 or goes_on[e][v] == nil) then trace(e, v) end
            end
        end
    end
    for _, l in ipairs(side) do main[#main + 1] = l end
    return main
end

---------------------------------------------------------------------------
-- The other shapes
---------------------------------------------------------------------------

-- Loose ends that lead nowhere: each goes on to a place no road comes near, or goes when it is short and there is
-- none. keep: points that stay. Returns how many went on, how many went, and the length of the new road.
local function finish_ends(m, g, keep)
    local w = m.w
    local function near_place(v)
        local p = g.V[v]
        for _, t in ipairs(m.places) do
            if (p.x - t % w) ^ 2 + (p.y - floor(t / w)) ^ 2 <= PLACE_NEAR * PLACE_NEAR then return true end
        end
        return false
    end
    local led, gone, length = 0, 0, 0
    for v = 1, #g.V do
        if #g.V[v].e == 1 and not keep[v] and not near_place(v) then
            local p, on = g.V[v], raster(m, g)
            -- off every road by more than TOUCH, but round the end itself
            local shut = {}
            for t in pairs(on) do
                for dy = -TOUCH - 1, TOUCH + 1 do
                    for dx = -TOUCH - 1, TOUCH + 1 do
                        local x, y = t % w + dx, floor(t / w) + dy
                        if (x - p.x) ^ 2 + (y - p.y) ^ 2 > (TOUCH + 2) ^ 2 then shut[y * w + x] = true end
                    end
                end
            end
            local d, _, from = spread(m, { { floor(p.y + 0.5) * w + floor(p.x + 0.5), 1, 0 } }, on, shut, PLACE_REACH * 2 * 6)
            local spots, listed = {}, {}
            for _, t in ipairs(m.places) do
                if road_near(on, w, t, PLACE_NEAR) == huge then
                    for _, s in ipairs(ring(m, t, 3, 5, 0, {})) do
                        local i = s[1]
                        if (d[i] or 0) > 0 and not listed[i] then listed[i] = true; spots[#spots + 1] = i end
                    end
                end
            end
            table.sort(spots, function(a, b)
                if d[a] ~= d[b] then return d[a] < d[b] end
                return a < b
            end)
            local pts, at
            for k = 1, min(PLACE_TRIES, #spots) do   -- the nearest a road can be drawn to
                at = spots[k]
                local way, j = {}, at
                while j ~= nil do table.insert(way, 1, j); j = from[j] end
                pts = points_along(m, way, p.x, p.y, at % w, floor(at / w), shut, on)
                if pts ~= nil then break end
            end
            if pts ~= nil then
                length = length + lay(g, v, vertex(g, at % w, floor(at / w)), pts, 1)
                led = led + 1
            else
                local run, es = run_from(g, v, p.e[1])
                local len = 0
                for _, e in ipairs(es) do len = len + dist(g, e.a, e.b) end
                local stays = len >= PLACE_STUB or #g.V[run[#run]].e < 3
                if not stays then   -- nor does one go that passes a place no other road does
                    local rest = tiles_but(m, g, es)
                    for _, t in ipairs(m.places) do
                        if road_near(on, w, t, PORTAL_NEAR) < huge and road_near(rest, w, t, PORTAL_NEAR) == huge then stays = true; break end
                    end
                end
                if not stays then
                    for _, e in ipairs(es) do drop(g, e) end
                    gone = gone + 1
                end
            end
            live(g)
        end
    end
    return led, gone, length
end

-- the goals of a list of landmarks: per landmark the one of its kind nearest to tile i, one tile beside it a road
-- can come to, so that ways from two sides meet there: { name, { { tile, 0 } }, distance squared, the landmark's tile }
local function mark_goals(m, marks, i)
    local w, out = m.w, {}
    for _, kinds in ipairs(marks) do
        local best, bd
        for _, prefab in ipairs(kinds) do
            for _, t in ipairs(m.at[prefab] or {}) do
                local d = (t % w - i % w) ^ 2 + (floor(t / w) - floor(i / w)) ^ 2
                if m.pass[t] and (bd == nil or d < bd) then best, bd = t, d end
            end
        end
        if best ~= nil then
            local spots, pick = ring(m, best, 3, 5, 0, {}), nil
            for _, t in ipairs(spots) do
                if pick == nil or m.step[t[1]] < m.step[pick] then pick = t[1] end
            end
            if pick ~= nil then out[#out + 1] = { kinds[1], { { pick, 0 } }, bd, best } end
        end
    end
    return out
end

-- how many of the tiles (a list) lie inside a closed road
local function inside(ring, tiles, w)
    local xs, ys = {}, {}
    local v, from = 1, nil
    repeat
        local e = ring.V[v].e[1] ~= from and ring.V[v].e[1] or ring.V[v].e[2]
        xs[#xs + 1], ys[#ys + 1] = ring.V[v].x, ring.V[v].y
        v, from = other(e, v), e
    until v == 1
    local n = 0
    for _, i in ipairs(tiles) do
        local x, y = i % w, floor(i / w)
        local odd, l = false, #xs
        for k = 1, #xs do
            if (ys[k] > y) ~= (ys[l] > y) and x < (xs[l] - xs[k]) * (y - ys[k]) / (ys[l] - ys[k]) + xs[k] then odd = not odd end
            l = k
        end
        if odd then n = n + 1 end
    end
    return n
end

-- two straight stretches cross or touch
local function meet(ax, ay, bx, by, cx, cy, dx, dy)
    local function side(px, py, qx, qy, rx, ry) return (qx - px) * (ry - py) - (qy - py) * (rx - px) end
    local function on(px, py, qx, qy, rx, ry) return min(px, qx) <= rx and rx <= max(px, qx) and min(py, qy) <= ry and ry <= max(py, qy) end
    local d1, d2 = side(cx, cy, dx, dy, ax, ay), side(cx, cy, dx, dy, bx, by)
    local d3, d4 = side(ax, ay, bx, by, cx, cy), side(ax, ay, bx, by, dx, dy)
    if d1 * d2 < 0 and d3 * d4 < 0 then return true end
    return (d1 == 0 and on(cx, cy, dx, dy, ax, ay)) or (d2 == 0 and on(cx, cy, dx, dy, bx, by))
        or (d3 == 0 and on(ax, ay, bx, by, cx, cy)) or (d4 == 0 and on(ax, ay, bx, by, dx, dy))
end

-- The outline of a set of tiles in one piece, in order round it (Moore's neighbour tracing), or nil.
local OX, OY = { 1, 1, 0, -1, -1, -1, 0, 1 }, { 0, 1, 1, 1, 0, -1, -1, -1 }
local function outline(set, w, start)
    local out = { start }
    local cur, from = start, 4   -- start is the first tile of the first row: nothing before it
    for _ = 1, 20000 do
        local found
        for n = 1, 8 do
            local k = (from + n) % 8
            if set[cur + OY[k + 1] * w + OX[k + 1]] then found = k; break end
        end
        if found == nil then return nil end
        cur = cur + OY[found + 1] * w + OX[found + 1]
        from = (found % 2 == 0) and (found + 6) % 8 or (found + 5) % 8
        if cur == start then return out end
        out[#out + 1] = cur
    end
end

-- A closed road along the edge of one biome, RINGS_IN tiles inside it. core: the tiles of the biome that deep,
-- without its thin arms. mine: all its tiles. turn: where along the outline the first point goes. Or nil.
-- past: a tile the loop bends in to (beside the spawn portal), or nil.
local function draw_loop(m, core, mine, depth, open, shut, turn, past)
    local w = m.w
    local start
    for i in pairs(core) do
        if start == nil or i < start then start = i end
    end
    local line = start and outline(core, w, start)
    if line == nil or #line < 40 then return nil end
    -- the road keeps to its biome and off the other loops
    local off = G.setmetatable({}, { __index = function(_, i) return not mine[i] or shut[i] or false end })
    local g = { V = {}, E = {}, w = m.w, h = m.h }
    local n = max(6, floor(#line / RINGS_STEP + 0.5))
    -- where the outline comes nearest to the tile to bend in to, and how far that is
    local bend, far
    if past ~= nil and mine[past] and open[past] and not shut[past] then
        for k, at in ipairs(line) do
            local d = sqrt((at % w - past % w) ^ 2 + (floor(at / w) - floor(past / w)) ^ 2)
            if far == nil or d < far then bend, far = k, d end
        end
        if far < 2 or far > RINGS_BEND then bend = nil end   -- (the tile is 3 to 5 off what the loop is to pass)
    end
    local pts, found = {}, 0
    for k = 0, n - 1 do
        local at_k = (floor(turn + k * #line / n)) % #line + 1
        local at = line[at_k]
        local x, y = at % w, floor(at / w)
        local best, bd
        for dy = -3, 3 do
            for dx = -3, 3 do
                local i = (y + dy) * w + x + dx
                local d = dx * dx + dy * dy
                if open[i] and mine[i] and not shut[i] and (depth[i] or 0) >= 3 and (bd == nil or d < bd) then best, bd = i, d end
            end
        end
        if best ~= nil then found = found + 1 end
        -- the points beside the bend give way to it, so the loop comes in and goes out at a wide angle
        local arc = bend and min((at_k - bend) % #line, (bend - at_k) % #line)
        if best ~= nil and not (arc and arc < max(RINGS_STEP, far * 0.75)) then pts[#pts + 1] = { at_k, best } end
    end
    if found < max(5, n * 0.7) then return nil end
    if bend then
        pts[#pts + 1] = { bend, past }
        table.sort(pts, function(a, b) return a[1] < b[1] end)
    end
    local bend_at
    for k, p in ipairs(pts) do
        pts[k] = vertex(g, p[2] % w, floor(p[2] / w))
        if bend and p[2] == past then bend_at = pts[k] end
    end
    if #pts < 5 then return nil end
    -- from point to point; one that can't be reached is left out, two in a row are not
    local first, last, k = pts[1], pts[1], 2
    while k <= #pts + 1 do
        local laid
        for skip = 0, 1 do
            local to = k + skip <= #pts and pts[k + skip] or first
            local d = dist(g, last, to)
            local way = d >= 3 and detour(m, g, last, to, raster(m, g), max(d, RINGS_STEP) * RING_LONG, off, 6)
            if way then
                lay(g, last, to, way, 3)
                last, k, laid = to, k + skip + 1, true
                break
            end
            if to == first then break end
        end
        if not laid then return nil end
        if last == first then break end
    end
    if last ~= first then return nil end
    if bend_at ~= nil and #g.V[bend_at].e == 0 then return nil end   -- the bend was the point left out
    live(g)
    for _, p in ipairs(g.V) do
        if #p.e ~= 0 and #p.e ~= 2 then return nil end
    end
    -- no stretch may meet another but the two it goes on into
    for a = 1, #g.E do
        local e = g.E[a]
        local p, q = g.V[e.a], g.V[e.b]
        for b = a + 1, #g.E do
            local f = g.E[b]
            if e.a ~= f.a and e.a ~= f.b and e.b ~= f.a and e.b ~= f.b then
                local r, t = g.V[f.a], g.V[f.b]
                if meet(p.x, p.y, q.x, q.y, r.x, r.y, t.x, t.y) then return nil end
            end
        end
    end
    -- Nor may the road shut a small part of the land inside it off from the rest: a bend to the portal that
    -- goes out and comes back side by side does. Counted on every tile the road touches, in their box with a
    -- rim of one tile: the land outside is what a walk from the rim gets to, the rest lies inside.
    local on = {}
    for _, e in ipairs(g.E) do
        local p, q = g.V[e.a], g.V[e.b]
        along(p.x, p.y, q.x, q.y, FINE, function(x, y) on[y * w + x] = true end)
    end
    local x0, x1, y0, y1 = huge, -1, huge, -1
    for i in pairs(on) do
        local x, y = i % w, floor(i / w)
        x0, x1, y0, y1 = min(x0, x), max(x1, x), min(y0, y), max(y1, y)
    end
    local bw, bh = x1 - x0 + 3, y1 - y0 + 3
    local function road(j)
        local x, y = x0 - 1 + j % bw, y0 - 1 + floor(j / bw)
        return x >= 0 and x < w and on[y * w + x] == true
    end
    local seen = {}
    local function flood(from)
        local q, k = { from }, 1
        seen[from] = true
        while k <= #q do
            local j = q[k]; k = k + 1
            local x = j % bw
            for _, o in ipairs({ x > 0 and j - 1, x < bw - 1 and j + 1, j - bw, j + bw }) do
                if o and o >= 0 and o < bw * bh and not seen[o] and not road(o) then seen[o] = true; q[#q + 1] = o end
            end
        end
        return #q
    end
    flood(0)
    for j = 0, bw * bh - 1 do
        if not seen[j] and not road(j) then
            local n = flood(j)
            if n >= 15 and n < LOOP_AREA then return nil end   -- under 15: a gap where the road runs beside itself
        end
    end
    return g, bend ~= nil
end

-- A few closed roads, each on its own and each round one biome: the spawn portal's first (its loop bends in to
-- past, the tile beside the portal), then the biggest biomes there are, by their tiles; never the swamp. Returns the network and how many, or nil when there is room for one loop or none.
local function draw_rings(m, open, portal, past, rng)
    local w, N = m.w, m.N
    local MARSH = G.WORLD_TILES.MARSH
    -- A biome here is one of the game's, but a small one (the clearing round the spawn portal is its own, of about
    -- 100 tiles) counts as part of the neighbour it shares the longest edge with. The rooms the game keeps roads
    -- out of are no part of it: the loop of a biome with such a room goes round the rest. They do count for its
    -- size: a goose breeding ground with one such room is no small biome, and no neighbour's loop goes into it.
    local biome, size, edge, low = {}, {}, {}, {}
    for i = 0, N - 1 do
        local b = m.pass[i] and m.biome[i]
        if b then
            size[b] = (size[b] or 0) + 1
            if not m.poison[i] then biome[i] = b; low[b] = low[b] or i end
        end
    end
    for i = 0, N - 1 do
        local b = biome[i]
        if b and size[b] < RINGS_SMALL then
            for _, j in ipairs({ i - 1, i + 1, i - w, i + w }) do
                local o = biome[j]
                if o and o ~= b and size[o] >= RINGS_SMALL then
                    edge[b] = edge[b] or {}
                    edge[b][o] = (edge[b][o] or 0) + 1
                end
            end
        end
    end
    local into = {}
    for b, list in pairs(edge) do
        for o, n in pairs(list) do
            -- (a tie goes by where the neighbours lie: their numbers come from the order the game lists rooms in)
            if into[b] == nil or n > list[into[b]] or (n == list[into[b]] and low[o] < low[into[b]]) then into[b] = o end
        end
    end
    for i, b in pairs(biome) do
        if into[b] then biome[i] = into[b] end
    end
    -- how deep in its biome each tile is: 1 on its edge
    local depth, q = {}, {}
    for i = 0, N - 1 do
        if m.pass[i] and biome[i] ~= nil then
            local b = biome[i]
            if biome[i - 1] ~= b or biome[i + 1] ~= b or biome[i - w] ~= b or biome[i + w] ~= b then depth[i] = 1; q[#q + 1] = i end
        end
    end
    local k = 1
    while k <= #q do
        local i = q[k]; k = k + 1
        for n = 1, 8 do
            local j = i + OY[n] * w + OX[n]
            if depth[j] == nil and m.pass[j] and biome[j] ~= nil then depth[j] = depth[i] + 1; q[#q + 1] = j end
        end
    end
    -- per biome: its tiles, and its core, the biggest piece of what lies deeper than the road, widened back to the road
    local all, order = {}, {}
    for i = 0, N - 1 do
        local b = m.pass[i] and biome[i]
        if b then
            -- in the order of their first tile: the numbers the biomes have come from the order the game lists rooms in
            if all[b] == nil then all[b] = { mine = {}, n = 0, key = b, marsh = 0, deep = {} }; order[#order + 1] = all[b] end
            local t = all[b]
            t.mine[i], t.n = true, t.n + 1
            if m.tile[i] == MARSH then t.marsh = t.marsh + 1 end
            if (depth[i] or 0) >= RINGS_IN then t.deep[#t.deep + 1] = i end
        end
    end
    for _, t in ipairs(order) do
        local seen, best = {}, nil
        for i = 0, N - 1 do
            if t.mine[i] and not seen[i] and depth[i] >= RINGS_IN + 2 then
                local piece, at = { i }, 1
                seen[i] = true
                while at <= #piece do
                    local c = piece[at]; at = at + 1
                    for _, j in ipairs({ c - 1, c + 1, c - w, c + w }) do
                        if t.mine[j] and not seen[j] and depth[j] >= RINGS_IN + 2 then seen[j] = true; piece[#piece + 1] = j end
                    end
                end
                if best == nil or #piece > #best then best = piece end
            end
        end
        if best ~= nil then
            t.core = {}
            local held = 0
            for _, c in ipairs(best) do
                for dy = -2, 2 do
                    for dx = -2, 2 do
                        local j = c + dy * w + dx
                        if t.mine[j] and depth[j] >= RINGS_IN and not t.core[j] then t.core[j] = true; held = held + 1 end
                    end
                end
            end
            -- a loop round less than most of the biome would leave a whole arm of it out
            if held < RINGS_LAND or held < #t.deep * RINGS_SHARE then t.core = nil end
        end
    end

    local g = { V = {}, E = {}, w = m.w, h = m.h }
    local shut, rings = {}, {}
    local most = RINGS_MOST[1] + floor(rng() * (RINGS_MOST[2] - RINGS_MOST[1] + 1))
    -- The swamp gets no loop: its zones are laid out from its edge inwards (land.lua), and a road along the edge
    -- would take the ground its merm houses and spider dens go on.
    for _, t in ipairs(order) do
        if t.marsh >= t.n / 2 then t.core = nil end
    end
    local home = portal and biome[portal]
    -- the tile a biome's loop bends in to: beside the first landmark of m.bends that stands in the biome
    local function landmark(t)
        for _, kinds in ipairs(m.bends) do
            for _, prefab in ipairs(kinds) do
                for _, i in ipairs(m.at[prefab] or {}) do
                    local at
                    local b = m.biome[i]
                    for _, s in ipairs((into[b] or b) == t.key and ring(m, i, 3, 5, 0, {}) or {}) do
                        if t.mine[s[1]] and (at == nil or m.step[s[1]] < m.step[at]) then at = s[1] end
                    end
                    if at ~= nil then return at, prefab end
                end
            end
        end
    end
    local bends = {}
    while #rings < most do
        local pick, pn
        for _, t in ipairs(order) do
            if t.core ~= nil and not t.tried then
                local n = t.key == home and huge or t.n
                if pn == nil or n > pn then pick, pn = t, n end
            end
        end
        if pick == nil then break end
        pick.tried = true
        -- Three starting places along the outline; first with the bend to the portal or the biome's landmark, then
        -- without. The finished loop has to go round most of the biome too: its points cut the outline's corners.
        local ring, bent
        local to, what = past, nil
        if pick.key ~= home then to, what = landmark(pick) end
        for try = to ~= nil and 0 or 3, 5 do
            ring, bent = draw_loop(m, pick.core, pick.mine, depth, open, shut, (try % 3) * RINGS_STEP / 3, try < 3 and to or nil)
            if ring ~= nil then
                local held = inside(ring, pick.deep, w)
                if held < RINGS_LAND or held < #pick.deep * RINGS_SHARE then ring = nil end
            end
            if ring ~= nil then break end
        end
        if ring ~= nil then
            local at = {}
            for _, p in ipairs(ring.V) do at[#at + 1] = vertex(g, p.x, p.y) end
            for _, e in ipairs(ring.E) do connect(g, at[e.a], at[e.b], 3, true) end
            for i in pairs(raster(m, ring)) do
                for dy = -RINGS_GAP, RINGS_GAP do
                    for dx = -RINGS_GAP, RINGS_GAP do shut[i + dy * w + dx] = true end
                end
            end
            rings[#rings + 1] = pick
            if bent and what ~= nil then bends[#bends + 1] = what end
        end
    end
    if #rings < 2 then return nil end
    live(g)
    return g, #rings, bends
end

-- The rings: the network of loops and a note for the log, or nil and why not.
local function rings(m, portal, rng)
    if portal == nil or not m.pass[portal] then return nil, "no spawn portal on the mainland" end
    -- the tile beside the portal that its biome's loop bends in to; with no open ground there the loop has no bend
    local first = mark_goals(m, { { "multiplayer_portal", "spawnpoint_master" } }, portal)[1]
    -- on any ground that takes a road: a loop joins nothing, so no road has to get to it from the portal
    local g, n, bends = draw_rings(m, m.step, portal, first and first[2][1][1], rng)
    if g == nil then return nil, "under two biomes with room for a loop" end
    local note = string.format("%d rings, %d tiles of road", n, total(g))
    if #bends > 0 then note = note .. ", bent in to: " .. table.concat(bends, " ") end
    -- a loop follows its biome's edge, so the portal can stand well inside it: no road is led there
    if road_near(raster(m, g), m.w, portal, PORTAL_NEAR) == huge then note = note .. ", none by the spawn portal" end
    return g, note
end

-- What must hold for a network before it takes the place of the game's: or why it doesn't.
local function wrong(m, g)
    if #g.E == 0 then return "no road is left" end
    for _, e in ipairs(g.E) do
        local p, q = g.V[e.a], g.V[e.b]
        if not (p.x == p.x and p.y == p.y and abs(p.x) < 1e6 and abs(p.y) < 1e6) then return "a point is not a number" end
        local why = over(m, e.new, p.x, p.y, q.x, q.y)
        if why ~= nil then return string.format("a road would run over %s at %.0f,%.0f", why, p.x, p.y) end
    end
end

-- The first plan: tidy, mend, join, a road to the portal. lines: the game's roads. Returns the
-- network and what was done, or nil and why not. Changes nothing of the game's.
function ROADS.plan(m, entities, root, lines, clutter, rng)
    ground(m, entities, root, clutter, rng)
    local style = m.style
    local portal = ((m.at["multiplayer_portal"] or m.at["spawnpoint_master"] or {}))[1]
    if style.shape == "rings" then
        -- none of the game's roads stay: their network is not built, and no ground is excused for having had a road
        local len = 0
        for _, l in ipairs(lines) do
            for k = 2, #l[2] do len = len + sqrt((l[2][k] - l[2][k - 1]) ^ 2 + (l[3][k] - l[3][k - 1]) ^ 2) end
        end
        local s = { style = style, length_before = len }
        m.was_road = {}
        local g
        g, s.shape = rings(m, portal, rng)
        if g == nil then return nil, s.shape end
        local _
        _, s.after = pieces(g)
        s.length = total(g)
        local why = wrong(m, g)
        if why ~= nil then return nil, why end
        return g, s
    end
    m.was_road = ROADS.tiles(m, lines, 0)
    local g = build(m, lines)
    local s = { style = style, length_before = total(g), loops = 0, bends = 0, stubs = 0, mended = 0, left = 0, joined = 0, linked = 0, new = 0 }
    local _
    _, s.before = pieces(g)
    if style.tidy then
        s.loops = cut_loops(g)
        s.bends = straighten(m, g)
    end
    if style.mend then s.mended, s.left = mend(m, g) end
    if style.tidy then
        s.loops = s.loops + cut_loops(g)
        s.stubs = drop_stubs(g, {})
    end
    local keep = {}
    if style.join then
        local goals = {}
        local on = raster(m, g)
        if portal ~= nil and road_near(on, m.w, portal, PORTAL_NEAR) == huge then
            goals[1] = { "portal", ring(m, portal, 3, 5, 0, {}) }
        end
        local to_portal = goals[1] ~= nil
        for _, prefab in ipairs(STAY_NEAR) do
            local i = (m.at[prefab] or {})[1]
            if i ~= nil and road_near(m.was_road, m.w, i, PORTAL_NEAR) < huge and road_near(on, m.w, i, PORTAL_NEAR) == huge then
                goals[#goals + 1] = { prefab, ring(m, i, 3, 6, 0, {}) }
            end
        end
        -- the Moon Stone, where a road may get to it: the game's own room for it is road-free, a Hooded Forest the roads go through is not
        local stone = (m.at["moonbase"] or {})[1]
        local to_stone = stone ~= nil and not m.poison[stone] and road_near(on, m.w, stone, PORTAL_NEAR) == huge and #goals + 1
        if to_stone then goals[to_stone] = { "moonbase", ring(m, stone, 3, 6, 0, {}) } end
        local len, reached
        s.joined, s.new, reached = join(m, g, goals)
        if to_stone then s.stone = reached[to_stone] and "led there" or "not reached" end
        if not to_portal then s.portal = portal and "had one" or "no portal"
        else s.portal = reached[1] and "led there" or "not reached" end
        for _, v in pairs(reached) do keep[v] = true end
        -- Pieces still apart have only road-free ground between them. One road may cross it to join two of them.
        local _, apart = pieces(g)
        if style.cross and apart > 1 then
            local had = {}
            for _, e in ipairs(g.E) do had[e] = true end
            for i, c in pairs(m.cross_step) do m.step[i] = c end
            local n, more = join(m, g, {})
            for i in pairs(m.cross_step) do m.step[i] = nil end
            -- the ground of the stretches laid just now, two tiles wide on each side (a later step may move a point that far): there such ground is excused
            m.crossed = {}
            for _, e in ipairs(g.E) do
                if not had[e] then
                    local p, q = g.V[e.a], g.V[e.b]
                    along(p.x, p.y, q.x, q.y, FINE, function(x, y)
                        for dy = -2, 2 do
                            for dx = -2, 2 do m.crossed[(y + dy) * m.w + x + dx] = true end
                        end
                        return true
                    end)
                end
            end
            s.crossings, s.joined, s.new = n, s.joined + n, s.new + more
        end
        s.linked, len = link_ends(m, g, keep)
        s.new = s.new + len
        cross(g)
        hairpins(m, g)
        touch(m, g)
        cross(g)
        s.loops = s.loops + cut_loops(g)
    end
    -- the portal's branch can go with a loop
    if style.join and portal ~= nil and road_near(raster(m, g), m.w, portal, PORTAL_NEAR) == huge then
        join(m, g, mark_goals(m, { { "multiplayer_portal", "spawnpoint_master" } }, portal))
    end
    if style.ends then
        local len
        m.places[#m.places + 1] = portal
        s.led, s.gone, len = finish_ends(m, g, keep)
        s.new = s.new + len
    end
    _, s.after = pieces(g)
    s.length = total(g)
    local why = wrong(m, g)
    if why ~= nil then return nil, why end
    return g, s
end

-- The second plan: a road to each wormhole area. areas: per area the tiles of its ends, the innermost
-- first (an end off the mainland is left out). wormholes: all ends. closed: tiles no new road may take
-- (the rearranged swamp). Returns what was done, or nil and why not; the network is changed as it goes.
function ROADS.plan_leads(m, g, areas, wormholes, closed)
    local w = m.w
    local shut = {}
    local function shut_around(i, r)
        for dy = -r, r do
            for dx = -r, r do shut[i + dy * w + dx] = true end
        end
    end
    for i in pairs(closed or {}) do shut_around(i, MARGIN) end
    for _, i in ipairs(wormholes) do shut_around(i, WORM_KEEP - 1) end
    local on = raster(m, g)
    local s = { had = 0, led = 0, missed = {}, new = 0 }
    local goals, of = {}, {}
    for a, ends in ipairs(areas) do
        local near, tiles = huge, {}
        for k, i in ipairs(ends) do
            if m.pass[i] then
                near = min(near, road_near(on, w, i, AREA_NEAR))
                -- the inner wormholes stand closest to the middle of the area
                ring(m, i, WORM_KEEP + 1, AREA_NEAR - 2, (k - 1) * 10, tiles)
            end
        end
        if near <= AREA_NEAR then s.had = s.had + 1 else goals[#goals + 1] = { "area", tiles }; of[#goals] = a end
    end
    if #goals > 0 then
        local _, len, reached = join(m, g, goals, shut)
        s.new = len
        hairpins(m, g, shut)
        cross(g)
        cut_loops(g)   -- a lead that crosses a road shuts a piece of land in
        for k = 1, #goals do
            if reached[k] then s.led = s.led + 1 else s.missed[#s.missed + 1] = of[k] end
        end
    end
    local why = wrong(m, g)
    if why ~= nil then return nil, why end
    on = raster(m, g)
    for _, i in ipairs(wormholes) do
        if m.pass[i] and road_near(on, w, i, 1) < huge then return nil, string.format("a road would touch the wormhole at %d,%d", i % w, floor(i / w)) end
    end
    s.length = total(g)
    local _
    _, s.after = pieces(g)
    return s
end
