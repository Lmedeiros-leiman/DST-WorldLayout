name = "Good World Gen tweaks"
description = "Server-side world generation tweaks. Players don't need to download anything."
author = "Frytura"
version = "0.1.0"

api_version = 10
dst_compatible = true
dont_starve_compatible = false
reign_of_giants_compatible = false

all_clients_require_mod = false
client_only_mod = false
server_filter_tags = {}

configuration_options = {
    {
        name = "ocean_pieces",
        label = "Ocean pieces near land",
        hover = "At world generation, move Moon Quay, Pearl's island, Crab King, the Giant Whirlpool, the Waterlogged forests and the salt ponds into bays and channels next to the mainland.",
        options = {
            { description = "Yes", data = true },
            { description = "No", data = false },
        },
        default = true,
    },
    {
        name = "giant_waterlogged",
        label = "One giant Waterlogged forest",
        hover = "Place the Waterlogged forests side by side, so they grow into one big forest, with kelp patches in its empty stretches. Needs \"Ocean pieces near land\".",
        options = {
            { description = "Yes", data = true },
            { description = "No", data = false },
        },
        default = true,
    },
    {
        name = "whirlpool_lunar",
        label = "Giant Whirlpool near Lunar Island",
        hover = "Place the Giant Whirlpool in the water around Lunar Island (falls back to the best bay when nothing fits there). Needs \"Ocean pieces near land\".",
        options = {
            { description = "Yes", data = true },
            { description = "No", data = false },
        },
        default = true,
    },
    {
        name = "ocean_extras",
        label = "Things in the open ocean",
        hover = "Fill the emptiest open ocean with vanilla pieces: sunken treasure, wrecks, salt ponds and barnacle patches.",
        options = {
            { description = "Yes", data = true },
            { description = "No", data = false },
        },
        default = true,
    },
    {
        name = "minor_waterlogged",
        label = "Small Waterlogged forests",
        hover = "Small Waterlogged forests out in the open sea, apart from the main one. Needs \"Things in the open ocean\".",
        options = {
            { description = "None", data = 0 },
            { description = "1", data = 1 },
            { description = "2", data = 2 },
            { description = "3", data = 3 },
            { description = "4", data = 4 },
        },
        default = 3,
    },
    {
        name = "debug_map",
        label = "Debug: tile map in the log",
        hover = "Print the generated tile map to the server log. For testing only.",
        options = {
            { description = "No", data = false },
            { description = "Yes", data = true },
        },
        default = false,
    },
    {
        name = "hide_from_server_list",
        label = "Hide from the server list",
        hover = "Leave this mod out of the mod list players see in the server browser.",
        options = {
            { description = "Yes", data = true },
            { description = "No", data = false },
        },
        default = true,
    },
}
