-- While the game runs (modworldgenmain.lua and land.lua act only when a world is generated).
--
-- Scaredy wormhole: Wagstaff's Celestial Scion fight holds its players inside an arena built on
-- Pearl's old island, and the rare island wormhole (land.lua) can stand there. The game keeps
-- blink staffs, Wortox and the like from crossing the arena's barrier, but not wormholes. So
-- while the barrier is up, a wormhole inside the arena or within NEAR of its wall shuts, and so
-- does the wormhole it leads to: nobody jumps out, nobody pops in. Both open again when the
-- barrier comes down (the boss beaten, or the fight reset). Shutting uses only what a wormhole
-- already does: it closes like a wormhole with nobody near and offers no Jump In, takes no items
-- and can't be picked on Winona's map.
--
-- The game's facts are in RESEARCH.md ("Scion fight").

if not GetModConfigData("arena_wormhole") then
    return
end

local G = GLOBAL

local NEAR = 4      -- units past the arena's wall: a player jumps in from about 1.7 units from its centre, so 4 is ample
local REACH = 42    -- units from the arena's centre that hold all of it plus NEAR (its widest corner is 28 by 20)
local RETRIES = 30  -- frames to wait for the arena's place on load

local shut = {}     -- wormholes this file shut, to open again: what each had on before (see close)

-- The game's functions used here can change in an update. An error is logged, the same one only
-- once, and the game goes on as if this file weren't there.
local logged = {}
local function try(fn, ...)
    local ok, res = G.pcall(fn, ...)
    if ok then
        return res
    end
    res = tostring(res)
    if not logged[res] then
        logged[res] = true
        print("[WorldLayout] Scion fight: error: " .. res)
    end
end

local function where(w)
    local x, _, z = w.Transform:GetWorldPosition()
    return string.format("(%d, %d)", x, z)
end

-- Takes a shut wormhole's icon off Winona's map: her map offers the jump only near an icon with
-- this tag. A wormhole makes its icon a frame after it is made itself (prefabs/wormhole.lua), which
-- on a save loaded mid-fight can be after it was shut, and of two tasks due the same frame either
-- can run first: so this looks again each frame until the icon is there.
local function hide_icon(w, was, tries)
    if shut[w] ~= was then
        return
    end
    local icon = w.hiddenglobalicon
    if icon == nil then
        if tries < RETRIES then
            w:DoTaskInTime(0, function() try(hide_icon, w, was, tries + 1) end)
        end
    elseif icon:HasTag("wormholetrackericon") then
        icon:RemoveTag("wormholetrackericon")
        was.icon = true
    end
end

local function close(w)
    local tp = w.components.teleporter
    if tp == nil then
        return
    end
    -- What it had on before is kept, to turn on again only that. One that something else had
    -- already disabled keeps that state afterwards, but loses the tag all the same: the map jump
    -- doesn't look at whether its exit is enabled. Same for its trader. One that failed to open
    -- after the last fight still has its record, and is shut again with it.
    local trader = w.components.trader
    local was = shut[w]
    if was == nil then
        was = { enabled = tp:GetEnabled(), trader = trader ~= nil and trader.enabled, icon = false }
        shut[w] = was
    end
    w:RemoveTag("wormhole")         -- Winona's map jump picks its exit among the entities with this tag
    hide_icon(w, was, 0)
    if was.trader then
        trader:Disable()            -- it would take an item, fail to send it and drop it
    end
    if was.enabled then
        tp:SetEnabled(false)        -- drops the "teleporter" tag: no Jump In, and coming near no longer opens it
        if w.sg ~= nil and w.sg:HasStateTag("open") then
            w.sg:GoToState("closing")
        end
    end
end

local function open(w, was)
    w:AddTag("wormhole")
    local icon = w.hiddenglobalicon
    if was.icon and icon ~= nil and icon:IsValid() then
        icon:AddTag("wormholetrackericon")
    end
    if was.trader then
        w.components.trader:Enable()
    end
    if was.enabled then
        w.components.teleporter:SetEnabled(true)
        -- it opens when a player comes near; one already standing there wouldn't trigger that
        if w.components.playerprox ~= nil and w.components.playerprox:IsPlayerClose() and not w.sg:HasStateTag("open") then
            w.sg:GoToState("opening")
        end
    end
    return true
end

-- A map jump whose exit was picked just before the barrier went up still has that exit in hand
-- when its animation ends (SGwilson), and Teleporter:UseTemporaryExit asks nothing of the exit.
-- A player still walking to the entrance when the barrier goes up finds no exit where they picked
-- one, and the game then uses the entrance itself (DoCharlieResidueMapAction): out where they went
-- in, for 15 sanity. Refused here, both hop back out where they jumped in, no sanity lost.
local function refused(entrance, exit)
    if exit == nil then
        return false
    end
    if shut[exit] ~= nil then
        return true
    end
    if exit == entrance and exit.prefab == "wormhole" then
        for _ in pairs(shut) do     -- any wormhole shut at all
            return true
        end
    end
    return false
end

local Teleporter = G.require("components/teleporter")
local use_exit = Teleporter.UseTemporaryExit
Teleporter.UseTemporaryExit = function(self, doer, exit, ...)
    if try(refused, self.inst, exit) then
        return false
    end
    return use_exit(self, doer, exit, ...)
end

local refresh
local function safe_refresh(world, tries)
    try(refresh, world, tries)
end

refresh = function(world, tries)
    local map = world.Map
    if not map:IsWagPunkArenaBarrierUp() then
        -- One that fails to open doesn't keep the others shut. It stays in the list, with what it
        -- had on before, and is tried again the next time the barrier is found down.
        local n = 0
        for w, was in pairs(shut) do
            if not w:IsValid() then
                shut[w] = nil
            elseif try(open, w, was) then
                shut[w] = nil
                n = n + 1
            end
        end
        if n > 0 then
            print(string.format("[WorldLayout] Scion fight over: %d wormholes open again", n))
        end
        return
    end

    -- On load the barrier's flag can be set before the arena's floor marker gives the arena its
    -- place: both wait a frame for the world's network, and the manager asks first. So wait for it.
    local cx, cz = map:GetWagPunkArenaCenterXZ()
    if cx == nil then
        if tries < RETRIES then
            world:DoTaskInTime(0, safe_refresh, tries + 1)
        else
            print("[WorldLayout] Scion fight: the arena has no place, wormholes left as they are")
        end
        return
    end

    for _, w in ipairs(G.TheSim:FindEntities(cx, 0, cz, REACH, { "wormhole" })) do
        local x, _, z = w.Transform:GetWorldPosition()
        if w.prefab == "wormhole" and w.components.teleporter ~= nil
            and (map:IsPointInWagPunkArena(x, 0, z) or map:IsXZWithThicknessInWagPunkArena(x, z, NEAR)) then
            local other = w.components.teleporter:GetTarget()
            close(w)
            if other ~= nil and other:IsValid() and other.prefab == "wormhole" then
                close(other)
            end
            print(string.format("[WorldLayout] Scion fight: wormhole at %s shut, and its other end at %s",
                where(w), other ~= nil and other:IsValid() and where(other) or "none"))
        end
    end
end

-- Forest only: caves have no arena, and their tentacle pillars are teleporters too.
AddPrefabPostInit("forest", function(world)
    if not world.ismastersim then
        return
    end
    world:ListenForEvent("ms_wagpunk_barrier_isactive", function(inst) safe_refresh(inst, 0) end)
end)
