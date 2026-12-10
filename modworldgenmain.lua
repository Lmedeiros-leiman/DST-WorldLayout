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
if vanilla_place == nil or not GetModConfigData("ocean_pieces") then
    return
end

local GIANT_WATERLOG = GetModConfigData("giant_waterlogged")
local DEBUG_MAP = GetModConfigData("debug_map")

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

    return { w = w, h = h, N = N, void = void, outer = outer, bay = bay, cross = cross }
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
local function best_square(m, allowed, score, S, xr, yr, core)
    local IA, W1 = integral(m, function(i) return allowed[i] and 1 or 0 end)
    local IS = integral(m, function(i) return score[i] end)
    local IC = core and integral(m, function(i) return core[1][i] and 1 or 0 end)
    local SS = S * S
    local bx, by, bm = nil, nil, -1
    local xa, xb = EDGE, m.w - EDGE - S
    local ya, yb = EDGE, m.h - EDGE - S
    if xr then xa, xb = math.max(xa, xr[1]), math.min(xb, xr[2]) end
    if yr then ya, yb = math.max(ya, yr[1]), math.min(yb, yr[2]) end
    for y = ya, yb do
        for x = xa, xb do
            if boxsum(IA, W1, x, y, S) == SS
                and (IC == nil or boxsum(IC, W1, x + core[2], y + core[2], core[3]) == 0) then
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

