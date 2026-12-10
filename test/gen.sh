#!/bin/bash
# gen.sh <cluster> <count>: generate <count> worlds on a local dedicated server and keep, per world,
# the filtered server log (<tag>_log.txt) and the save (<tag>_save.lua) in $DST_TEST/out.
#
# $DST_TEST (default ~/.cache/dsttest) holds: server/ (dedicated server install, this mod linked or
# copied as server/mods/worldlayout), data/DoNotStarveTogether/<cluster>/ (an offline cluster
# whose modoverrides enable worldlayout with debug_map = true), and lib/ (extra shared libraries,
# for example libcurl-gnutls, added to LD_LIBRARY_PATH). LAN-only clusters must use server ports
# 10998 to 11018; give each cluster its own port to run several at once.
T=${DST_TEST:-$HOME/.cache/dsttest}; C=$1; n=$2
mkdir -p "$T/out"
for k in $(seq 1 "$n"); do
  rm -rf "$T/data/DoNotStarveTogether/$C/Master/save"
  L=$T/data/DoNotStarveTogether/$C/Master/server_log.txt
  ( cd "$T/server/bin64" && LD_LIBRARY_PATH=$T/lib/usr/lib exec ./dontstarve_dedicated_server_nullrenderer_x64 \
      -persistent_storage_root "$T/data" -conf_dir DoNotStarveTogether -cluster "$C" -shard Master >/dev/null 2>&1 ) &
  pid=$!
  for _ in $(seq 1 240); do sleep 1; grep -q "Sim paused\|LUA ERROR" "$L" 2>/dev/null && break; done
  kill $pid 2>/dev/null; wait $pid 2>/dev/null
  tag=$(date +%s)_${C}_$k
  grep -aE "GWGT|WorldLayout|PANIC|LUA ERROR|Placed .* ocean set pieces|seed:|missing required" "$L" > "$T/out/${tag}_log.txt"
  sess=$(ls -d "$T/data/DoNotStarveTogether/$C/Master/save/session/"* 2>/dev/null | head -1)
  [ -n "$sess" ] && cp "$sess/0000000002" "$T/out/${tag}_save.lua"
  echo "$C $k $tag $(grep -ac "WorldLayout" "$L") layout lines"
done
