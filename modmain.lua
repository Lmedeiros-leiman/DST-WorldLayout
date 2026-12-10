-- The engine builds the server listing's mod list by calling the global
-- GetEnabledModsModInfoDetails() (scripts/mods.lua). Drop this mod's entry.
if GetModConfigData("hide_from_server_list") then
    local G = GLOBAL
    local own_name = modname
    local original = G.GetEnabledModsModInfoDetails

    G.GetEnabledModsModInfoDetails = function(...)
        local details = original(...)
        for i = #details, 1, -1 do
            if details[i].name == own_name then
                table.remove(details, i)
            end
        end
        return details
    end
end
