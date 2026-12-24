name = "World Layout test: fixed seed"
description = "Test helper: generate the world from a given seed, so one world can be generated twice with different options."
author = "Frytura"
version = "0.0.1"

api_version = 10
dst_compatible = true
all_clients_require_mod = false
client_only_mod = false
server_filter_tags = {}

-- set the seed in the cluster's modoverrides.lua: configuration_options = { seed = 101 }
configuration_options = {
    { name = "seed", label = "Seed", options = { { description = "The game's", data = 0 } }, default = 0 },
}
