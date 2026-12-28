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
        name = "island_shallows",
        label = "Shallows around the ocean islands",
        hover = "Redraw the water around Moon Quay and Pearl's island the way the game shades it around the mainland: shallow at the island, deeper further out, joined to the mainland's shallows where the two are close. Crab King's pool loses its straight sides and joins deeper water when some is near. Needs \"Ocean pieces near land\".",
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
        name = "wormhole_areas",
        label = "Wormhole areas",
        hover = "Replace the 8 randomly linked wormholes with 12 in four areas of the mainland. Every area has three wormholes, one to each of the other areas.",
        options = {
            { description = "Yes", data = true },
            { description = "No", data = false },
        },
        default = true,
    },
    {
        name = "island_wormhole",
        label = "Rare island wormhole",
        hover = "In a few worlds, one wormhole leads to Moon Quay, Pearl's island or Lunar Island instead of another area. Needs \"Wormhole areas\".",
        options = {
            { description = "Never", data = 0 },
            { description = "1 world in 100", data = 1 },
            { description = "Always", data = 100 },
        },
        default = 1,
    },
    {
        name = "tusk_overpopulation",
        label = "Rare MacTusk overpopulation",
        hover = "In a few worlds, every MacTusk camp becomes a village of five camps packed together, so a world with 3 camps has 15.",
        options = {
            { description = "Never", data = 0 },
            { description = "1 world in 100", data = 1 },
            { description = "Always", data = 100 },
        },
        default = 1,
    },
    {
        name = "arena_wormhole",
        label = "Wormhole shuts in the Scion fight",
        hover = "While Wagstaff's Celestial Scion fight holds players in its arena, a wormhole in or next to the arena shuts, and so does the one it leads to. Only the rare island wormhole on Pearl's island can stand there.",
        options = {
            { description = "Yes", data = true },
            { description = "No", data = false },
        },
        default = true,
    },
    {
        name = "spread_nests",
        label = "Goose nests spread out",
        hover = "Moose/Goose nests that crowd each other or a MacTusk camp move to parts of the mainland with no landmark, camp or nest, so every end of the map gets a reason to visit.",
        options = {
            { description = "Yes", data = true },
            { description = "No", data = false },
        },
        default = true,
    },
    {
        name = "swamp_zones",
        label = "Swamp zones",
        hover = "Rearrange the swamp's own things: marsh trees and spiky bushes along its edges, tentacles and reeds in the middle. Merm houses and spider dens stay where the game scattered them. Nothing is added or removed, and set pieces stay as they are.",
        options = {
            { description = "Yes", data = true },
            { description = "No", data = false },
        },
        default = true,
    },
    {
        name = "merm_city",
        label = "Merm city",
        hover = "In these worlds all the merm houses of the swamp stand close together in one place, like a pig village. A swamp with fewer than 4 houses has none. Needs \"Swamp zones\".",
        options = {
            { description = "Never", data = 0 },
            { description = "One world in three", data = 33 },
            { description = "Always", data = 100 },
        },
        default = 33,
    },
    {
        name = "killer_bees",
        label = "Killer bees to one side",
        hover = "The game puts the killer bee hives of the killer bee biome right at its entrance. In these worlds they are gathered in one corner of the biome instead, away from the way through, which keeps the bee hives and flowers. Nothing is added or removed.",
        options = {
            { description = "Never", data = 0 },
            { description = "Half of the worlds", data = 50 },
            { description = "Always", data = 100 },
        },
        default = 50,
    },
    {
        name = "tumbleweed_min",
        label = "Tumbleweed spawners, at least",
        hover = "The game scatters tumbleweed spawners over the Dragonfly's desert by chance, 2 to 16 a world, each keeping 4 to 7 tumbleweeds. A world with fewer than this gets more, in the same kinds of room. A world set to more, fewer or no tumbleweeds is left alone.",
        options = {
            { description = "The game's count", data = 0 },
            { description = "4", data = 4 },
            { description = "5", data = 5 },
            { description = "6", data = 6 },
            { description = "8", data = 8 },
        },
        default = 5,
    },
    {
        name = "roads",
        label = "Roads",
        hover = "How the world's roads are drawn. Plants standing on a road are removed, and areas the game keeps roads out of stay without, unless a road across is the only way to join two parts of the map.",
        options = {
            { description = "One of three", data = "mix", hover = "Each world gets one kind, picked by its seed: joined roads in 75 of 100, local roads in 15, the game's own roads in 10." },
            { description = "Joined", data = "joined", hover = "The game's loose roads joined up where the land allows, with a road to the spawn portal and towards each wormhole area. The main one, from the portal to the Pig King and on, is cobbled. Small loops are cut, and dead ends lead to a landmark, a sinkhole or a camp when one is near." },
            { description = "Local roads", data = "local", hover = "All of the game's roads, and 3 to 5 biomes that are easy to get around: cobbled roads to every landmark, way in and far corner of them. The biome of the spawn portal is always one." },
            { description = "The game's own", data = false },
        },
        default = "mix",
    },
    {
        name = "debug_map",
        label = "Debug: tile map in the log",
        hover = "Print the generated tile map, the tiles the island wormhole keeps off and the swamp's way through to the server log. For testing only.",
        options = {
            { description = "No", data = false },
            { description = "Yes", data = true },
        },
        default = false,
    },
}
