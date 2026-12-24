#!/bin/bash
# gen.sh <cluster> <count>: generate <count> worlds on a local dedicated server and keep, per world,
# the filtered server log (<tag>_log.txt) and the save (<tag>_save.lua) in $DST_TEST/out.
#
# $DST_TEST (default ~/.cache/dsttest) holds: server/ (dedicated server install, this mod linked or
# copied as server/mods/worldlayout), data/DoNotStarveTogether/<cluster>/ (an offline cluster
# whose modoverrides enable worldlayout with debug_map = true), and lib/ (extra shared libraries,
# for example libcurl-gnutls, added to LD_LIBRARY_PATH). LAN-only clusters must use server ports
# 10998 to 11018; give each cluster its own port to run several at once.
# Test clusters (not in the repo, under $DST_TEST/data/DoNotStarveTogether): P1-P4 medium world,
# default settings, all options on; R1 ocean_pieces=false, minor_waterlogged=4 (extras only);
# R2 small world_size, all options on, minor_waterlogged=4; W1 as P1 with island_wormhole=100.
# L1 the live server's cluster/Master/worldgenoverride.lua (touchstone = "mostly") with Uncompromising
# Mode (Workshop 2039181790) and this mod's defaults, port 11007; expect several attempts per world.
# The same world twice: link test/seedmod as server/mods/<name> and enable it in the cluster's modoverrides
# with configuration_options = { seed = <n> }. Two runs with one seed give the same world up to the first
# step whose options differ, when the first attempt succeeds (a retry starts from another random state).
# Each world starts with no server log; the one from the run before is kept as server_log.txt.prev.
# Exits nonzero if any world timed out (no "Sim paused" within 240 s), logged a LUA ERROR or left no save.
T=${DST_TEST:-$HOME/.cache/dsttest}; C=$1; n=$2
stop() {  # SIGTERM this cluster's server, SIGKILL it after 30 s
  pkill -f -- "-cluster $C -shard Master" 2>/dev/null
  for _ in $(seq 1 30); do pgrep -f -- "-cluster $C -shard Master" >/dev/null || return 0; sleep 1; done
  pkill -9 -f -- "-cluster $C -shard Master" 2>/dev/null; sleep 1
}
mkdir -p "$T/out"; fail=0
for k in $(seq 1 "$n"); do
  stop
  rm -rf "$T/data/DoNotStarveTogether/$C/Master/save"
  L=$T/data/DoNotStarveTogether/$C/Master/server_log.txt
  [ -e "$L" ] && mv -f "$L" "$L.prev"  # else its "Sim paused" would end the wait below at once
  : > "$L"
  ( cd "$T/server/bin64" && LD_LIBRARY_PATH=$T/lib/usr/lib exec ./dontstarve_dedicated_server_nullrenderer_x64 \
      -persistent_storage_root "$T/data" -conf_dir DoNotStarveTogether -cluster "$C" -shard Master >/dev/null 2>&1 ) &
  pid=$!
  for _ in $(seq 1 240); do sleep 1; grep -q "Sim paused\|LUA ERROR" "$L" 2>/dev/null && break; done
  # the server can outlive a plain kill of the subshell; stop it by its command line so the
  # next world (or another run on this cluster) finds the ports free
  kill $pid 2>/dev/null; stop; wait $pid 2>/dev/null
  tag=$(date +%s)_${C}_$k
  grep -aE "GWGT|WorldLayout|PANIC|LUA ERROR|Placed .* ocean set pieces|seed:|missing required" "$L" > "$T/out/${tag}_log.txt"
  sess=$(ls -d "$T/data/DoNotStarveTogether/$C/Master/save/session/"* 2>/dev/null | head -1)
  [ -n "$sess" ] && cp "$sess/0000000002" "$T/out/${tag}_save.lua" || { echo "$C $k $tag NO SAVE"; fail=1; }
  seed=$(grep -aom1 "seed: *[0-9]*" "$L")
  echo "$C $k $tag ${seed:-seed: ?} $(grep -ac "WorldLayout" "$L") layout lines"
  grep -aq "Sim paused\|LUA ERROR" "$L" || { echo "$C $k $tag TIMEOUT"; fail=1; }
  grep -aq "LUA ERROR" "$L" && { echo "$C $k $tag LUA ERROR"; fail=1; }
done
exit $fail