-- margin: tiles of water kept between the layout and any land.
--   Moon Quay 12: the camera sees 10 tiles (PLAYER_CAMERA_SEE_DISTANCE 40), so it can't be seen
--     from shore; its docks stay inside its own square (monkeyisland_docksafearea).
--   Pearl 10: the Celestial Scion arena floor reaches 8 tiles past the island
--     (wagpunk_arena_manager TILESPOTS), plus 2 tiles of sea.
--   Crab King 8: room for the fight.
-- sea: must sit in water connected to the open ocean.
-- keep: stay this many tiles away from the named pieces.
-- cross: try the crossing between land masses first.
local function piece_list(map_side, prefill)
    local list = {
        { key = "moonquay", layouts = { map_side >= 425 and "MonkeyIsland" or "MonkeyIslandSmall" }, margin = 12, sea = true },
        { key = "pearl", layouts = { "HermitcrabIsland" }, margin = 10 },
        { key = "crabking", layouts = { "CrabKing" }, margin = 8, sea = true },
        { key = "whirlpool", layouts = { "OceanWhirlBigPortal" }, margin = 5, sea = true, keep = { { "moonquay", "pearl" }, 30 } },
    }
    local function count(name)
        local v = prefill[name]
        if type(v) == "table" then v = v.count end
        v = G.FunctionOrValue(v)
        return v or 0
    end
    local forest = { key = "waterlogged", layouts = { "Waterlogged1", "Waterlogged2", "Waterlogged3", "Waterlogged4" }, margin = 5, cross = true, from = "Waterlogged1" }
    local function salt(name) return { key = "salt", layouts = { name }, margin = 5, cross = true, from = name } end
    -- vanilla counts; small salt ponds alternate with forests so both reach the crossings
    local ponds, forests = {}, count("Waterlogged1")
    for _ = 1, count("BrinePool1") do ponds[#ponds + 1] = salt("BrinePool1") end
    local big = {}
    for _ = 1, count("BrinePool3") do big[#big + 1] = salt("BrinePool3") end
    for _ = 1, count("BrinePool2") do big[#big + 1] = salt("BrinePool2") end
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

local function plan(m, obj_layout, pieces)
    local w, h = m.w, m.h
    local taken = {}  -- tiles no later piece may use (square + gap)
    local cores = {}  -- forest cores only, for the giant forest
    local placed, forests = {}, {}
    local sides = {}

    for _, p in ipairs(pieces) do
        local best = nil
        for _, name in ipairs(p.layouts) do
            sides[name] = sides[name] or layout_side(obj_layout, name)
            local side = sides[name]
            local mg = p.margin + SLACK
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
            end

            -- leftmost top-left x for the wrap-around rule above
            local left_min = EDGE + side + SLACK - mg
            local xall = { left_min, m.w }
            local cand = {}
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
                if bx then cand[#cand + 1] = { x = bx, y = by, mean = bm, how = "giant" } end
            end
            if #cand == 0 and p.cross then
                local x, y, mean = best_square(m, allowed, m.cross, S, xall, nil, giant and { cores, mg, side } or nil)
                if x and mean >= CROSS_MIN then cand[#cand + 1] = { x = x, y = y, mean = mean, how = "crossing" } end
            end
            if #cand == 0 then
                local x, y, mean = best_square(m, allowed, m.bay, S, xall, nil, giant and { cores, mg, side } or nil)
                if x then cand[#cand + 1] = { x = x, y = y, mean = mean, how = "bay" } end
            end
            local c = cand[1]
            -- forests: giant beats crossing beats bay; within that, the bigger variant; then score
            -- (a smaller square always scores higher, so score alone picks the smallest forest)
            if c then
                local rank = (c.how == "giant" and 30 or c.how == "crossing" and 20 or 10) + side / 5 + c.mean
                if best == nil or rank > best.rank then
                    best = { key = p.key, name = name, from = p.from, x = c.x, y = c.y, S = S, side = side,
                        margin = mg, mean = c.mean, how = c.how, rank = rank }
                end
            end
        end

        if best then
            placed[#placed + 1] = best
            local isforest = best.key == "waterlogged"
            local g = best.how == "bay" and GAP or CROSS_GAP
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
            placed[#placed + 1] = { key = p.key, from = p.from, failed = true, name = p.layouts[1] }
        end
    end
    return placed
end

---------------------------------------------------------------------------
-- Placement through the original function
---------------------------------------------------------------------------

-- world proxy: only the core square (x0..x1, y0..y1) is free; ReserveTile calls are counted
local function square_world(ws, x0, y0, x1, y1, counter)
    return G.setmetatable({}, { __index = function(_, k)
        if k == "IsTileReserved" then
            return function(_, x, y)
                return x < x0 or x > x1 or y < y0 or y > y1 or ws:IsTileReserved(x, y)
            end
        elseif k == "ReserveTile" then
            return function(_, x, y) counter.n = counter.n + 1; return ws:ReserveTile(x, y) end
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

local moved = {}  -- vanilla names to drop from the later room calls

-- Join forests that sit next to each other into one. Each forest's turf is a rounded blob
-- inside its square, so a ring of open water separates neighbours. Void tiles in a lens between
-- them become waterlog turf: distance to forest A plus distance to forest B at most the gap
-- between the two plus BRIDGE_WIDTH.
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
                            if ws:GetTile(x, y) == IMP and not ws:IsTileReserved(x, y) then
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

local function place_all(prefill, add_fn, obj_layout, topology, mw, mh)
    local ws = G.WorldSim
    local m = analyse(ws)
    local pieces = piece_list(mw, prefill)
    local placed = plan(m, obj_layout, pieces)
    local zl = zero_margin_layouts(obj_layout)
    local used = {}
    local forests = {}

    for _, p in ipairs(placed) do
        if p.failed then
            log("%s: no square fits, left to vanilla", p.name)
        else
            local x0, y0 = p.x + p.margin, p.y + p.margin
            local counter = { n = 0 }
            G.Ocean_SetWorldForOceanGen(square_world(ws, x0 - SLACK, y0 - SLACK, x0 + p.side - 1 + SLACK, y0 + p.side - 1 + SLACK, counter))
            local ok, err = G.pcall(vanilla_place, { [p.name] = { count = 1 } }, add_fn, zl,
                G.WORLD_TILES.IMPASSABLE, 0, topology, mw, mh)
            G.Ocean_SetWorldForOceanGen(ws)
            if ok and counter.n > 0 then
                local from = p.from or p.name
                used[from] = (used[from] or 0) + 1
                moved[p.key] = true
                if p.key == "waterlogged" then
                    forests[#forests + 1] = { cx = x0, cy = y0, side = p.side }
                end
                log("%s at %d,%d (%s, score %.2f)", p.name, x0 + p.side / 2, y0 + p.side / 2, p.how, p.mean)
            else
                local nonvoid, reserved = 0, 0
                for yy = y0 - SLACK, y0 + p.side - 1 + SLACK do
                    for xx = x0 - SLACK, x0 + p.side - 1 + SLACK do
                        if ws:GetTile(xx, yy) ~= G.WORLD_TILES.IMPASSABLE then nonvoid = nonvoid + 1 end
                        if ws:IsTileReserved(xx, yy) then reserved = reserved + 1 end
                    end
                end
                log("%s: placing failed (%s; square has %d non-void, %d reserved tiles), left to vanilla",
                    p.name, ok and "no position" or tostring(err), nonvoid, reserved)
            end
        end
    end

    if GIANT_WATERLOG and #forests > 1 then bridge_forests(ws, forests) end

    -- what vanilla still places by itself in the prefill call
    local rest = {}
    for k, v in pairs(prefill) do
        if used[k] then
            local n = G.FunctionOrValue(type(v) == "table" and v.count or v) or 1
            if n - used[k] > 0 then rest[k] = { count = n - used[k] } end
        else
            rest[k] = v
        end
    end
    return rest
end

local DROP = {
    moonquay = { "MonkeyIsland", "MonkeyIslandSmall" },
    pearl = { "HermitcrabIsland" },
    whirlpool = { "OceanWhirlBigPortal" },
    crabking = { "CrabKing" },
}

local function without_moved(set_pieces)
    local drop = {}
    for key, names in pairs(DROP) do
        if moved[key] then for _, n in ipairs(names) do drop[n] = true end end
    end
    if G.next(drop) == nil then return set_pieces end
    local copy = {}
    for k, v in pairs(set_pieces) do if not drop[k] then copy[k] = v end end
    return copy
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

G.Ocean_PlaceSetPieces = function(set_pieces, add_fn, obj_layout, populating_tile, min_dist, topology, mw, mh, ...)
    local WT = G.WORLD_TILES
    if populating_tile == WT.IMPASSABLE then
        moved = {}
        if DEBUG_MAP then print("GWGT pre"); dump_map("pre") end
        local ok, rest = G.pcall(place_all, set_pieces or {}, add_fn, obj_layout, topology, mw, mh)
        if ok then
            set_pieces = rest
        else
            log("error, vanilla placement kept: %s", tostring(rest))
            moved = {}
        end
    elseif set_pieces ~= nil and (populating_tile == WT.OCEAN_SWELL or populating_tile == WT.OCEAN_ROUGH) then
        if DEBUG_MAP and populating_tile == WT.OCEAN_ROUGH then dump_map("post") end
        set_pieces = without_moved(set_pieces)
    end
    return vanilla_place(set_pieces, add_fn, obj_layout, populating_tile, min_dist, topology, mw, mh, ...)
end
