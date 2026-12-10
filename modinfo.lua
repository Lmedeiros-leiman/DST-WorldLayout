name = "Good World Gen tweaks"
description = "Server-side world generation tweaks. Players don't need to download anything."
author = "Lmedeiros-leiman"
version = "0.0.1"

api_version = 10
dst_compatible = true
dont_starve_compatible = false
reign_of_giants_compatible = false

all_clients_require_mod = false
client_only_mod = false
server_filter_tags = {}

configuration_options = {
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
