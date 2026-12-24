-- Ocean setpiece placement.
--
-- Vanilla drops Moon Quay, Pearl's island, the Giant Whirlpool, Crab King, the Waterlogged
-- forests and the salt ponds on the first free deep-ocean square it finds, usually near the
-- map's edge. This moves the same pieces (same counts) into the water players actually cross:
-- bays next to the mainland, and the strait between the mainland and other land masses.
--
-- How: forest_map calls the global Ocean_PlaceSetPieces once before the void becomes ocean
-- (the "prefill" call, populating tile IMPASSABLE). At that call this file scores every void
-- tile, picks a square for each piece, and places each one with the original function, through
-- a world proxy that reports every tile outside the chosen square as reserved. Pieces placed
-- here are taken out of vanilla's own lists, so nothing is added. A piece that doesn't fit, or
-- fails to place, is left to vanilla.

local G = GLOBAL

-- modworldgenmain also runs in the main sim, where the ocean generator doesn't exist.
local vanilla_place = G.rawget(G, "Ocean_PlaceSetPieces")
if vanilla_place == nil then
    return
end

-- wormhole areas and goose nests on land: its own file, with its own options
modimport("land.lua")

local OCEAN_PIECES = GetModConfigData("ocean_pieces")
if not (OCEAN_PIECES or GetModConfigData("ocean_extras")) then
    return
end

local GIANT_WATERLOG = GetModConfigData("giant_waterlogged")
local OCEAN_EXTRAS = GetModConfigData("ocean_extras")
local MINOR_WATERLOG = GetModConfigData("minor_waterlogged") or 0
local WHIRLPOOL_LUNAR = GetModConfigData("whirlpool_lunar")
local ISLAND_SHALLOWS = OCEAN_PIECES and GetModConfigData("island_shallows")
local LUNAR_GAP = 8  -- tiles of water at most between the Giant Whirlpool's square and Lunar Island
local DEBUG_MAP = GetModConfigData("debug_map")

-- Per generation attempt; reset at every prefill call (forest_map retries Generate).
local state = nil

-- world proxy recording the tiles a vanilla set piece reserves (see state.layout_tiles)
local function recording_world(ws, inner)
    return G.setmetatable({}, { __index = function(_, k)
        if k == "ReserveTile" then
            return function(_, x, y)
                if state then state.layout_tiles[y * 100000 + x] = state.late or true end
                return ws:ReserveTile(x, y)
            end
        end
        if inner then return inner[k] end
        local v = ws[k]
        if type(v) == "function" then
            return function(_, ...) return v(ws, ...) end
        end
        return v
    end })
end

local function place_recorded(world, ...)
    local ws = G.WorldSim
    G.Ocean_SetWorldForOceanGen(recording_world(ws, world))
    local ok, r = G.pcall(vanilla_place, ...)
    G.Ocean_SetWorldForOceanGen(ws)
    if not ok then G.error(r) end
    return r
end

