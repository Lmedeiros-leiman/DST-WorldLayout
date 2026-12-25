-- Dumps the surface rooms and tasks defined in the game scripts as TSV, for biomes.py.
-- usage: lua5.1 rooms.lua <game scripts dir>
local root = arg[1]
local magic; magic = setmetatable({}, {
  __index = function() return magic end, __call = function() return magic end,
  __concat = function() return "?" end, __add=function() return 0 end, __mul=function() return 0 end,
  __sub=function() return 0 end, __div=function() return 0 end, __lt=function() return false end, __le=function() return false end })
WORLD_TILES = setmetatable({}, { __index = function(_, k) return k end })
GROUND = WORLD_TILES
local rooms, tasks, order, torder = {}, {}, {}, {}
function AddRoom(name, data) rooms[name] = data; order[#order+1] = name end
function AddTask(name, data) tasks[name] = data; torder[#torder+1] = name end
function IsSpecialEventActive() return false end
SIZE_VARIATION = 3
function require() return magic end
local real = { math=math, table=table, string=string, pairs=pairs, ipairs=ipairs, type=type, tostring=tostring,
  tonumber=tonumber, unpack=unpack, next=next, print=function() end, select=select, pcall=pcall, error=error,
  setmetatable=setmetatable, getmetatable=getmetatable, rawget=rawget, rawset=rawset, assert=assert }
setmetatable(_G, { __index = function(_, k) return magic end })
local function run(f)
  local fn, err = loadfile(root .. "/" .. f); if not fn then io.stderr:write(err.."\n") return end
  local ok, e = pcall(fn); if not ok then io.stderr:write(f..": "..tostring(e).."\n") end
end
local roomfile = {}
for _, f in ipairs{"beefalo","bee","blockers","chess","DLCrooms","giants","graveyard","mandrake","merms","pigs","spider",
  "starts","tallbird","terrain_dirt","terrain_forest","terrain_grass","terrain_marsh","terrain_moonisland",
  "terrain_noise","terrain_rocky","terrain_savanna","walrus","wormhole"} do
  local before = #order
  run("map/rooms/forest/" .. f .. ".lua")
  for i = before + 1, #order do roomfile[order[i]] = f end
end
for _, f in ipairs{"forest","dst_tasks_forestworld","DLCtasks","moonisland_tasks"} do run("map/tasks/" .. f .. ".lua") end
local function val(v)
  if type(v) == "function" then
    local lo, hi = math.huge, -math.huge
    for _ = 1, 200 do local ok, r = pcall(v); if ok and type(r) == "number" then lo = math.min(lo, r); hi = math.max(hi, r) end end
    if lo == math.huge then return "?" end
    return lo == hi and tostring(lo) or (lo .. "-" .. hi)
  end
  if type(v) == "number" then return tostring(v) end
  if type(v) == "table" and type(rawget(v, "weight")) == "number" then return tostring(v.weight) end
  return "?"
end
local function kv(t)
  if type(t) ~= "table" or t == magic then return "" end
  local keys = {}
  for k in pairs(t) do if type(k) == "string" then keys[#keys+1] = k end end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do local s = val(t[k]); if s ~= "0" then out[#out+1] = k .. "=" .. s end end
  return table.concat(out, ",")
end
for _, n in ipairs(order) do
  local r = rooms[n]; local c = type(r.contents) == "table" and r.contents or {}
  local tags = (type(r.tags) == "table" and r.tags ~= magic) and table.concat(r.tags, ",") or ""
  print(table.concat({"ROOM", n, roomfile[n], (type(r.value) == "string" and r.value or "?"), tags, kv(c.countstaticlayouts), kv(c.countprefabs),
    val(c.distributepercent), kv(c.distributeprefabs)}, "\t"))
end
for _, n in ipairs(torder) do
  local t = tasks[n]
  print(table.concat({"TASK", n, kv(t.room_choices), tostring(t.room_bg), type(t.background_room)=="string" and t.background_room or "?"}, "\t"))
end
