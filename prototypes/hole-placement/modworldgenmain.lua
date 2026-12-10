-- Throwaway prototype (2026-12-10): logs enclosed holes and tile maps, and moves vanilla
-- ocean setpieces into holes at the prefill call. Results in RESEARCH.md, "Loops with landmarks inside".
-- Copy into a mod folder as modworldgenmain.lua; set loop = "always" to see holes.
local G = GLOBAL
local TAG = tostring(G.os.time()) .. "_" .. tostring(math.random(100000, 999999))

local function classify(t)
    local W = G.WORLD_TILES
    if t == W.IMPASSABLE then return "#" end
    if G.IsLandTile(t) then return "L" end
    if t == W.OCEAN_COASTAL or t == W.OCEAN_COASTAL_SHORE then return "c" end
    if t == W.OCEAN_SWELL then return "s" end
    if t == W.OCEAN_ROUGH then return "r" end
    if t == W.OCEAN_HAZARDOUS then return "h" end
    if t == W.OCEAN_BRINEPOOL then return "b" end
    if t == W.OCEAN_WATERLOG then return "w" end
    return "?"
end

local function dump(name)
    local ws = G.WorldSim
    local w, h = ws:GetWorldSize()
    for y = 0, h - 1 do
        local out, cur, n = {}, nil, 0
        for x = 0, w - 1 do
            local c = classify(ws:GetTile(x, y))
            if c == cur then n = n + 1 else
                if cur then out[#out + 1] = n .. cur end
                cur, n = c, 1
            end
        end
        out[#out + 1] = n .. cur
        print("GWGTMAP " .. name .. " " .. y .. " " .. table.concat(out))
    end
end

local function holes()
    local ws = G.WorldSim
    local w, h = ws:GetWorldSize()
    local N = w * h
    local land = {}
    for y = 0, h - 1 do for x = 0, w - 1 do land[y * w + x] = G.IsLandTile(ws:GetTile(x, y)) end end
    -- reach water from the border
    local seen, q, qh = {}, {}, 1
    local function push(i) if not seen[i] and not land[i] then seen[i] = 0; q[#q + 1] = i end end
    for x = 0, w - 1 do push(x); push((h - 1) * w + x) end
    for y = 0, h - 1 do push(y * w); push(y * w + w - 1) end
    while qh <= #q do
        local i = q[qh]; qh = qh + 1
        local x, y = i % w, math.floor(i / w)
        if x > 0 then push(i - 1) end
        if x < w - 1 then push(i + 1) end
        if y > 0 then push(i - w) end
        if y < h - 1 then push(i + w) end
    end
    -- distance to land, chessboard
    local dist, dq, dh = {}, {}, 1
    for i = 0, N - 1 do if land[i] then dist[i] = 0; dq[#dq + 1] = i end end
    while dh <= #dq do
        local i = dq[dh]; dh = dh + 1
        local x, y = i % w, math.floor(i / w)
        for dy = -1, 1 do for dx = -1, 1 do
            local nx, ny = x + dx, y + dy
            if nx >= 0 and nx < w and ny >= 0 and ny < h then
                local j = ny * w + nx
                if dist[j] == nil then dist[j] = dist[i] + 1; dq[#dq + 1] = j end
            end
        end end
    end
    -- enclosed components
    local id = 0
    for s = 0, N - 1 do
        if not land[s] and seen[s] == nil then
            id = id + 1
            local cq, ch = { s }, 1
            seen[s] = id
            local size, best, bi = 0, -1, s
            local x0, y0, x1, y1 = w, h, 0, 0
            while ch <= #cq do
                local i = cq[ch]; ch = ch + 1
                size = size + 1
                local x, y = i % w, math.floor(i / w)
                if dist[i] > best then best = dist[i]; bi = i end
                x0 = math.min(x0, x); y0 = math.min(y0, y); x1 = math.max(x1, x); y1 = math.max(y1, y)
                local function nb(j) if not land[j] and seen[j] == nil then seen[j] = id; cq[#cq + 1] = j end end
                if x > 0 then nb(i - 1) end
                if x < w - 1 then nb(i + 1) end
                if y > 0 then nb(i - w) end
                if y < h - 1 then nb(i + w) end
            end
            if size >= 20 then
                print(string.format("GWGT hole %s size=%d bbox=%d,%d-%d,%d maxdist=%d center=%d,%d",
                    TAG, size, x0, y0, x1, y1, best, bi % w, math.floor(bi / w)))
            end
        end
    end
end


-- ===== hole placement prototype =====
local MARGIN = 5
local PIECES = { -- name, side, margin, budget group
    { "MonkeyIsland", 36, 5, "quay_big" }, { "MonkeyIslandSmall", 27, 5, "quay_small" },
    { "HermitcrabIsland", 20, 0, "pearl" },
    { "Waterlogged1", 30, 5, "waterlog" }, { "Waterlogged2", 25, 5, "waterlog" },
    { "Waterlogged3", 20, 5, "waterlog" }, { "Waterlogged4", 15, 5, "waterlog" },
    { "BrinePool2", 22, 5, "brine2" }, { "BrinePool3", 20, 5, "brine3" }, { "BrinePool1", 14, 5, "brine1" },
}
local ARENA = 13
local placed_rough = {} -- names taken out of the OceanRough room

local function find_holes()
    local ws = G.WorldSim
    local w, h = ws:GetWorldSize()
    local imp = G.WORLD_TILES.IMPASSABLE
    local water = {}
    for y = 0, h - 1 do for x = 0, w - 1 do water[y * w + x] = ws:GetTile(x, y) == imp end end
    local mark, q, qh = {}, {}, 1
    local function push(i) if water[i] and not mark[i] then mark[i] = -1; q[#q + 1] = i end end
    for x = 0, w - 1 do push(x); push((h - 1) * w + x) end
    for y = 0, h - 1 do push(y * w); push(y * w + w - 1) end
    while qh <= #q do
        local i = q[qh]; qh = qh + 1
        local x = i % w
        if x > 0 then push(i - 1) end
        if x < w - 1 then push(i + 1) end
        if i >= w then push(i - w) end
        if i < (h - 1) * w then push(i + w) end
    end
    local holes = {}
    for s = 0, w * h - 1 do
        if water[s] and not mark[s] then
            local id = #holes + 1
            local cq, ch = { s }, 1
            mark[s] = id
            while ch <= #cq do
                local i = cq[ch]; ch = ch + 1
                local x = i % w
                local function nb(j) if water[j] and not mark[j] then mark[j] = id; cq[#cq + 1] = j end end
                if x > 0 then nb(i - 1) end
                if x < w - 1 then nb(i + 1) end
                if i >= w then nb(i - w) end
                if i < (h - 1) * w then nb(i + w) end
            end
            -- largest square of hole tiles (DP over the bbox)
            local best, bx, by = 0, 0, 0
            local dp = {}
            local x0, y0, x1, y1 = w, h, 0, 0
            for _, i in ipairs(cq) do
                local x, y = i % w, math.floor(i / w)
                x0 = math.min(x0, x); y0 = math.min(y0, y); x1 = math.max(x1, x); y1 = math.max(y1, y)
            end
            for y = y0, y1 do for x = x0, x1 do
                local i = y * w + x
                if mark[i] == id then
                    local v = 1
                    if x > x0 and y > y0 then
                        v = 1 + math.min(dp[i - 1] or 0, dp[i - w] or 0, dp[i - w - 1] or 0)
                    end
                    dp[i] = v
                    if v > best then best, bx, by = v, x, y end
                end
            end end
            holes[id] = { id = id, size = #cq, square = best, cx = bx - best / 2, cy = by - best / 2 }
        end
    end
    return holes, mark, w
end

local function make_proxy(mark, w, id, counter)
    local ws = G.WorldSim
    return G.setmetatable({}, { __index = function(_, k)
        if k == "IsTileReserved" then
            return function(_, x, y) return mark[y * w + x] ~= id or ws:IsTileReserved(x, y) end
        elseif k == "ReserveTile" then
            return function(_, x, y) counter.n = counter.n + 1; return ws:ReserveTile(x, y) end
        end
        local v = ws[k]
        if type(v) == "function" then return function(_, ...) return v(ws, ...) end end
        return v
    end })
end

local function place_in_holes(orig, prefill, add_fn, obj_layout, topology, mw, mh)
    local holes, mark, w = find_holes()
    local budget = {
        quay_big = (mw >= 425) and 1 or 0, quay_small = (mw < 425) and 1 or 0, pearl = 1,
        waterlog = (prefill.Waterlogged1 and prefill.Waterlogged1.count) or 0,
        brine1 = (prefill.BrinePool1 and prefill.BrinePool1.count) or 0,
        brine2 = (prefill.BrinePool2 and prefill.BrinePool2.count) or 0,
        brine3 = (prefill.BrinePool3 and prefill.BrinePool3.count) or 0,
    }
    local start = budget.waterlog
    local order = {}
    for _, hl in ipairs(holes) do if hl.size >= 20 then order[#order + 1] = hl end end
    table.sort(order, function(a, b) return a.square > b.square end)
    for _, hl in ipairs(order) do
        local done = false
        for _, p in ipairs(PIECES) do
            local name, side, m, grp = p[1], p[2], p[3], p[4]
            if not done and budget[grp] > 0 and hl.square >= side + 2 * m then
                local counter = { n = 0 }
                G.Ocean_SetWorldForOceanGen(make_proxy(mark, w, hl.id, counter))
                local ok, err = G.pcall(orig, { [name] = { count = 1 } }, add_fn, obj_layout, G.WORLD_TILES.IMPASSABLE, MARGIN, topology, mw, mh)
                G.Ocean_SetWorldForOceanGen(G.WorldSim)
                if ok and counter.n > 0 then
                    budget[grp] = budget[grp] - 1
                    if grp == "quay_big" or grp == "quay_small" or grp == "pearl" then placed_rough[name] = true end
                    done = true
                    print(string.format("GWGT placed %s in hole size=%d square=%d at %d,%d", name, hl.size, hl.square, hl.cx, hl.cy))
                elseif not ok then
                    print("GWGT place error " .. tostring(err))
                end
            end
        end
        if not done then
            print(string.format("GWGT hole unused size=%d square=%d at %d,%d%s", hl.size, hl.square, hl.cx, hl.cy,
                hl.square >= ARENA and " (fits Frostjaw arena)" or ""))
        end
    end
    -- what vanilla still places by itself
    local rest = {}
    for k, v in pairs(prefill) do rest[k] = v end
    local function setc(k, n) if rest[k] then rest[k] = { count = n } end end
    setc("Waterlogged1", budget.waterlog); setc("BrinePool1", budget.brine1)
    setc("BrinePool2", budget.brine2); setc("BrinePool3", budget.brine3)
    return rest
end

local orig = G.rawget(G, "Ocean_PlaceSetPieces")
if orig == nil then return end
G.Ocean_PlaceSetPieces = function(set_pieces, add_fn, obj_layout, populating_tile, min_dist, topology, mw, mh, ...)
    if populating_tile == G.WORLD_TILES.IMPASSABLE then
        print("GWGT pre " .. TAG); dump("pre"); holes()
        placed_rough = {}
        local ok, rest = G.pcall(place_in_holes, orig, set_pieces or {}, add_fn, obj_layout, topology, mw, mh)
        if ok then set_pieces = rest else print("GWGT error " .. tostring(rest)) end
    elseif populating_tile == G.WORLD_TILES.OCEAN_ROUGH then
        dump("post")
        local copy = {}
        for k, v in pairs(set_pieces) do if not placed_rough[k] then copy[k] = v end end
        set_pieces = copy
    end
    return orig(set_pieces, add_fn, obj_layout, populating_tile, min_dist, topology, mw, mh, ...)
end
print("GWGT proto worldgen loaded")
