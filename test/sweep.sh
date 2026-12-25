#!/bin/bash
# sweep.sh [options for land_offline.lua...]: runs test/land_offline.lua over every saved world in
# ~/.cache/dsttest/out that still has the game's own roads, JOBS at a time (6), and prints one line per world.
#
# A world generated with the mod's roads on has the mod's roads in its save. The harness reads a save's
# roads as the game's, so a joined run on such a save plans on top of a finished plan and proves nothing:
# those saves are left out (their log has "roads saved in place of the game's" or "roads: style").
# Example: test/sweep.sh style=joined seed=3
cd "$(dirname "$0")/.." || exit 1
out=${DST_OUT:-$HOME/.cache/dsttest/out}
one() {
    save=$1; shift
    tag=$(basename "$save" _save.lua)
    res=$(timeout 180 nice lua5.1 test/land_offline.lua "$save" "$@" 2>&1); rc=$?
    if [ $rc = 124 ]; then echo "FAIL $tag: not done in 180 seconds"
    elif echo "$res" | grep -q "^OK"; then echo "OK   $tag"
    else echo "FAIL $tag: $(echo "$res" | grep -a -m1 'FAIL\|error' | cut -c1-140)"; fi
}
export -f one
for save in "$out"/*_save.lua; do
    grep -aq "roads saved in place of the game's\|roads: style" "${save%_save.lua}_log.txt" 2>/dev/null || printf '%s\0' "$save"
done | xargs -0 -P "${JOBS:-6}" -I{} bash -c 'one "$@"' _ {} "$@" |
    awk '{ print; fflush(); n[$1]++ } END { printf "%d passed, %d failed\n", n["OK"], n["FAIL"]; exit n["FAIL"] > 0 || n["OK"] == 0 }'
