-- save2json.lua <save file>: prints the parts of a DST save that world.py needs, as JSON.
-- A save is a Lua chunk (with a trailing NUL byte) that returns the save table.
local fh = assert(io.open(arg[1], "rb"))
local src = fh:read("*a"):gsub("%z", "")
fh:close()
-- A save is code. Refuse precompiled chunks and run it with no globals, so a save from someone else
-- cannot reach io, os or anything else.
assert(src:byte(1) ~= 27, "not a text save")
local chunk = assert(loadstring(src))
setfenv(chunk, {})
local save = chunk()
assert(type(save) == "table" and type(save.map) == "table" and type(save.ents) == "table", "not a world save")

local function str(s)
  return '"' .. s:gsub('[%c"\\]', function(c)
    if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
    return string.format("\\u%04x", c:byte())
  end) .. '"'
end
local function num(n)
  if n ~= n or n == math.huge or n == -math.huge then return "null" end
  return string.format("%.14g", n)
end
local function enc(v)   -- arrays (1..n) become JSON arrays, other tables objects
  local t = type(v)
  if t == "number" then return num(v) end
  if t == "string" then return str(v) end
  if t == "boolean" then return tostring(v) end
  if t ~= "table" then return "null" end
  local n = #v
  local parts = {}
  if n > 0 or next(v) == nil then
    for i = 1, n do parts[i] = enc(v[i]) end
    return "[" .. table.concat(parts, ",") .. "]"
  end
  for k, x in pairs(v) do parts[#parts + 1] = str(tostring(k)) .. ":" .. enc(x) end
  return "{" .. table.concat(parts, ",") .. "}"
end

local map, topo = save.map, save.map.topology
local nodes = {}
for i, n in ipairs(topo.nodes) do
  nodes[i] = { x = n.x, y = n.y, cent = n.cent, area = n.area, type = n.type, tags = n.tags or {} }
end
local edges = {}
for i, e in ipairs(topo.edges) do edges[i] = { e.n1, e.n2 } end
local ents = {}
for prefab, list in pairs(save.ents) do
  local out = {}
  for i, e in ipairs(list) do
    local target = type(e.data) == "table" and type(e.data.teleporter) == "table" and e.data.teleporter.target or nil
    out[i] = { e.x or 0, e.z or 0, e.id or 0, target or 0 }
  end
  ents[prefab] = out
end
local mods = {}
for name, m in pairs(type(save.mods) == "table" and save.mods or {}) do
  if type(m) == "table" and m.active ~= false then mods[#mods + 1] = tostring(name) end
end
table.sort(mods)
io.write(enc({
  width = map.width, height = map.height, tiles = map.tiles, nodeidtilemap = map.nodeidtilemap,
  world_tile_map = map.world_tile_map, roads = map.roads or {},
  ids = topo.ids, story_depths = topo.story_depths, nodes = nodes, edges = edges,
  ents = ents, seed = save.meta and save.meta.seed or 0, mods = mods,
}), "\n")