local EDGE = 16       -- vanilla keeps ocean pieces 16 tiles off the map border
local GAP = 6         -- water between two placed pieces
local CROSS_GAP = 10  -- spacing on a crossing, so they spread along it
local MIN_LAND = 500  -- land blobs smaller than this are ignored (small islands)
local R_BAY = 40      -- tiles: land within this counts for the bay score
local R_CROSS = 80    -- tiles: ray length for the crossing score
local CROSS_MIN = 0.12
-- vanilla's findLayoutPositions skips size+1 tiles past a failed corner check, so a single legal
-- position can be jumped over. Each piece gets SLACK free tiles around its square (the scan
-- can't skip a band that wide), and the plan reserves them on top of the margin.
-- The x scan also wraps around (modulo the usable width), and a jump across the wrap lands at
-- the left edge plus the overflow, so a core must start at least its own width plus SLACK
-- right of the left edge (left_min below). y steps one row at a time and needs nothing.
local SLACK = 2

local function log(...)
    print("[WorldLayout] " .. string.format(...))
end

---------------------------------------------------------------------------
-- Map analysis on the pre-ocean tile grid
---------------------------------------------------------------------------

-- 8 directions; diagonal steps are longer, so their ray limits shrink by sqrt(2).
local DIRS = {
    { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 }, { 1, -1 },
}

-- chessboard distance from every tile to the nearest source tile (sources: list of indices)
local function distance_map(w, h, sources)
    local d, q, qh = {}, {}, 1
    for _, i in ipairs(sources) do
        if d[i] == nil then d[i] = 0; q[#q + 1] = i end
    end
    while qh <= #q do
        local i = q[qh]; qh = qh + 1
        local x, y = i % w, math.floor(i / w)
        local nd = d[i] + 1
        for dy = -1, 1 do
            for dx = -1, 1 do
                local nx, ny = x + dx, y + dy
                if nx >= 0 and nx < w and ny >= 0 and ny < h then
                    local j = ny * w + nx
                    if d[j] == nil then d[j] = nd; q[#q + 1] = j end
                end
            end
        end
    end
    return d
end

local function analyse(ws)
    local w, h = ws:GetWorldSize()
    local N = w * h
    local IMP = G.WORLD_TILES.IMPASSABLE
    local void, land = {}, {}
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local t = ws:GetTile(x, y)
            local i = y * w + x
            void[i] = (t == IMP)
            land[i] = G.IsLandTile(t)
        end
    end

    -- land blobs (4-connected); blobs under MIN_LAND get label 0
    local lab, nlab = {}, 0
    for s = 0, N - 1 do
        if land[s] and lab[s] == nil then
            nlab = nlab + 1
            local q, qh = { s }, 1
            lab[s] = nlab
            while qh <= #q do
                local i = q[qh]; qh = qh + 1
                local x = i % w
                local function nb(j)
                    if land[j] and lab[j] == nil then lab[j] = nlab; q[#q + 1] = j end
                end
                if x > 0 then nb(i - 1) end
                if x < w - 1 then nb(i + 1) end
                if i >= w then nb(i - w) end
                if i < N - w then nb(i + w) end
            end
            if #q < MIN_LAND then
                for _, i in ipairs(q) do lab[i] = 0 end
            end
        end
    end

    -- void reachable from the map border (open ocean, as opposed to enclosed lakes)
    local outer, q, qh = {}, {}, 1
    local function push(i) if void[i] and not outer[i] then outer[i] = true; q[#q + 1] = i end end
    for x = 0, w - 1 do push(x); push(N - w + x) end
    for y = 0, h - 1 do push(y * w); push(y * w + w - 1) end
    while qh <= #q do
        local i = q[qh]; qh = qh + 1
        local x = i % w
        if x > 0 then push(i - 1) end
        if x < w - 1 then push(i + 1) end
        if i >= w then push(i - w) end
        if i < N - w then push(i + w) end
    end

    -- per direction: label and distance of the first big land blob along the ray
    local hitlab, hitdist = {}, {}
    for d, dir in ipairs(DIRS) do
        local dx, dy = dir[1], dir[2]
        local hl, hd = {}, {}
        local x0, x1, xs = 0, w - 1, 1
        local y0, y1, ys = 0, h - 1, 1
        if dx > 0 then x0, x1, xs = w - 1, 0, -1 end
        if dy > 0 then y0, y1, ys = h - 1, 0, -1 end
        local limit = (dx ~= 0 and dy ~= 0) and math.floor(R_CROSS / 1.4142) or R_CROSS
        for y = y0, y1, ys do
            for x = x0, x1, xs do
                local nx, ny = x + dx, y + dy
                if nx >= 0 and nx < w and ny >= 0 and ny < h then
                    local j = ny * w + nx
                    local l = lab[j]
                    if l ~= nil and l > 0 then
                        hl[y * w + x], hd[y * w + x] = l, 1
                    elseif hl[j] ~= nil and hd[j] < limit then
                        hl[y * w + x], hd[y * w + x] = hl[j], hd[j] + 1
                    end
                end
            end
        end
        hitlab[d], hitdist[d] = hl, hd
    end

    -- bay score: share of directions with big land within R_BAY
    -- crossing score: share of opposite pairs whose first hits are different land masses
    local bay, cross = {}, {}
    local baylim = {}
    for d, dir in ipairs(DIRS) do
        baylim[d] = (dir[1] ~= 0 and dir[2] ~= 0) and math.floor(R_BAY / 1.4142) or R_BAY
    end
    for i = 0, N - 1 do
        if void[i] then
            local b, c = 0, 0
            for d = 1, 8 do
                local hd = hitdist[d][i]
                if hd ~= nil and hd <= baylim[d] then b = b + 1 end
            end
            for d = 1, 4 do
                local a, o = hitlab[d][i], hitlab[d + 4][i]
                if a ~= nil and o ~= nil and a ~= o then c = c + 1 end
            end
            bay[i], cross[i] = b / 8, c / 4
        else
            bay[i], cross[i] = 0, 0
        end
    end

    -- chessboard distance to Lunar Island's land: Meteor and Pebble Beach turf, which only it
    -- has at this point. nil when the world has no Lunar Island.
    local lunar_d
    local METEOR, PEBBLE = G.WORLD_TILES.METEOR, G.WORLD_TILES.PEBBLEBEACH
    local lq = {}
    for i = 0, WHIRLPOOL_LUNAR and N - 1 or -1 do
        if land[i] then
            local t = ws:GetTile(i % w, math.floor(i / w))
            if t == METEOR or t == PEBBLE then lq[#lq + 1] = i end
        end
    end
    if #lq > 0 then
        lunar_d = distance_map(w, h, lq)
        log("Lunar Island: %d tiles of Meteor and Pebble Beach", #lq)
    end

    return { w = w, h = h, N = N, void = void, outer = outer, bay = bay, cross = cross, lunar_d = lunar_d }
end

-- summed-area table over a 0-based w*h grid, value(i) -> number
local function integral(m, value)
    local w, h = m.w, m.h
    local I = {}
    local W1 = w + 1
    for x = 0, w do I[x] = 0 end
    for y = 1, h do
        local row = 0
        I[y * W1] = 0
        for x = 1, w do
            row = row + value((y - 1) * w + (x - 1))
            I[y * W1 + x] = I[(y - 1) * W1 + x] + row
        end
    end
    return I, W1
end

local function boxsum(I, W1, x, y, S)
    return I[(y + S) * W1 + x + S] - I[y * W1 + x + S] - I[(y + S) * W1 + x] + I[y * W1 + x]
end

-- best square of side S whose tiles are all allowed; mean score, top-left x, y.
-- core: optional { mask, margin, side }: the inner side*side square must not touch mask.
-- need (optional): a tile mask the square must contain at least one tile of
local function best_square(m, allowed, score, S, xr, yr, core, need)
    local IA, W1 = integral(m, function(i) return allowed[i] and 1 or 0 end)
    local IS = integral(m, function(i) return score[i] end)
    local IC = core and integral(m, function(i) return core[1][i] and 1 or 0 end)
    local IN = need and integral(m, function(i) return need[i] and 1 or 0 end)
    local SS = S * S
    local bx, by, bm = nil, nil, -1
    local xa, xb = EDGE, m.w - EDGE - S
    local ya, yb = EDGE, m.h - EDGE - S
    if xr then xa, xb = math.max(xa, xr[1]), math.min(xb, xr[2]) end
    if yr then ya, yb = math.max(ya, yr[1]), math.min(yb, yr[2]) end
    for y = ya, yb do
        for x = xa, xb do
            if boxsum(IA, W1, x, y, S) == SS
                and (IC == nil or boxsum(IC, W1, x + core[2], y + core[2], core[3]) == 0)
                and (IN == nil or boxsum(IN, W1, x, y, S) > 0) then
                local mean = boxsum(IS, W1, x, y, S) / SS
                if mean > bm then bx, by, bm = x, y, mean end
            end
        end
    end
    return bx, by, bm
end

---------------------------------------------------------------------------
-- Pieces
---------------------------------------------------------------------------

-- layout side in tiles, the way ocean_gen's GetLayoutSize computes it
local function layout_side(obj_layout, name)
    local layout = obj_layout.LayoutForDefinition(name)
    if layout.ground then
        return math.max(2, #layout.ground)
    end
    local prefabs = obj_layout.ConvertLayoutToEntitylist(layout)
    local x0, y0, x1, y1 = 1e6, 1e6, -1e6, -1e6
    for _, p in ipairs(prefabs) do
        x0 = math.min(x0, p.x); x1 = math.max(x1, p.x)
        y0 = math.min(y0, p.y); y1 = math.max(y1, p.y)
    end
    return math.ceil(layout.scale * math.max(x1 - x0, y1 - y0))
end

-- Pieces.
--
-- Room pieces (Moon Quay, Pearl, Crab King, the Whirlpool) come from vanilla's ocean rooms, which
-- run after the void becomes ocean. They are planned at the prefill call with everything else,
-- but placed when PopulateOcean runs, from that room's own count: a world whose rooms don't
-- list them (the classic task set) gets none, as in vanilla.
-- Prefill pieces (Waterlogged forests, salt ponds) are placed at the prefill call, from
-- level.ocean_prefill_setpieces counts.
--
-- margin: tiles of water kept between the layout and any land.
--   Moon Quay 12: the camera sees 10 tiles (PLAYER_CAMERA_SEE_DISTANCE 40), so it can't be seen
--     from shore; its docks stay inside its own square (monkeyisland_docksafearea).
--   Pearl 10: the Celestial Scion arena floor reaches 8 tiles past the island
--     (wagpunk_arena_manager TILESPOTS), plus 2 tiles of sea.
--   Crab King 8: room for the fight.
-- sea: must sit in water connected to the open ocean.
-- keep: stay this many tiles away from the named pieces.
-- cross: try the crossing between land masses first.
-- Waterlogged forests stay Waterlogged1 (the vanilla prefill layout, 3 Great Tree Trunks each);
-- the smaller variants have fewer.

local ROOM_LAYOUTS = { "MonkeyIsland", "MonkeyIslandSmall", "HermitcrabIsland", "OceanWhirlBigPortal", "CrabKing" }

-- vanilla's count rule (Ocean_PlaceSetPieces): number, { count = n } or a function; nil means 1
local function eval_count(v)
    local raw = v
    if type(v) == "table" then raw = v.count end
    local n = G.FunctionOrValue(raw)
    if n == nil then n = 1 end
    return n
end

local function piece_list(map_side, counts)
    local list = {
        { key = "moonquay", room = true, name = map_side >= 425 and "MonkeyIsland" or "MonkeyIslandSmall", margin = 12, sea = true },
        { key = "pearl", room = true, name = "HermitcrabIsland", margin = 10 },
        { key = "crabking", room = true, name = "CrabKing", margin = 8, sea = true },
        { key = "whirlpool", room = true, name = "OceanWhirlBigPortal", margin = 5, sea = true, keep = { { "moonquay", "pearl" }, 30 }, lunar = true },
    }
    local forest = { key = "waterlogged", name = "Waterlogged1", margin = 5, cross = true, from = "Waterlogged1" }
    local function salt(name) return { key = "salt", name = name, margin = 5, cross = true, from = name } end
    -- small salt ponds alternate with forests so both get a share of the best bays
    local ponds, forests = {}, counts.Waterlogged1 or 0
    for _ = 1, counts.BrinePool1 or 0 do ponds[#ponds + 1] = salt("BrinePool1") end
    local big = {}
    for _ = 1, counts.BrinePool3 or 0 do big[#big + 1] = salt("BrinePool3") end
    for _ = 1, counts.BrinePool2 or 0 do big[#big + 1] = salt("BrinePool2") end
    while #ponds > 0 or forests > 0 do
        if #ponds > 0 then list[#list + 1] = table.remove(ponds, 1) end
        if forests > 0 then list[#list + 1] = forest; forests = forests - 1 end
    end
    for _, p in ipairs(big) do list[#list + 1] = p end
    return list
end

---------------------------------------------------------------------------
-- Planning
---------------------------------------------------------------------------

local function block(mask, w, h, x, y, S, g)
    for yy = math.max(0, y - g), math.min(h - 1, y + S - 1 + g) do
        for xx = math.max(0, x - g), math.min(w - 1, x + S - 1 + g) do
            mask[yy * w + xx] = true
        end
    end
end

-- avoid: tiles the first forest may not use (a retry after a seed with no room around it)
local function plan(m, obj_layout, pieces, avoid)
    local w, h = m.w, m.h
    local taken = {}  -- tiles no later piece may use (square + gap)
    local cores = {}  -- forest cores only, for the giant forest
    local placed, forests = {}, {}
    local sides = {}

    for _, p in ipairs(pieces) do
        local best = nil
        local name = p.name
        sides[name] = sides[name] or layout_side(obj_layout, name)
        local side = sides[name]
        -- SLACK for the scan, 1 for ReserveAndPlaceLayout writing one tile past its square
        local mg = p.margin + SLACK + 1
        local S = side + 2 * mg
        local forest = (p.key == "waterlogged")

        local giant = forest and GIANT_WATERLOG and #forests > 0
        local blocked = {}
        if p.keep then
            for _, q in ipairs(placed) do
                for _, k in ipairs(p.keep[1]) do
                    if q.key == k and not q.failed then block(blocked, w, h, q.x, q.y, q.S, p.keep[2]) end
                end
            end
        end
        -- forests joining the giant forest may overlap other forests' margins, not their cores
        local allowed = {}
        for i = 0, m.N - 1 do
            local t = taken[i]
            allowed[i] = m.void[i] and (not p.sea or m.outer[i]) and not blocked[i]
                and (t == nil or (giant and t == "forest"))
                and not (forest and #forests == 0 and avoid and avoid[i])
        end

        -- leftmost top-left x for the wrap-around rule above
        local left_min = EDGE + side + SLACK - mg
        local xall = { left_min, m.w }
        local c = nil
        if giant then
            -- next to any forest already placed: new core just past its buffer (see below)
            local bx, by, bm = nil, nil, -1
            for _, f in ipairs(forests) do
                local cx0, cy0 = f.x + f.margin, f.y + f.margin
                local fs = f.side
                local reach = SLACK + 2
                local xr = { math.max(left_min, cx0 - side - reach - mg), cx0 + fs + reach - mg }
                local yr = { cy0 - side - reach - mg, cy0 + fs + reach - mg }
                local x, y, mean = best_square(m, allowed, p.cross and m.cross or m.bay, S, xr, yr, { cores, mg, side })
                if x and mean > bm then bx, by, bm = x, y, mean end
            end
            if bx then c = { x = bx, y = by, mean = bm, how = "giant" } end
        end
        if not c and p.lunar and WHIRLPOOL_LUNAR and m.lunar_d then
            -- a square with a tile at most LUNAR_GAP tiles of water from Lunar Island's land;
            -- else the usual bay
            local near = {}
            for i = 0, m.N - 1 do
                near[i] = (m.lunar_d[i] or LUNAR_GAP + 2) <= LUNAR_GAP + 1
            end
            local x, y, mean = best_square(m, allowed, m.bay, S, xall, nil, nil, near)
            if x then
                local dmin = math.huge
                for yy = y, y + S - 1 do
                    for xx = x, x + S - 1 do dmin = math.min(dmin, m.lunar_d[yy * w + xx] or math.huge) end
                end
                c = { x = x, y = y, mean = mean, how = "lunar", gap = dmin - 1 }
            end
        end
        if not c and p.cross then
            local x, y, mean = best_square(m, allowed, m.cross, S, xall, nil, giant and { cores, mg, side } or nil)
            if x and mean >= CROSS_MIN then c = { x = x, y = y, mean = mean, how = "crossing" } end
        end
        if not c then
            local x, y, mean = best_square(m, allowed, m.bay, S, xall, nil, giant and { cores, mg, side } or nil)
            if x then c = { x = x, y = y, mean = mean, how = "bay" } end
        end
        -- giant beats lunar beats crossing beats bay: each search runs only while nothing was found
        if c then
            best = { key = p.key, name = name, from = p.from, room = p.room, x = c.x, y = c.y, S = S, gap = c.gap,
                side = side, margin = mg, mean = c.mean, how = c.how }
        end

        if best then
            placed[#placed + 1] = best
            local isforest = best.key == "waterlogged"
            local g = (best.how == "bay" or best.how == "lunar") and GAP or CROSS_GAP
            -- other pieces keep their distance from the whole square; forests may touch cores
            for yy = math.max(0, best.y - g), math.min(h - 1, best.y + best.S - 1 + g) do
                for xx = math.max(0, best.x - g), math.min(w - 1, best.x + best.S - 1 + g) do
                    local i = yy * w + xx
                    if not taken[i] then taken[i] = isforest and "forest" or true end
                end
            end
            if isforest then
                -- the core plus SLACK + 1 tiles: either forest may shift by SLACK, and
                -- ReserveAndPlaceLayout writes tiles one past the reserved square (position + column)
                local cx, cy = best.x + best.margin, best.y + best.margin
                for yy = cy - SLACK - 1, cy + best.side + SLACK do
                    for xx = cx - SLACK - 1, cx + best.side + SLACK do
                        if xx >= 0 and xx < w and yy >= 0 and yy < h then cores[yy * w + xx] = true end
                    end
                end
                forests[#forests + 1] = best
            end
        else
            placed[#placed + 1] = { key = p.key, from = p.from, room = p.room, failed = true, name = p.name }
        end
    end
    return placed
end

-- How a plan did: pieces that found no square, and forests that couldn't join the giant forest.
local function plan_cost(placed)
    local failed, loose, seed = 0, 0, nil
    for _, p in ipairs(placed) do
        if p.failed then
            failed = failed + 1
            -- a forest that found no square ends up apart too (vanilla places it)
            if p.key == "waterlogged" then loose = loose + 1 end
        elseif p.key == "waterlogged" then
            if seed == nil then seed = p elseif p.how ~= "giant" then loose = loose + 1 end
        end
    end
    return failed, loose, seed
end

-- The first forest takes the best bay, which may have no room around it: the next forest then
-- can't join and starts a second forest elsewhere. Plan again with the first forest kept out of
-- that square, a few times, and keep the plan that joins the most forests.
local REPLANS = 4
local function replan_forests(m, obj_layout, pieces, placed)
    local failed, loose, seed = plan_cost(placed)
    local avoid = {}
    for _ = 1, REPLANS do
        if loose == 0 or seed == nil then break end
        block(avoid, m.w, m.h, seed.x, seed.y, seed.S, 0)
        local again = plan(m, obj_layout, pieces, avoid)
        local f2, l2, s2 = plan_cost(again)
        if f2 <= failed and l2 < loose then
            placed, failed, loose = again, f2, l2
            log("replanned the forests: %d left apart", l2)
        end
        seed = s2
    end
    return placed
end

---------------------------------------------------------------------------
-- Placement through the original function
---------------------------------------------------------------------------

-- World proxy: only the square x0..x1, y0..y1 is free; ReserveTile calls are counted and the
-- reserved tiles recorded (the layout's footprint).
-- as_tile: for a room piece placed after the void became ocean; ocean tiles inside the square
-- read as this tile, so vanilla's tile check accepts coastal or swell water as well as rough.
local function square_world(ws, x0, y0, x1, y1, counter, as_tile)
    local function inside(x, y) return x >= x0 and x <= x1 and y >= y0 and y <= y1 end
    counter.tiles = counter.tiles or {}
    return G.setmetatable({}, { __index = function(_, k)
        if k == "IsTileReserved" then
            return function(_, x, y)
                return not inside(x, y) or ws:IsTileReserved(x, y)
            end
        elseif k == "GetTile" and as_tile ~= nil then
            return function(_, x, y)
                local t = ws:GetTile(x, y)
                if inside(x, y) and G.IsOceanTile(t) then return as_tile end
                return t
            end
        elseif k == "ReserveTile" then
            return function(_, x, y)
                counter.n = counter.n + 1
                counter.tiles[#counter.tiles + 1] = { x, y }
                if state then state.layout_tiles[y * 100000 + x] = state.late or true end
                return ws:ReserveTile(x, y)
            end
        end
        local v = ws[k]
        if type(v) == "function" then
            return function(_, ...) return v(ws, ...) end
        end
        return v
    end })
end

-- layouts placed with no land margin of their own: the chosen square already has one
local function zero_margin_layouts(obj_layout)
    return G.setmetatable({
        LayoutForDefinition = function(name, choices)
            local l = obj_layout.LayoutForDefinition(name, choices)
            if l then l.min_dist_from_land = 0 end
            return l
        end,
    }, { __index = obj_layout })
end

-- the free square for a planned piece: its core plus SLACK on every side
local function free_square(p)
    local x0, y0 = p.x + p.margin, p.y + p.margin
    return x0 - SLACK, y0 - SLACK, x0 + p.side - 1 + SLACK, y0 + p.side - 1 + SLACK
end

local function place_planned(ws, p, add_fn, obj_layout, populating_tile, as_tile, topology, mw, mh)
    local x0, y0, x1, y1 = free_square(p)
    local counter = { n = 0 }
    G.Ocean_SetWorldForOceanGen(square_world(ws, x0, y0, x1, y1, counter, as_tile))
    local ok, err = G.pcall(vanilla_place, { [p.name] = { count = 1 } }, add_fn, zero_margin_layouts(obj_layout),
        populating_tile, 0, topology, mw, mh)
    G.Ocean_SetWorldForOceanGen(ws)
    if ok and counter.n > 0 then
        p.footprint = counter.tiles
        log("%s at %d,%d (%s, score %.2f)", p.name, (x0 + x1) / 2, (y0 + y1) / 2, p.how, p.mean)
        return true
    end
    local nonvoid, reserved = 0, 0
    for yy = y0, y1 do
        for xx = x0, x1 do
            if ws:GetTile(xx, yy) ~= populating_tile then nonvoid = nonvoid + 1 end
            if ws:IsTileReserved(xx, yy) then reserved = reserved + 1 end
        end
    end
    log("%s: placing failed (%s; square has %d other tiles, %d reserved), left to vanilla",
        p.name, ok and "no position" or tostring(err), nonvoid, reserved)
    return false
end

-- Join forests that sit next to each other into one. Each forest's turf is a rounded blob
-- inside its square, so a ring of open water separates neighbours. Void tiles in a lens between
-- them become waterlog turf: distance to forest A plus distance to forest B at most the gap
-- between the two plus BRIDGE_WIDTH. Inside each forest's own (reserved) square that includes the
-- void and the coastal ring its layout draws around the turf; elsewhere reserved tiles are left alone.
local BRIDGE_WIDTH = 16
local function bridge_forests(ws, forests)
    local WL, IMP = G.WORLD_TILES.OCEAN_WATERLOG, G.WORLD_TILES.IMPASSABLE
    local function rect(f)  -- the core, plus slack and the one-tile placement shift
        return f.cx - SLACK - 2, f.cy - SLACK - 2, f.cx + f.side + SLACK + 1, f.cy + f.side + SLACK + 1
    end
    local function turf(f)
        local x0, y0, x1, y1 = rect(f)
        local t = {}
        for y = y0, y1 do
            for x = x0, x1 do
                if ws:GetTile(x, y) == WL then t[#t + 1] = { x, y } end
            end
        end
        return t
    end
    local function near_land(x, y)
        for yy = y - 3, y + 3 do
            for xx = x - 3, x + 3 do
                if G.IsLandTile(ws:GetTile(xx, yy)) then return true end
            end
        end
        return false
    end
    local function dist(list, x, y)
        local best = math.huge
        for _, p in ipairs(list) do
            local dx, dy = p[1] - x, p[2] - y
            local d = dx * dx + dy * dy
            if d < best then best = d end
        end
        return math.sqrt(best)
    end
    local total = 0
    for a = 1, #forests do
        for b = a + 1, #forests do
            local ax0, ay0, ax1, ay1 = rect(forests[a])
            local bx0, by0, bx1, by1 = rect(forests[b])
            local gx = math.max(0, math.max(ax0, bx0) - math.min(ax1, bx1))
            local gy = math.max(0, math.max(ay0, by0) - math.min(ay1, by1))
            if math.max(gx, gy) <= 6 then
                local ta, tb = turf(forests[a]), turf(forests[b])
                if #ta > 0 and #tb > 0 then
                    local x0, y0 = math.min(ax0, bx0), math.min(ay0, by0)
                    local x1, y1 = math.max(ax1, bx1), math.max(ay1, by1)
                    local cand, gap = {}, math.huge
                    for y = y0, y1 do
                        for x = x0, x1 do
                            local own = (x >= ax0 and x <= ax1 and y >= ay0 and y <= ay1)
                                or (x >= bx0 and x <= bx1 and y >= by0 and y <= by1)
                            local t = ws:GetTile(x, y)
                            -- the forest layouts ring their turf with coastal tiles of their own
                            if ((t == IMP and (own or (not ws:IsTileReserved(x, y) and not near_land(x, y))))
                                or (own and t ~= WL and G.IsOceanTile(t))) then
                                local s = dist(ta, x, y) + dist(tb, x, y)
                                cand[#cand + 1] = { x, y, s }
                                if s < gap then gap = s end
                            end
                        end
                    end
                    for _, c in ipairs(cand) do
                        if c[3] <= gap + BRIDGE_WIDTH then
                            ws:SetTile(c[1], c[2], WL)
                            ws:ReserveTile(c[1], c[2])
                            total = total + 1
                        end
                    end
                end
            end
        end
    end
    if total > 0 then log("joined the Waterlogged forests with %d tiles of waterlog turf", total) end
end

local function new_state()
    -- layout_tiles: every tile a set piece reserved (vanilla's and this mod's), so the ocean
    -- extras can tell them from random props' reservations. The value is 2 (state.late) for a
    -- piece placed after the void became ocean, else true.
    return { counts = {}, used = {}, rooms = {}, placed = {}, turf = {}, forests = {}, layout_tiles = {} }
end

-- what vanilla still places by itself in the prefill call: counts read once, minus what this
-- mod placed (also after an error part-way through)
local function prefill_rest(set_pieces)
    local rest = {}
    for k, v in pairs(set_pieces) do
        local n = state.counts[k]
        if n == nil then
            rest[k] = v
        elseif n - (state.used[k] or 0) > 0 then
            rest[k] = { count = n - (state.used[k] or 0) }
        end
    end
    return rest
end

local function prefill(set_pieces, add_fn, obj_layout, topology, mw, mh)
    local ws = G.WorldSim
    for k, v in pairs(set_pieces) do state.counts[k] = eval_count(v) end
    local m = analyse(ws)
    local pieces = piece_list(mw, state.counts)
    local placed = plan(m, obj_layout, pieces)
    if GIANT_WATERLOG then placed = replan_forests(m, obj_layout, pieces, placed) end
    for _, p in ipairs(placed) do
        if p.how == "lunar" then log("%s: %d tiles of water to Lunar Island", p.name, p.gap) end
    end

    for _, p in ipairs(placed) do
        if p.failed then
            log("%s: no square fits, left to vanilla", p.name)
        elseif p.room then
            -- placed later, from its room, if the room lists it. Not reserved in WorldSim (it has no
            -- way to undo a reservation, and an absent piece's square must stay usable); the prefill
            -- remainder call below is kept out of it through a proxy instead.
            state.rooms[p.key] = p
        elseif place_planned(ws, p, add_fn, obj_layout, G.WORLD_TILES.IMPASSABLE, nil, topology, mw, mh) then
            state.used[p.from] = (state.used[p.from] or 0) + 1
            if p.key == "waterlogged" then
                local x0, y0 = p.x + p.margin, p.y + p.margin
                state.forests[#state.forests + 1] = { cx = x0, cy = y0, side = p.side }
            end
            state.placed[#state.placed + 1] = p
        end
    end

    if GIANT_WATERLOG and #state.forests > 1 then bridge_forests(ws, state.forests) end

    -- remember the waterlog and brine turf: the ocean conversion's ground fill writes coastal
    -- tiles over any non-land tile on an 8-tile lattice up to 25 tiles from shore
    local WL, BP = G.WORLD_TILES.OCEAN_WATERLOG, G.WORLD_TILES.OCEAN_BRINEPOOL
    local saved = {}
    local seen = {}
    local w = ws:GetWorldSize()
    for _, p in ipairs(state.placed) do
        local x0, y0, x1, y1 = free_square(p)
        local pad = p.key == "waterlogged" and BRIDGE_WIDTH or 1
        for yy = y0 - pad, y1 + pad do
            for xx = x0 - pad, x1 + pad do
                local i = yy * w + xx
                if not seen[i] then
                    seen[i] = true
                    local t = ws:GetTile(xx, yy)
                    if t == WL or t == BP then saved[#saved + 1] = { xx, yy, t } end
                end
            end
        end
    end
    state.turf = saved
end

-- Entity list lengths, to tell later additions apart.
local function entity_marks(entities)
    local marks = {}
    for prefab, list in pairs(entities) do marks[prefab] = #list end
    return marks
end

-- Remove ocean clutter that the room passes dropped on a room piece after it was placed (kelp,
-- driftwood, sea stacks...): their random spawns skip reservations. Only entities added after
-- the piece, standing on a tile its layout reserved, go; vanilla set pieces can't use reserved
-- tiles, so nothing of theirs is touched. In vanilla these pieces sit on rough ocean, which
-- those passes mostly skip.
local function clear_square(entities, marks, p, w, h)
    if not p.footprint then return 0 end
    -- the reserved square, and the tiles the layout actually wrote: ReserveAndPlaceLayout writes
    -- at position + column, one row and column past the square PlaceOceanLayout reserves
    local own = {}
    for _, t in ipairs(p.footprint) do
        for dy = 0, 1 do
            for dx = 0, 1 do own[(t[2] + dy) * w + t[1] + dx] = true end
        end
    end
    local removed = 0
    for prefab, list in pairs(entities) do
        for i = #list, (marks[prefab] or 0) + 1, -1 do
            local e = list[i]
            if e.x and e.z then
                local tx = math.floor(e.x / 4 + w / 2 + 0.5)
                local ty = math.floor(e.z / 4 + h / 2 + 0.5)
                if own[ty * w + tx] then
                    table.remove(list, i)
                    removed = removed + 1
                end
            end
        end
    end
    return removed
end

-- room scan: each room's count for the room layouts read once, a copy of the room list with
-- those counts as numbers and one of each planned piece taken out, and the pieces to place
local function scan_rooms(ocean_contents)
    -- each room's count for the room layouts, read once
    local found = {}  -- layout name -> { n = count, tile = room's ocean tile }
    local copy = {}
    for i, room in ipairs(ocean_contents) do
        local csl = room.data and room.data.contents and room.data.contents.countstaticlayouts
        local touched = false
        if csl then
            for _, name in ipairs(ROOM_LAYOUTS) do
                if csl[name] ~= nil and found[name] == nil then
                    found[name] = { n = eval_count(csl[name]), tile = room.data.value, room = i }
                    touched = true
                end
            end
        end
        copy[i] = room
        if touched then
            local newcsl = {}
            for k, v in pairs(csl) do newcsl[k] = v end
            for _, name in ipairs(ROOM_LAYOUTS) do
                if found[name] and found[name].room == i then newcsl[name] = found[name].n end
            end
            local contents = {}
            for k, v in pairs(room.data.contents) do contents[k] = v end
            contents.countstaticlayouts = newcsl
            local data = {}
            for k, v in pairs(room.data) do data[k] = v end
            data.contents = contents
            copy[i] = { data = data }
        end
    end

    -- take one of each planned piece out of its room
    local take = {}
    for _, p in pairs(state.rooms) do
        local f = found[p.name]
        if f and f.n >= 1 then
            take[#take + 1] = { p = p, tile = f.tile }
            -- only the copied room that owns the name is changed; the originals stay as they are
            local csl = copy[f.room].data.contents.countstaticlayouts
            csl[p.name] = (f.n > 1) and (f.n - 1) or nil
        end
    end

    return copy, take
end

local function place_room_piece(t, entitiesOut, width, height, min_dist, topology)
    local ws = G.WorldSim
    local obj_layout = G.require("map/object_layout")
    local add_fn = {
        fn = function(prefab, points_x, points_y, idx, out, w, h, prefab_list, prefab_data, rand_offset)
            G.PopulateWorld_AddEntity(prefab, points_x[idx], points_y[idx], t.tile, out, w, h, prefab_list, prefab_data, rand_offset)
        end,
        args = { entitiesOut = entitiesOut, width = width, height = height, rand_offset = true, debug_prefab_list = {} },
    }
    local ok, placed = G.pcall(place_planned, ws, t.p, add_fn, obj_layout, t.tile, t.tile, topology, width, height)
    G.Ocean_SetWorldForOceanGen(ws)
    if not ok then log("error placing %s: %s", t.p.name, tostring(placed)) end
    if ok and placed then return true end
    -- vanilla's own placement, on ocean no room has populated yet
    place_recorded(nil, { [t.p.name] = { count = 1 } }, add_fn, obj_layout, t.tile, min_dist, topology, width, height)
    return false
end

---------------------------------------------------------------------------
-- Shallows around Moon Quay and Pearl's island (option island_shallows)
--
-- The game shades the ocean in Ocean_ConvertImpassibleToWater: it writes coastal tiles around
-- every land tile (do_squarefill up to shallowRadius, do_groundfill on a lattice further out),
-- turns the rest of the void into swell or deep water by noise, blurs the whole map
-- (GenerateBlendedMap) and cuts the blurred level in two places: coastal, swell, deep.
-- The islands go in after that, so the water around them ignores them, and each brings only
-- the water its layout draws (Moon Quay a coastal disc 27 tiles wide, in whatever was there).
--
-- This replays the blend with the islands in it. `pre` is the water around each island's
-- square just before the game's blur (the noise and the mainland's fill), read when the
-- conversion fetches data.ellevels for that blur; `post` is the water it ended with. Once the
-- islands are placed: put `pre` back around them, write the coastal fill their land would have
-- started, blur with the game's own function, put the tiles back, and cut the new level the
-- way the game does. A tile only ever gets shallower than the conversion left it, and the
-- water the islands' layouts drew is redone by the same rule. Set pieces placed after the
-- conversion (Crab King, the Whirlpool) keep their water. It runs before the ocean rooms, so
-- they populate the water as it ends up, and it draws no random numbers.
---------------------------------------------------------------------------

local ISLANDS = { moonquay = true, pearl = true }

local function snapshot(wins, pad, into)
    local ws = G.WorldSim
    local w, h = ws:GetWorldSize()
    for _, r in ipairs(wins) do
        for y = math.max(0, r[2] - pad), math.min(h - 1, r[4] + pad) do
            for x = math.max(0, r[1] - pad), math.min(w - 1, r[3] + pad) do
                local i = y * w + x
                if into[i] == nil then into[i] = ws:GetTile(x, y) end
            end
        end
    end
end

-- Before the conversion: note the planned islands' squares and return a stand-in for the
-- conversion's config that takes the `pre` snapshot. nil when there is nothing to shade.
local function watch_blend(data)
    if data.ellevels == nil or data.shallowRadius == nil then return nil end
    local wins = {}
    for key in pairs(ISLANDS) do
        local p = state.rooms[key]
        if p then wins[#wins + 1] = { free_square(p) } end
    end
    if #wins == 0 then return nil end
    -- the conversion's numbers, with ocean_gen.lua's defaults
    local offset, depth, kernel = data.fillOffset or 4, data.fillDepth or 5, data.kernelSize or 15
    local d = {
        data = data, wins = wins, pre = {}, post = {},
        radius = data.shallowRadius, offset = offset, depth = depth,
        kernel = kernel, sigma = data.sigma or 2.0,
        shallow = data.final_level_shallow or 0.7, medium = data.final_level_medium or 0.004,
    }
    -- how far an island's land changes the water: its fill, then the blur. The tiles read and
    -- put back reach one blur further, so every changed tile's blur sees the same water.
    local blur = math.ceil(kernel / 2)
    d.near = math.max(d.radius, 1 + offset * (depth - 1)) + blur
    d.far = d.near + blur
    state.depth = d
    return G.setmetatable({}, { __index = function(_, k)
        if k == "ellevels" and not d.read then
            d.read = true
            local ok, err = G.pcall(snapshot, wins, d.far, d.pre)
            if not ok then log("error reading the water before the blend: %s", tostring(err)) end
        end
        return data[k]
    end })
end

local function shade_islands(pieces, freed)
    local d = state.depth
    state.depth = nil
    if d == nil then return end
    local ws, WT = G.WorldSim, G.WORLD_TILES
    local w, h = ws:GetWorldSize()
    local COASTAL, SWELL = WT.OCEAN_COASTAL, WT.OCEAN_SWELL
    local pre, post = d.pre, d.post

    -- the islands that went into their planned squares, and the tiles their layouts drew
    -- (ReserveAndPlaceLayout writes one row and column past the square it reserves)
    local wins, own = {}, {}
    for _, p in ipairs(pieces) do
        if ISLANDS[p.key] and p.footprint then
            wins[#wins + 1] = { free_square(p) }
            for _, t in ipairs(p.footprint) do
                for dy = 0, 1 do
                    for dx = 0, 1 do own[(t[2] + dy) * w + t[1] + dx] = true end
                end
            end
        end
    end
    if #wins == 0 then return end

    -- the tiles as they are now, around those islands
    local cur, land, cells, sources = {}, {}, {}, {}
    snapshot(wins, d.far, cur)
    for i, t in pairs(cur) do
        if pre[i] == nil or pre[i] == WT.IMPASSABLE or post[i] == nil then
            -- the conversion no longer reads its config where this expects it to
            log("island shallows: no water read before the game's blend, skipped")
            return
        end
        cells[#cells + 1] = i
        land[i] = G.IsLandTile(t)
        -- (an island the game placed for itself after a failed plan starts no shallows here: it would get a part of a ring)
        if land[i] and own[i] and not G.IsLandTile(pre[i]) then sources[#sources + 1] = i end
    end

    -- the coastal tiles the islands' land would have started (ocean_gen.lua: squareFill and
    -- fillGroundType write on every tile that isn't land)
    local fill = {}
    local r, off = d.radius, d.offset
    local function ground(x, y, depth)
        if depth <= 0 or x < 0 or x >= w or y < 0 or y >= h then return end
        local i = y * w + x
        if land[i] or cur[i] == nil then return end
        fill[i] = true
        depth = depth - 1
        ground(x + off, y, depth); ground(x - off, y, depth)
        ground(x, y + off, depth); ground(x, y - off, depth)
    end
    for _, s in ipairs(sources) do
        local x, y = s % w, math.floor(s / w)
        -- do_squarefill: only from land with a tile that isn't land r tiles away
        local open = false
        for k = -r, r do
            if not (land[(y + k) * w + x - r] and land[(y + k) * w + x + r]
                and land[(y - r) * w + x + k] and land[(y + r) * w + x + k]) then
                open = true
                break
            end
        end
        if open then
            for yy = math.max(0, y - r), math.min(h - 1, y + r) do
                for xx = math.max(0, x - r), math.min(w - 1, x + r) do
                    local i = yy * w + xx
                    if cur[i] ~= nil and not land[i] then fill[i] = true end
                end
            end
        end
        ground(x + 1, y, d.depth); ground(x - 1, y, d.depth)
        ground(x, y + 1, d.depth); ground(x, y - 1, d.depth)
    end

    -- the water as it was before the game's blur, plus that fill; blur; put the tiles back
    local wrote = {}
    local ok, el = G.pcall(function()
        for _, i in ipairs(cells) do
            if not land[i] then
                local t = fill[i] and COASTAL or pre[i]
                if t ~= cur[i] then
                    wrote[#wrote + 1] = i
                    ws:SetTile(i % w, math.floor(i / w), t)
                end
            end
        end
        return (ws:GenerateBlendedMap(d.kernel, d.sigma, d.data.ellevels, 1.0))
    end)
    -- each on its own: one write that fails must not leave the rest in the water used for the blur
    local stuck = 0
    for _, i in ipairs(wrote) do
        if not G.pcall(ws.SetTile, ws, i % w, math.floor(i / w), cur[i]) then stuck = stuck + 1 end
    end
    if stuck > 0 then log("island shallows: %d tiles could not be put back after the blend", stuck) end
    if not ok then G.error(el) end

    -- cut the level as do_blend does. Outside the islands' own squares only where it comes
    -- out shallower than the conversion left it.
    local rank = { [WT.OCEAN_ROUGH] = 1, [WT.OCEAN_HAZARDOUS] = 1, [SWELL] = 2, [COASTAL] = 3 }
    local lt = state.layout_tiles
    local shallower, redrawn, seen = 0, 0, {}
    -- not the EDGE tiles along the map's border: do_void_outline draws the void there after the
    -- blend, with two tiles of rough water along it
    for _, win in ipairs(wins) do
        for y = math.max(EDGE + 1, win[2] - d.near), math.min(h - EDGE - 1, win[4] + d.near) do
            for x = math.max(EDGE + 1, win[1] - d.near), math.min(w - EDGE - 1, win[3] + d.near) do
                local i = y * w + x
                local c, base = cur[i], post[i]
                if not seen[i] and rank[c] and rank[base] and (c == base or own[i]) then
                    seen[i] = true
                    local k = y * 100000 + x
                    -- another piece placed after the conversion: its drawn water stays
                    -- (but not the part of Crab King's square that is plain water again)
                    local other = not own[i] and not freed[i] and (lt[k] == 2 or lt[k - 1] == 2
                        or lt[k - 100000] == 2 or lt[k - 100001] == 2)
                    if not other then
                        local lvl = el[i]
                        local want = (lvl > d.shallow and COASTAL) or (lvl > d.medium and SWELL) or base
                        if rank[want] < rank[base] then want = base end
                        if want ~= c then
                            ws:SetTile(x, y, want)
                            if c == base then shallower = shallower + 1 else redrawn = redrawn + 1 end
                        end
                    end
                end
            end
        end
    end
    log("island shallows: %d tiles made shallower around %d islands, %d tiles of their own water redrawn",
        shallower, #wins, redrawn)
end

---------------------------------------------------------------------------
-- Ocean extras: with the big pieces moved next to land, the open ocean is emptier. Fill the
-- emptiest stretches with vanilla ocean pieces: sunken treasure (ocean monuments), wrecks
-- (abandoned boats), salt ponds and barnacle patches (Klei's waterplant layouts, which ship with
-- the game but no vanilla room uses).
---------------------------------------------------------------------------

local EXTRA_POOL = {  -- layout, weight
    { "OceanMonument", 3 },
    { "AbandonedBoat1", 2 }, { "AbandonedBoat2", 2 },
    { "BrinePool1", 2 }, { "BrinePool3", 1 },
    { "GWGT_Waterplant1", 2 }, { "GWGT_Waterplant2", 2 },
}
local EXTRA_CLEAR = 18      -- tiles from land, landmarks and the map's border void
local EXTRA_SPACING = 36    -- tiles between two extras
local EXTRA_MAX = 14
-- small Waterlogged forests out in the open sea, apart from the giant one (vanilla's smaller
-- variants: Waterlogged3 20 tiles with 2 Great Tree trunks, Waterlogged4 15 with 2 and no
-- Knobbly trees, Waterlogged2 25 with 3)
local MINOR_POOL = { { "Waterlogged3", 2 }, { "Waterlogged4", 1 }, { "Waterlogged2", 1 } }
-- the random props vanilla's ocean rooms scatter (distributeprefabs in map/rooms/forest/
-- terrain_ocean.lua): the only entities an extra's square is cleared of. Anything else there
-- (another mod's markers, say) stays.
local RANDOM_PROPS = {
    bullkelp_plant = true, driftwood_log = true, messagebottle = true, seastack = true,
    boat_otterden = true, seastack_spawner_rough = true, seastack_spawner_swell = true,
    waterplant_spawner_rough = true, oceanfish_shoalspawner = true, wobster_den_spawner_shore = true,
}
-- big things that make a stretch of ocean not empty (scattered kelp and barnacles don't)
local LANDMARKS = {
    "monkeyqueen", "hermithouse_construction1", "crabking_spawner", "oceanwhirlbigportal",
    "watertree_pillar", "saltstack", "sunkenchest", "boat",
}

do
    local layouts = G.require("map/layouts").Layouts
    local StaticLayout = G.require("map/static_layout")
    layouts.GWGT_Waterplant1 = layouts.GWGT_Waterplant1 or StaticLayout.Get("map/static_layouts/waterplant1")
    layouts.GWGT_Waterplant2 = layouts.GWGT_Waterplant2 or StaticLayout.Get("map/static_layouts/waterplant2")
end


local function pick(pool)
    local total = 0
    for _, e in ipairs(pool) do total = total + e[2] end
    local r = math.random() * total
    for _, e in ipairs(pool) do
        r = r - e[2]
        if r <= 0 then return e[1] end
    end
    return pool[1][1]
end

-- An extra lands in water that's already there, after vanilla's ocean blend has run. Its layout
-- paints its own water (a wreck's square is swell, a forest's ring is coastal), which shows as
-- a square patch. Put the plain water back as it was, then shade the water around the forest's
-- or pond's turf the way vanilla's blend does around the prefill ones (measured in test worlds:
-- coastal 1 tile out, swell to about 4, then whatever was there).
-- Shallows by distance from the turf (coastal up to COASTAL_TO, swell up to SWELL_TO), the
-- distance shifted by smooth noise (+-NOISE, varying over NOISE_CELL tiles) so the edge wanders
-- like vanilla's blend instead of tracing the turf
local COASTAL_TO, SWELL_TO, NOISE, NOISE_CELL = 2, 3.5, 1.5, 4
-- value noise: corners every NOISE_CELL tiles, bilinear in between. Corner values come from
-- a hash of the map cell, not math.random, so the shading leaves worldgen's random stream
-- (and everything placed after it) as it was.
local function noise_corner(i, j)
    local v = math.sin(i * 12.9898 + j * 78.233) * 43758.5453
    return ((v - math.floor(v)) * 2 - 1) * NOISE
end
local function noise(x, y)
    local fx, fy = x / NOISE_CELL, y / NOISE_CELL
    local i, j = math.floor(fx), math.floor(fy)
    local u, v = fx - i, fy - j
    local a = noise_corner(i, j) * (1 - u) + noise_corner(i + 1, j) * u
    local b = noise_corner(i, j + 1) * (1 - u) + noise_corner(i + 1, j + 1) * u
    return a * (1 - v) + b * v
end

local function blend_extra(ws, w, h, x0, y0, x1, y1, before)
    local WT = G.WORLD_TILES
    local rank = { [WT.OCEAN_ROUGH] = 1, [WT.OCEAN_SWELL] = 2, [WT.OCEAN_COASTAL] = 3, [WT.OCEAN_COASTAL_SHORE] = 4 }
    local src = {}
    for y = y0, y1 do
        for x = x0, x1 do
            local t, was = ws:GetTile(x, y), before[y * w + x]
            if rank[t] and was ~= nil and was ~= t then ws:SetTile(x, y, was) end
            if t == WT.OCEAN_WATERLOG or t == WT.OCEAN_BRINEPOOL then src[#src + 1] = { x, y } end
        end
    end
    if #src == 0 then return end
    local B = math.ceil(SWELL_TO + NOISE)
    for y = math.max(0, y0 - B), math.min(h - 1, y1 + B) do
        for x = math.max(0, x0 - B), math.min(w - 1, x1 + B) do
            local t = ws:GetTile(x, y)
            if rank[t] then
                local d = math.huge
                for _, c in ipairs(src) do
                    local dd = math.max(math.abs(x - c[1]), math.abs(y - c[2]))
                    if dd < d then d = dd end
                end
                d = d + noise(x, y)
                local want = (d <= COASTAL_TO and WT.OCEAN_COASTAL) or (d <= SWELL_TO and WT.OCEAN_SWELL) or nil
                -- only ever shallower than what's there
                if want and rank[want] > rank[t] then ws:SetTile(x, y, want) end
            end
        end
    end
end

-- Crab King's pool (option island_shallows). His layout paints a patch of swell ten tiles wide
-- with straight sides. The game puts him out in the swell, where that doesn't show; next to
-- land he sits in coastal water and the patch reads as a stamp. Keep the middle and let the
-- edge wander like the game's own water lines: within POOL_R tiles of him (shifted by the
-- noise) coastal water turns to swell, past that the painted water goes back to what was there.
-- A pool left alone in coastal water with deeper water close by gets a channel to it, so it is
-- an arm of the deep and not a pond: from him to the nearest swell or rough tile within
-- POOL_JOIN tiles, CHANNEL tiles to each side (shifted by the noise), never within two tiles of land.
-- The fight only asks whether a point is ocean (prefabs/crabking.lua), never which water.
-- `before`: the tiles of his square before the layout went in. Returns the tiles of the square
-- that are plain water again, for the island shallows to shade like any other.
local POOL_R, POOL_JOIN, CHANNEL = 5, 14, 2.5
local function soften_pool(p, before, entitiesOut)
    local ws, WT = G.WorldSim, G.WORLD_TILES
    local w, h = ws:GetWorldSize()
    local x0, y0, x1, y1 = free_square(p)
    local cx, cy  -- his spawner, the middle of the layout, in tiles
    for _, e in ipairs(entitiesOut.crabking_spawner or {}) do
        local ex, ey = e.x / 4 + w / 2, e.z / 4 + h / 2
        if ex >= x0 and ex <= x1 + 1 and ey >= y0 and ey <= y1 + 1 then cx, cy = ex, ey end
    end
    local freed = {}
    if cx == nil then return freed end
    local water = { [WT.OCEAN_ROUGH] = true, [WT.OCEAN_SWELL] = true, [WT.OCEAN_COASTAL] = true,
        [WT.OCEAN_HAZARDOUS] = true }
    local lt, reach = state.layout_tiles, math.ceil(POOL_R + NOISE)
    local back, grown, dug = 0, 0, 0
    local function in_pool(x, y)
        local dx, dy = x - cx, y - cy
        return math.sqrt(dx * dx + dy * dy) + noise(x, y) <= POOL_R
    end
    -- not on a tile another set piece holds (a layout writes one row and column past the
    -- tiles it reserves); his own square is his
    local function free(x, y)
        local k = y * 100000 + x
        return before[y * w + x] ~= nil or not (lt[k] or lt[k - 1] or lt[k - 100000] or lt[k - 100001])
    end
    for y = math.max(EDGE + 1, math.floor(cy) - reach), math.min(h - EDGE - 1, math.ceil(cy) + reach) do
        for x = math.max(EDGE + 1, math.floor(cx) - reach), math.min(w - EDGE - 1, math.ceil(cx) + reach) do
            local i, t = y * w + x, ws:GetTile(x, y)
            local was = before[i]
            if not in_pool(x, y) then
                if was ~= nil then freed[i] = true end
                if was ~= nil and was ~= t and water[was] and water[t] then
                    ws:SetTile(x, y, was)
                    back = back + 1
                end
            elseif t == WT.OCEAN_COASTAL and free(x, y) then
                ws:SetTile(x, y, WT.OCEAN_SWELL)
                grown = grown + 1
            end
        end
    end

    -- the nearest deeper water outside the pool that a channel can reach, and the channel to it
    local ya, yb = math.max(EDGE + 1, math.floor(cy) - POOL_JOIN), math.min(h - EDGE - 1, math.ceil(cy) + POOL_JOIN)
    local xa, xb = math.max(EDGE + 1, math.floor(cx) - POOL_JOIN), math.min(w - EDGE - 1, math.ceil(cx) + POOL_JOIN)
    local deep = { [WT.OCEAN_SWELL] = true, [WT.OCEAN_ROUGH] = true }
    local can = {}  -- per tile: may the channel turn it (not another piece's, not within two tiles of land)
    local function can_dig(x, y)
        local i = y * w + x
        if can[i] == nil then
            can[i] = free(x, y)
            for yy = y - 2, y + 2 do
                for xx = x - 2, x + 2 do
                    if can[i] and G.IsLandTile(ws:GetTile(xx, yy)) then can[i] = false end
                end
            end
        end
        return can[i]
    end
    local targets = {}
    for y = ya, yb do
        for x = xa, xb do
            local dd = math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2)
            if dd <= POOL_JOIN and deep[ws:GetTile(x, y)] and not in_pool(x, y) then
                targets[#targets + 1] = { dd, x, y }
            end
        end
    end
    table.sort(targets, function(a, b)
        if a[1] ~= b[1] then return a[1] < b[1] end
        return a[3] * w + a[2] < b[3] * w + b[2]
    end)
    -- a way is open when every tile under the line to the target is deeper water already or
    -- coastal water the channel may turn (those lie within a tile of the line, so it turns them)
    local function open_way(t)
        local n = math.ceil(t[1] * 2)
        for k = 0, n do
            local x = math.floor(cx + (t[2] - cx) * k / n + 0.5)
            local y = math.floor(cy + (t[3] - cy) * k / n + 0.5)
            local tile = ws:GetTile(x, y)
            if not (deep[tile] or (tile == WT.OCEAN_COASTAL and can_dig(x, y))) then return false end
        end
        return true
    end
    local to
    for _, t in ipairs(targets) do
        if open_way(t) then to = t; break end
    end
    if to then
        local vx, vy = to[2] - cx, to[3] - cy
        for y = ya, yb do
            for x = xa, xb do
                if ws:GetTile(x, y) == WT.OCEAN_COASTAL then
                    -- distance to the line from him to that tile
                    local u = math.max(0, math.min(1, ((x - cx) * vx + (y - cy) * vy) / (to[1] * to[1])))
                    local dd = math.sqrt((x - cx - u * vx) ^ 2 + (y - cy - u * vy) ^ 2)
                    if dd + noise(x, y) <= CHANNEL and can_dig(x, y) then
                        ws:SetTile(x, y, WT.OCEAN_SWELL)
                        dug = dug + 1
                    end
                end
            end
        end
    elseif #targets > 0 then
        log("crab king's pool: deeper water near, but no open way to it")
    end
    log("crab king's pool: %d tiles of its edge put back, %d coastal tiles turned to swell, %d more in a channel to deeper water",
        back, grown, dug)
    return freed
end

local function place_extras(entitiesOut, width, height, topology)
    local ws = G.WorldSim
    local WT = G.WORLD_TILES
    local w, h = ws:GetWorldSize()
    local sources = {}
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            -- land and the void ring at the map's border: extras go in the middle of the open
            -- sea, not out by the edge (which is what made vanilla's corners hard to reach)
            -- also the ship graveyard and the forests' and ponds' turf, which an extra must not
            -- repaint, and every tile a set piece reserved
            local t = ws:GetTile(x, y)
            if not G.IsOceanTile(t) or t == WT.OCEAN_HAZARDOUS or t == WT.OCEAN_WATERLOG
                or t == WT.OCEAN_BRINEPOOL or state.layout_tiles[y * 100000 + x] then
                sources[#sources + 1] = y * w + x
            end
        end
    end
    for _, prefab in ipairs(LANDMARKS) do
        for _, e in ipairs(entitiesOut[prefab] or {}) do
            if e.x and e.z then
                local tx = math.floor(e.x / 4 + w / 2 + 0.5)
                local ty = math.floor(e.z / 4 + h / 2 + 0.5)
                if tx >= 0 and tx < w and ty >= 0 and ty < h then sources[#sources + 1] = ty * w + tx end
            end
        end
    end
    local d = distance_map(w, h, sources)

    local obj_layout = G.require("map/object_layout")
    local zl = zero_margin_layouts(obj_layout)
    -- inside the border: vanilla's scan keeps 16 tiles off it, and wraps in x, so the left
    -- side needs a layout's width more (see SLACK)
    local edge, edge_left = EDGE + 10, EDGE + 28
    -- what goes out, biggest first, so a chest or a wreck never takes the room a bigger piece
    -- needed: the small forests, then EXTRA_MAX pool picks by layout size
    local queue = {}
    for _ = 1, MINOR_WATERLOG do queue[#queue + 1] = { name = pick(MINOR_POOL), minor = true } end
    for _ = 1, EXTRA_MAX do queue[#queue + 1] = { name = pick(EXTRA_POOL), minor = false } end
    for _, q in ipairs(queue) do q.side = layout_side(obj_layout, q.name) end
    table.sort(queue, function(a, b)
        if a.minor ~= b.minor then return a.minor end
        return a.side > b.side
    end)
    local nminor, minor_placed = MINOR_WATERLOG, 0
    local ocean = {}
    for y = edge, h - 1 - edge do
        for x = edge_left, w - 1 - edge do ocean[y * w + x] = G.IsOceanTile(ws:GetTile(x, y)) end
    end
    -- chessboard distance to the small forests placed so far: each next one takes the empty
    -- spot farthest from them, so they scatter over the map instead of sharing one stretch
    local md = nil
    local placed, noroom = 0, 0
    local MAX_TRIES = 5
    -- every pass places the head piece, drops it, or counts a try (dropped at MAX_TRIES)
    while #queue > 0 do
        local q = queue[1]
        local spread = q.minor and md ~= nil
        local side, half = q.side, math.floor(q.side / 2)
        -- centers vanilla's scan reaches (findLayoutPositions: starts x in [EDGE, w - EDGE -
        -- side - 1], same for y). The layout may start anywhere in center - half +- SLACK.
        -- y advances one row at a time, so one of those starts inside the range is enough. x
        -- jumps on failures: on the right every start stays inside the range; on the left the
        -- scan wraps, and a jump across the wrap lands at most side past EDGE, so the rightmost
        -- start must reach EDGE + side. A center the scan still misses is retried elsewhere.
        local xmin = math.max(edge_left, EDGE + side + half - SLACK)
        local xmax = math.min(w - 1 - edge, w - EDGE - side - 1 + half - SLACK)
        local ymin = math.max(edge, EDGE + half - SLACK)
        local ymax = math.min(h - 1 - edge, h - EDGE - side - 1 + half + SLACK)
        q.rejected = q.rejected or {}
        -- the emptiest tile left (for a small forest after the first: the farthest from the
        -- others among the empty ones)
        local best, bi, bs = -1, nil, -1
        for y = ymin, ymax do
            for x = xmin, xmax do
                local i = y * w + x
                local v = d[i] or 0
                if v >= EXTRA_CLEAR and ocean[i] and not q.rejected[i] then
                    local s = spread and md[i] or v
                    if s > bs or (s == bs and v > best) then bs, best, bi = s, v, i end
                end
            end
        end
        if bi == nil then
            -- no room for this piece; smaller ones may still fit
            noroom = noroom + 1
            log("%s: no empty ocean left for it", q.name)
            table.remove(queue, 1)
        else
            local cx, cy = bi % w, math.floor(bi / w)
            local name = q.name
            local x0, y0 = cx - half, cy - half
            local p = { x = x0 - SLACK - 1, y = y0 - SLACK - 1, margin = SLACK + 1, side = side, name = name, how = "open ocean", mean = best }
            local fx0, fy0, fx1, fy1 = free_square(p)
            local tile = ws:GetTile(cx, cy)
            local add_fn = {
                fn = function(prefab, points_x, points_y, idx, out, ww, hh, prefab_list, prefab_data, rand_offset)
                    G.PopulateWorld_AddEntity(prefab, points_x[idx], points_y[idx], tile, out, ww, hh, prefab_list, prefab_data, rand_offset)
                end,
                args = { entitiesOut = entitiesOut, width = width, height = height, rand_offset = true, debug_prefab_list = {} },
            }
            local counter = { n = 0 }
            local inner = square_world(ws, fx0, fy0, fx1, fy1, counter, tile)
            -- inside the square only random props' reservations are ignored; a set piece's tile
            -- (or the one past it that its layout writes) still blocks
            local function layout_tile(x, y)
                local lt = state.layout_tiles
                return lt[y * 100000 + x] or lt[y * 100000 + x - 1] or lt[(y - 1) * 100000 + x]
                    or lt[(y - 1) * 100000 + x - 1]
            end
            local world = G.setmetatable({}, { __index = function(_, k)
                if k == "IsTileReserved" then
                    return function(_, x, y)
                        return x < fx0 or x > fx1 or y < fy0 or y > fy1 or layout_tile(x, y) or false
                    end
                end
                return inner[k]
            end })
            local marks = entity_marks(entitiesOut)
            -- the water under the square (and the column/row past it the layout writes), to put back
            local before = {}
            for y = fy0, fy1 + 1 do
                for x = fx0, fx1 + 1 do before[y * w + x] = ws:GetTile(x, y) end
            end
            G.Ocean_SetWorldForOceanGen(world)
            local ok, err = G.pcall(vanilla_place, { [name] = { count = 1 } }, add_fn, zl, tile, 0, topology, width, height)
            G.Ocean_SetWorldForOceanGen(ws)
            if ok and counter.n > 0 then
                placed = placed + 1
                table.remove(queue, 1)
                if q.minor then
                    minor_placed = minor_placed + 1
                    md = md or {}
                    for y = 0, h - 1 do
                        local dy = math.abs(y - cy)
                        for x = 0, w - 1 do
                            local i, dd = y * w + x, math.max(math.abs(x - cx), dy)
                            if md[i] == nil or dd < md[i] then md[i] = dd end
                        end
                    end
                end
                -- the random props that were on the square go (spawner props stay where there are
                -- few of them: some, like the barnacles', feed a required prefab)
                for prefab, list in pairs(entitiesOut) do
                    local keep = not RANDOM_PROPS[prefab]
                        or (prefab:find("spawner", 1, true) and (marks[prefab] or 0) <= 3)
                    if not keep then
                        for k = math.min(#list, marks[prefab] or 0), 1, -1 do
                            local e = list[k]
                            if e.x and e.z then
                                local tx, ty = e.x / 4 + w / 2, e.z / 4 + h / 2
                                if tx >= fx0 - 1 and tx < fx1 + 2 and ty >= fy0 - 1 and ty < fy1 + 2 then
                                    table.remove(list, k)
                                end
                            end
                        end
                    end
                end
                blend_extra(ws, w, h, fx0, fy0, fx1 + 1, fy1 + 1, before)
                log("%s at %d,%d (open ocean, %d tiles from anything)", name, cx, cy, best)
                -- nothing else within EXTRA_SPACING of a placed piece
                for y = math.max(0, cy - EXTRA_SPACING), math.min(h - 1, cy + EXTRA_SPACING) do
                    for x = math.max(0, cx - EXTRA_SPACING), math.min(w - 1, cx + EXTRA_SPACING) do
                        d[y * w + x] = 0
                    end
                end
            else
                if not ok then log("%s at %d,%d failed: %s", name, cx, cy, tostring(err)) end
                -- this center doesn't take this piece; the spot stays open for the smaller ones
                q.tries = (q.tries or 0) + 1
                for y = cy - 3, cy + 3 do
                    for x = cx - 3, cx + 3 do q.rejected[y * w + x] = true end
                end
                if q.tries >= MAX_TRIES then
                    log("%s: dropped after %d spots that didn't take it", name, q.tries)
                    table.remove(queue, 1)
                end
            end
        end
    end
    log("extras: %d placed, %d of %d small forests, %d with no room left", placed, minor_placed,
        nminor, noroom)
end

---------------------------------------------------------------------------
-- Debug: the final tile map in the log, one run-length encoded row per line
---------------------------------------------------------------------------

local function dump_map(tag)
    local ws = G.WorldSim
    local W = G.WORLD_TILES
    local function c(t)
        if t == W.IMPASSABLE then return "#" end
        if G.IsLandTile(t) then return t == W.MONKEY_DOCK and "d" or "L" end
        if t == W.OCEAN_COASTAL or t == W.OCEAN_COASTAL_SHORE then return "c" end
        if t == W.OCEAN_SWELL then return "s" end
        if t == W.OCEAN_ROUGH then return "r" end
        if t == W.OCEAN_HAZARDOUS then return "h" end
        if t == W.OCEAN_BRINEPOOL then return "b" end
        if t == W.OCEAN_WATERLOG then return "w" end
        return "?"
    end
    local w, h = ws:GetWorldSize()
    for y = 0, h - 1 do
        local out, cur, n = {}, nil, 0
        for x = 0, w - 1 do
            local ch = c(ws:GetTile(x, y))
            if ch == cur then n = n + 1 else
                if cur then out[#out + 1] = n .. cur end
                cur, n = ch, 1
            end
        end
        out[#out + 1] = n .. cur
        print("GWGTMAP " .. tag .. " " .. y .. " " .. table.concat(out))
    end
end

---------------------------------------------------------------------------

-- world proxy reporting the given squares as reserved (and nothing else changed)
local function guarded_world(ws, rects)
    return G.setmetatable({}, { __index = function(_, k)
        if k == "IsTileReserved" then
            return function(_, x, y)
                for _, r in ipairs(rects) do
                    if x >= r[1] and x <= r[3] + 1 and y >= r[2] and y <= r[4] + 1 then return true end
                end
                return ws:IsTileReserved(x, y)
            end
        end
        local v = ws[k]
        if type(v) == "function" then
            return function(_, ...) return v(ws, ...) end
        end
        return v
    end })
end

G.Ocean_PlaceSetPieces = function(set_pieces, add_fn, obj_layout, populating_tile, min_dist, topology, mw, mh, ...)
    if populating_tile ~= G.WORLD_TILES.IMPASSABLE then
        if state == nil then
            return vanilla_place(set_pieces, add_fn, obj_layout, populating_tile, min_dist, topology, mw, mh, ...)
        end
        return place_recorded(nil, set_pieces, add_fn, obj_layout, populating_tile, min_dist, topology, mw, mh, ...)
    else
        state = new_state()
        if DEBUG_MAP then print("GWGT pre"); dump_map("pre") end
        log("options: ocean_pieces=%s giant_waterlogged=%s ocean_extras=%s whirlpool_lunar=%s minor_waterlogged=%d island_shallows=%s",
            tostring(OCEAN_PIECES), tostring(GIANT_WATERLOG), tostring(OCEAN_EXTRAS), tostring(WHIRLPOOL_LUNAR),
            MINOR_WATERLOG, tostring(ISLAND_SHALLOWS))
        if not OCEAN_PIECES then
            -- extras only: vanilla places every piece, recorded so the extras keep off them
            return place_recorded(nil, set_pieces, add_fn, obj_layout, populating_tile, min_dist, topology, mw, mh, ...)
        end
        set_pieces = set_pieces or {}
        local ok, err = G.pcall(prefill, set_pieces, add_fn, obj_layout, topology, mw, mh)
        if not ok then log("error at the prefill call: %s", tostring(err)) end
        set_pieces = prefill_rest(set_pieces)
        -- vanilla places the rest now; keep it out of the room pieces' squares
        local rects = {}
        for _, p in pairs(state.rooms) do rects[#rects + 1] = { free_square(p) } end
        return place_recorded(guarded_world(G.WorldSim, rects), set_pieces, add_fn, obj_layout, populating_tile, min_dist, topology, mw, mh, ...)
    end
end

local vanilla_convert = G.Ocean_ConvertImpassibleToWater
-- The island shallows hand the conversion a stand-in for its config, which has no keys of its own. The game's
-- converter only reads fields, but another mod's wrapper around it might copy the table: so only the game's own gets it.
local OWN_CONVERT = (function()
    local ok, info = G.pcall(function() return G.debug.getinfo(vanilla_convert, "S") end)
    return ok and info ~= nil and G.tostring(info.source):find("map/ocean_gen", 1, true) ~= nil
end)()
G.Ocean_ConvertImpassibleToWater = function(width, height, data, ...)
    local config = data
    if ISLAND_SHALLOWS and state and data ~= nil and not OWN_CONVERT then
        log("island shallows: another mod wraps the ocean fill, skipped")
    elseif ISLAND_SHALLOWS and state and data ~= nil then
        local ok, stand_in = G.pcall(watch_blend, data)
        if not ok then
            log("error before the ocean fill: %s", tostring(stand_in))
            state.depth = nil
        elseif stand_in then
            config = stand_in
        end
    end
    local r = vanilla_convert(width, height, config, ...)
    if state then state.late = 2 end
    if state and #state.turf > 0 then
        local ok, err = G.pcall(function()
            local ws = G.WorldSim
            local restored = 0
            for _, t in ipairs(state.turf) do
                local cur = ws:GetTile(t[1], t[2])
                if cur ~= t[3] and G.IsOceanTile(cur) then
                    ws:SetTile(t[1], t[2], t[3])
                    restored = restored + 1
                end
            end
            if restored > 0 then log("restored %d waterlog and brine tiles after the ocean fill", restored) end
        end)
        if not ok then log("error restoring turf: %s", tostring(err)) end
    end
    if state and state.depth then
        local d = state.depth
        local ok, err = G.pcall(snapshot, d.wins, d.far, d.post)
        if not ok then
            log("error reading the water after the ocean fill: %s", tostring(err))
            state.depth = nil
        end
    end
    return r
end

---------------------------------------------------------------------------
-- Kelp in the giant forest: the turf that joins the forests has no trees on it. The forest's
-- emptiest spots (mostly that turf) get kelp patches.
---------------------------------------------------------------------------

local KELP_CLEAR = 4      -- tiles from any Knobbly tree (and land)
local KELP_PILLAR = 8     -- tiles from a Great Tree trunk (its canopy is wide)
local KELP_SPACING = 8

local function kelp_forest(entitiesOut, width, height)
    local ws = G.WorldSim
    local w, h = ws:GetWorldSize()
    local WL = G.WORLD_TILES.OCEAN_WATERLOG
    local sources = {}
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            if not G.IsOceanTile(ws:GetTile(x, y)) then sources[#sources + 1] = y * w + x end
        end
    end
    local function add(prefab, r)
        for _, e in ipairs(entitiesOut[prefab] or {}) do
            if e.x and e.z then
                local tx = math.floor(e.x / 4 + w / 2 + 0.5)
                local ty = math.floor(e.z / 4 + h / 2 + 0.5)
                for yy = ty - r, ty + r do
                    for xx = tx - r, tx + r do
                        if xx >= 0 and xx < w and yy >= 0 and yy < h then sources[#sources + 1] = yy * w + xx end
                    end
                end
            end
        end
    end
    add("oceantree", 0)
    add("watertree_pillar", KELP_PILLAR - KELP_CLEAR)
    local d = distance_map(w, h, sources)

    local patches, plants = 0, 0
    while true do
        local best, bi = -1, nil
        for i = 0, w * h - 1 do
            local v = d[i] or 0
            if v > best and ws:GetTile(i % w, math.floor(i / w)) == WL then best, bi = v, i end
        end
        if bi == nil or best < KELP_CLEAR then break end
        local cx, cy = bi % w, math.floor(bi / w)
        local n = math.random(3, 5)
        for _ = 1, n * 4 do
            if n == 0 then break end
            local x, y = cx + math.random(-2, 2), cy + math.random(-2, 2)
            local i = y * w + x
            -- each plant clears trees by KELP_CLEAR too: a Great Tree's canopy reaches 7 tiles
            if (d[i] or 0) >= KELP_CLEAR and ws:GetTile(x, y) == WL and not ws:IsTileReserved(x, y) then
                G.PopulateWorld_AddEntity("bullkelp_plant", x, y, WL, entitiesOut, width, height, {}, nil, true)
                n = n - 1
                plants = plants + 1
            end
        end
        patches = patches + 1
        for y = math.max(0, cy - KELP_SPACING), math.min(h - 1, cy + KELP_SPACING) do
            for x = math.max(0, cx - KELP_SPACING), math.min(w - 1, cx + KELP_SPACING) do
                d[y * w + x] = 0
            end
        end
    end
    if patches > 0 then log("planted %d kelp in %d patches in the giant forest's empty stretches", plants, patches) end
end

-- after the rooms ran: kelp in the giant forest, the extras, then the debug map
local function finish_ocean(entitiesOut, width, height, ocean_contents, topology)
    if GIANT_WATERLOG and state ~= nil and #state.forests > 1 then
        local okk, errk = G.pcall(kelp_forest, entitiesOut, width, height)
        if not okk then log("error planting kelp: %s", tostring(errk)) end
    end
    if OCEAN_EXTRAS and state ~= nil and ocean_contents ~= nil then
        local oke, err2 = G.pcall(place_extras, entitiesOut, width, height, topology)
        if not oke then log("error placing ocean extras: %s", tostring(err2)) end
    end
    if DEBUG_MAP then dump_map("post") end
end

local vanilla_populate = G.PopulateOcean
G.PopulateOcean = function(spawnFn, entitiesOut, width, height, ocean_contents, choices, min_dist, topology, ...)
    if state == nil or ocean_contents == nil or G.next(state.rooms) == nil then
        vanilla_populate(spawnFn, entitiesOut, width, height, ocean_contents, choices, min_dist, topology, ...)
        return finish_ocean(entitiesOut, width, height, ocean_contents, topology)
    end
    local ok, copy, take = G.pcall(scan_rooms, ocean_contents)
    state.rooms = {}
    if not ok then
        log("error reading the ocean rooms, vanilla placement kept: %s", tostring(copy))
        vanilla_populate(spawnFn, entitiesOut, width, height, ocean_contents, choices, min_dist, topology, ...)
        return finish_ocean(entitiesOut, width, height, ocean_contents, topology)
    end
    -- place the room pieces first, on ocean no room has populated yet (so the vanilla fallback
    -- for a piece that fails still finds room), then let the rooms run
    local mine, pool, before = {}, nil, {}
    for _, t in ipairs(take) do
        local read = ISLAND_SHALLOWS and t.p.key == "crabking" and G.pcall(snapshot, { { free_square(t.p) } }, 1, before)
        if place_room_piece(t, entitiesOut, width, height, min_dist, topology) then
            mine[#mine + 1] = t.p
            if read then pool = t.p end
            if ISLAND_SHALLOWS and t.p.key == "crabking" and not read then
                log("crab king's pool: the water under it could not be read, left as his layout draws it")
            end
        end
    end
    if ISLAND_SHALLOWS then
        -- before the rooms run, so what they spawn matches the water it stands in
        local freed = {}
        if pool then
            local okp, got = G.pcall(soften_pool, pool, before, entitiesOut)
            if okp then freed = got else log("error softening crab king's pool: %s", tostring(got)) end
        end
        local oks, errs = G.pcall(shade_islands, mine, freed)
        if not oks then log("error shading the islands' water: %s", tostring(errs)) end
    end
    local marks = entity_marks(entitiesOut)
    vanilla_populate(spawnFn, entitiesOut, width, height, copy, choices, min_dist, topology, ...)
    for _, p in ipairs(mine) do
        local okc, removed = G.pcall(clear_square, entitiesOut, marks, p, width, height)
        if okc and removed > 0 then log("cleared %d ocean props from %s's square", removed, p.name) end
    end
    finish_ocean(entitiesOut, width, height, ocean_contents, topology)
end
