-- arena_wormhole_offline.lua: run modmain.lua's scaredy wormhole outside the game and check it.
--   lua5.1 test/arena_wormhole_offline.lua [game scripts folder, default ~/.cache/dsttest/scripts]
-- The game's own class.lua, components/teleporter.lua, components/trader.lua and
-- components/wagpunk_floor_helper.lua (the arena's shape) are loaded from the scripts folder; the world, the map calls (copied from
-- components/map.lua), the entities and the scheduler are stand-ins. Run from the mod's folder.
-- Exits nonzero when a check fails.

local scripts = arg[1] or (os.getenv("HOME") .. "/.cache/dsttest/scripts")
local failed = 0
local function check(ok, what)
    print((ok and "ok   " or "FAIL ") .. what)
    if not ok then failed = failed + 1 end
end

-- the game's globals the loaded scripts use
TILE_SCALE = 4
dofile(scripts .. "/class.lua")
local function netvar(v) return { value = function(s) return s.v end, set = function(s, x) s.v = x end, v = v } end
net_bool, net_float = function() return netvar(false) end, function() return netvar(0) end
local Teleporter = dofile(scripts .. "/components/teleporter.lua")
local Trader = dofile(scripts .. "/components/trader.lua")
local FloorHelper = dofile(scripts .. "/components/wagpunk_floor_helper.lua")

-- scheduler: DoTaskInTime(0) runs at the next frame()
local queue = {}
local function frame()
    local q = queue
    queue = {}
    for _, t in ipairs(q) do t.fn(t.inst, unpack(t.args)) end
