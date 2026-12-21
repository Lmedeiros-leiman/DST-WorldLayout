-- arena_wormhole_offline.lua: run modmain.lua's scaredy wormhole outside the game and check it.
--   lua5.1 test/arena_wormhole_offline.lua [game scripts folder, default ~/.cache/dsttest/scripts]
-- The game's own class.lua, components/teleporter.lua and components/wagpunk_floor_helper.lua (the
-- arena's shape) are loaded from the scripts folder; the world, the map calls (copied from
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
    return w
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
local function load_modmain()
    postinits = {}
    local chunk = assert(loadfile("modmain.lua"))
    setfenv(chunk, {
        pairs = pairs, ipairs = ipairs, print = print, math = math, table = table, type = type,
        string = string, tostring = tostring, require = require, Class = Class,
        GLOBAL = { require = function(name) assert(name == "components/teleporter", name); return Teleporter end,
            TheSim = { FindEntities = function(_, x, _, z, r, must)
            local out = {}
            for _, e in ipairs(ents) do
                local ex, _, ez = e.Transform:GetWorldPosition()
                local ok = (ex - x) ^ 2 + (ez - z) ^ 2 <= r * r
                for _, t in ipairs(must or {}) do ok = ok and e:HasTag(t) end
                if ok then out[#out + 1] = e end
            end
            return out
        end } },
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

-- the fight ends
inside.sg:GoToState("idle")
barrier(false)
check(untouched(inside) and untouched(mainland) and untouched(by_wall) and untouched(far_end) and untouched(idle_end),
    "all open again")
check(inside.sg.state == "opening" and mainland.sg.state == "idle", "the one with a player beside it opens, the other stays idle")
check(not idle.components.teleporter.enabled and idle:HasTag("wormhole"), "the disabled wormhole stays disabled and has its tag back")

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

-- an arena that never gets a place: it gives up
helper.arena_active:set(false)
barrier(true)
for _ = 1, 40 do frame() end
check(#queue == 0 and untouched(inside), "no arena place: gives up after a while, nothing shut")
barrier(false)

print(failed == 0 and "all checks pass" or (failed .. " checks failed"))
os.exit(failed == 0 and 0 or 1)
