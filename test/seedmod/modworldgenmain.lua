-- worldgen_main.lua seeds the generator from the global SEED right after the mods load
-- (SetWorldGenSeed(SEED)); the game sets SEED from the clock, this sets it from the option.
local seed = GetModConfigData("seed")
if seed and seed > 0 and GLOBAL.rawget(GLOBAL, "SetWorldGenSeed") then
    GLOBAL.SEED = seed
    print("[WorldLayout] test: seed forced to " .. seed)
end