end
local function DoTaskInTime(inst, _, fn, ...) queue[#queue + 1] = { inst = inst, fn = fn, args = { ... } } end

-- entities
local ents = {}
local function entity(prefab, x, z, tags)
    local e = { prefab = prefab, tags = {}, components = {}, valid = true }
    for _, t in ipairs(tags or {}) do e.tags[t] = true end
    function e:HasTag(t) return self.tags[t] == true end
    function e:AddTag(t) self.tags[t] = true end
    function e:RemoveTag(t) self.tags[t] = nil end
    function e:IsValid() return self.valid end
    function e:PushEvent() end
    e.DoTaskInTime = DoTaskInTime
    e.Transform = { GetWorldPosition = function() return x, 0, z end }
    ents[#ents + 1] = e
    return e
end
local function wormhole(x, z)
    local w = entity("wormhole", x, z, { "wormhole" })
    w.components.teleporter = Teleporter(w)
    w.components.teleporter.enabled = true   -- runs the setter that adds the "teleporter" tag
    w.components.playerprox = { isclose = false, IsPlayerClose = function(s) return s.isclose end }
    w.sg = { state = "idle", open = false }
    function w.sg:HasStateTag(t) return t == "open" and self.open end
    function w.sg:GoToState(s) self.state = s; self.open = (s == "open" or s == "opening") end
    -- prefabs/wormhole.lua: the trader's settings, and CreateHiddenGlobalIcon
    w.components.trader = Trader(w)
    w.components.trader.enabled = true
    w.components.trader.acceptnontradable = true
    w.components.trader.deleteitemonaccept = false
    w.hiddenglobalicon = entity("globalmapiconseeable", x, z, { "CLASSIFIED", "globalmapicon", "wormholetrackericon" })
    return w
end
local function find(x, z, r, must)  -- TheSim:FindEntities
    local out = {}
    for _, e in ipairs(ents) do
        local ex, _, ez = e.Transform:GetWorldPosition()
        local ok = (ex - x) ^ 2 + (ez - z) ^ 2 <= r * r
        for _, t in ipairs(must or {}) do ok = ok and e:HasTag(t) end
        if ok then out[#out + 1] = e end
    end
    return out
end
local function takes_item(w)
    local item = { components = { inventoryitem = { RemoveFromOwner = function() end } } }
    local taken = false
    w.components.trader.onaccept = function() taken = true end
    w.components.trader:AcceptGift({}, item)
    return taken
end
-- actions.lua, ACTIONS_MAP_REMAP[ACTIONS.ACTIVATE.code]: the jump is offered near an icon with these
-- tags (MAP_SELECT_WORMHOLE_MUST), within TUNING.SKILLS.WINONA.WORMHOLE_DETECTION_RADIUS
local function on_map(w)
    local x, _, z = w.Transform:GetWorldPosition()
    for _, icon in ipairs(find(x, z, 20, { "CLASSIFIED", "globalmapicon", "wormholetrackericon" })) do
        if icon == w.hiddenglobalicon then return true end
    end
    return false
end
local function link(a, b) a.components.teleporter:Target(b); b.components.teleporter:Target(a) end
local function shut(w) return not w:HasTag("teleporter") and not w:HasTag("wormhole") and not w.components.teleporter:IsActive() end
local function untouched(w) return w:HasTag("teleporter") and w:HasTag("wormhole") and w.components.teleporter:IsActive() end

-- the world, its network and its map
local world = { ismastersim = true, listeners = {}, net = { components = {} } }
world.DoTaskInTime = DoTaskInTime
function world:ListenForEvent(ev, fn) self.listeners[ev] = fn end
function world:PushEvent(ev, data) if self.listeners[ev] then self.listeners[ev](self, data) end end
TheWorld = world
local helper = FloorHelper(world.net)
world.net.components.wagpunk_floor_helper = helper
-- components/map.lua: Map:IsPointInWagPunkArena and the calls next to it
world.Map = {
    IsWagPunkArenaBarrierUp = function() return helper:IsBarrierUp() end,
    GetWagPunkArenaCenterXZ = function() return helper:GetArenaOrigin() end,
    IsPointInWagPunkArena = function(_, x, y, z) return helper:IsPointInArena(x, y, z) end,
    IsXZWithThicknessInWagPunkArena = function(_, x, z, t) return helper:IsXZWithThicknessInArena(x, z, t) end,
}
local function barrier(up)  -- wagpunk_arena_manager:UpdateNetvars
    helper.barrier_active:set(up)
    world:PushEvent("ms_wagpunk_barrier_isactive", up)
end
local function arena(x, z)  -- wagpunk_floor_helper:TryToSetMarker
    helper.arena_active:set(true); helper.arena_origin_x:set(x); helper.arena_origin_z:set(z)
end

-- the mod's environment: only what mods.lua (CreateEnvironment) gives a mod, so a global the game
-- doesn't hand mods (next, setmetatable...) fails here as it does in the game
local opts = { arena_wormhole = true }
local postinits = {}
local logs = {}
local function errors_logged()
    local n = 0
    for _, l in ipairs(logs) do if l:find("[WorldLayout]", 1, true) == 1 and l:find("error", 1, true) then n = n + 1 end end
    return n
end
local function load_modmain()
    postinits = {}
    local chunk = assert(loadfile("modmain.lua"))
    setfenv(chunk, {
        pairs = pairs, ipairs = ipairs, math = math, table = table, type = type,
        string = string, tostring = tostring, require = require, Class = Class,
        print = function(l) logs[#logs + 1] = l; print(l) end,
        GLOBAL = { require = function(name) assert(name == "components/teleporter", name); return Teleporter end,
            TheSim = { FindEntities = function(_, x, _, z, r, must) return find(x, z, r, must) end }, pcall = pcall },
        GetModConfigData = function(k) return opts[k] end,
        AddPrefabPostInit = function(p, fn) postinits[p] = fn end,
    })
    chunk()
    world.listeners = {}
    if postinits.forest then postinits.forest(world) end
end

-- Arena centred on (0, 0): 28 units wide one way and 20 the other, 24 square at the corners.
local inside = wormhole(-20, 4)      -- on the island, inside the wall
local mainland = wormhole(400, 300)  -- its other end
local by_wall = wormhole(30, 0)      -- 2 units past the wall
local far_end = wormhole(-300, 200)
local outside = wormhole(0, 35)      -- 7 units past the wall (the arena reaches 28 that way)
local other = wormhole(500, 500)
local idle = wormhole(-6, -10)       -- inside, but someone else had disabled it
local idle_end = wormhole(-500, 0)
link(inside, mainland); link(by_wall, far_end); link(outside, other); link(idle, idle_end)
idle.components.teleporter:SetEnabled(false)
by_wall.components.trader:Disable()  -- someone else had stopped this one taking items
local pillar = entity("tentacle_pillar", 0, 0, { "teleporter" })  -- a teleporter, not a wormhole
inside.sg:GoToState("open"); inside.components.playerprox.isclose = true

-- option off: nothing is hooked
opts.arena_wormhole = false
load_modmain()
check(postinits.forest == nil, "option off: no hook")
opts.arena_wormhole = true
load_modmain()
check(postinits.forest ~= nil and postinits.cave == nil, "hooks the forest only (caves and their tentacle pillars untouched)")

-- a fight starts
arena(0, 0)
barrier(true)
check(shut(inside), "wormhole inside the arena shuts")
check(inside.sg.state == "closing", "an open wormhole plays its closing state")
check(shut(mainland), "its other end shuts")
check(shut(by_wall) and shut(far_end), "a wormhole 2 units past the wall shuts, and its other end")
check(untouched(outside) and untouched(other), "a wormhole 7 units past the wall and its other end stay open")
-- the other end still leads in: a jump checks only the wormhole jumped into (Teleporter:Activate)
check(not idle.components.teleporter.enabled and not idle:HasTag("wormhole") and shut(idle_end),
    "a wormhole someone else disabled can't be a map jump's exit either, and its other end, a way in, shuts")
-- a map jump whose exit was picked before the barrier went up (SGwilson calls UseTemporaryExit when the jump ends)
check(other.components.teleporter:UseTemporaryExit({}, inside) == false and other.components.teleporter:UseTemporaryExit({}, idle) == false,
    "a map jump already on its way to a shut wormhole is refused")
check(pillar:HasTag("teleporter"), "other teleporters are left alone")
check(inside.components.teleporter:Activate({}) == false, "a jump started before the shut fails (Activate returns false)")
check(not takes_item(inside) and not takes_item(mainland) and not takes_item(idle) and not inside:HasTag("trader") and not inside:HasTag("alltrader"),
    "a shut wormhole takes no items")
check(takes_item(outside), "a wormhole outside the fight still takes items")
check(not on_map(inside) and not on_map(mainland) and not on_map(idle), "a shut wormhole can't be picked on Winona's map")
check(on_map(outside) and on_map(other), "a wormhole outside the fight can be picked on the map")
-- picked before the barrier went up, reached after: no exit there, so the game uses the entrance itself
local jumps = 0
other.components.teleporter.Activate = function() jumps = jumps + 1; return true end
check(other.components.teleporter:UseTemporaryExit({}, other) == false and jumps == 0,
    "a map jump that falls back to its own entrance during the fight is refused")
check(other.components.teleporter:UseTemporaryExit({}, outside) == true and jumps == 1, "a map jump between other wormholes goes through")

-- the fight ends
inside.sg:GoToState("idle")
barrier(false)
check(untouched(inside) and untouched(mainland) and untouched(by_wall) and untouched(far_end) and untouched(idle_end),
    "all open again")
check(inside.sg.state == "opening" and mainland.sg.state == "idle", "the one with a player beside it opens, the other stays idle")
check(not idle.components.teleporter.enabled and idle:HasTag("wormhole"), "the disabled wormhole stays disabled and has its tag back")
check(takes_item(inside) and takes_item(mainland) and takes_item(idle) and inside:HasTag("trader") and inside:HasTag("alltrader"),
    "they take items again")
check(not by_wall.components.trader.enabled and not takes_item(by_wall), "a trader someone else disabled stays disabled")
check(on_map(inside) and on_map(mainland) and on_map(idle), "they can be picked on the map again")
check(other.components.teleporter:UseTemporaryExit({}, other) == true, "with no fight, the game handles a jump back to its own entrance")

-- a save loaded mid-fight: the barrier's flag comes a frame before the arena's place
helper.arena_active:set(false)
barrier(true)
check(untouched(inside), "load: nothing shut before the arena has its place")
frame()
check(untouched(inside), "load: still waiting a frame later")
arena(0, 0)
frame()
check(shut(inside) and shut(mainland), "load: shut once the arena has its place")
barrier(false)
check(untouched(inside) and untouched(mainland), "load: open again after the fight")

-- and a wormhole can get its map icon after it was shut (prefabs/wormhole.lua makes it on the
-- wormhole's first frame, and that frame the mod's look can run before the wormhole's own task)
do
    local icon = inside.hiddenglobalicon
    inside.hiddenglobalicon = nil
    barrier(true)
    frame()
    inside.hiddenglobalicon = icon
    check(shut(inside) and on_map(inside), "load: a wormhole shut before it has its map icon")
    frame()
    check(not on_map(inside), "load: the icon made later that frame is off the map too")
    barrier(false)
    check(untouched(inside) and on_map(inside), "load: and back on it after the fight")
end

-- an arena that never gets a place: it gives up
helper.arena_active:set(false)
barrier(true)
for _ = 1, 40 do frame() end
check(#queue == 0 and untouched(inside), "no arena place: gives up after a while, nothing shut")
barrier(false)

-- a game function that breaks (renamed by an update): logged once, the event goes on
arena(0, 0)
local function broken(name, fn, ...)  -- run fn with that map call failing
    local real = world.Map[name]
    world.Map[name] = function() error("no " .. name) end
    local ok = pcall(fn, ...)
    world.Map[name] = real
    return ok
end
logs = {}
local ok1 = broken("IsPointInWagPunkArena", barrier, true)
local ok2 = broken("IsPointInWagPunkArena", barrier, true)
check(ok1 and ok2 and untouched(inside), "a failing arena call doesn't reach the game, nothing shut")
check(errors_logged() == 1, "it is logged, once")
barrier(false)
helper.arena_active:set(false)
barrier(true)
logs = {}
check(broken("GetWagPunkArenaCenterXZ", frame) and errors_logged() == 1, "the same when it fails while waiting for the arena's place")
barrier(false)
arena(0, 0)
barrier(true)
logs = {}
local add_tag = mainland.AddTag
mainland.AddTag = function() error("no AddTag") end
check(pcall(barrier, false) and errors_logged() == 1 and untouched(inside) and untouched(far_end),
    "a wormhole that fails to open is logged, the others open")
mainland.AddTag = add_tag
check(not untouched(mainland), "(the one that failed is still shut)")
barrier(false)
check(untouched(mainland) and takes_item(mainland) and on_map(mainland), "it opens the next time the barrier is found down")
-- one that opened halfway (its tag and icon back, then an error) is shut again by the next fight
barrier(true)
mainland.components.trader.Enable = function() error("no Enable") end
barrier(false)
mainland.components.trader.Enable = nil
check(mainland:HasTag("wormhole") and on_map(mainland) and not takes_item(mainland), "(a wormhole opened halfway)")
barrier(true)
check(shut(mainland) and not on_map(mainland), "it is shut again whole when the next fight starts")
barrier(false)
check(untouched(mainland) and takes_item(mainland) and on_map(mainland), "and opens whole after it")

-- the mod's own check on a map jump fails: the game's function still runs
barrier(true)
logs, jumps = {}, 0
other.prefab = nil
setmetatable(other, { __index = function(_, k) if k == "prefab" then error("no prefab") end end })
local ran, went = pcall(other.components.teleporter.UseTemporaryExit, other.components.teleporter, {}, other)
check(ran and went == true and jumps == 1 and errors_logged() == 1, "a map jump goes through when the mod's own check fails")
barrier(false)

print(failed == 0 and "all checks pass" or (failed .. " checks failed"))
os.exit(failed == 0 and 0 or 1)
