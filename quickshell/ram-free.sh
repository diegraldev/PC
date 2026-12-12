#!/usr/bin/env bash
# "Liberar RAM" for the Quickshell Monitor panel.
#
# Why RAM stays high after closing apps: page cache plus cold anonymous
# pages retained by still-running background processes. This reclaims both
# from the USER's own cgroup -- no root needed (memory.reclaim is writable
# by the user in the delegated user.slice):
#   1. plain memory.reclaim: drops reclaimable page cache (up to 2 GiB)
#   2. memory.reclaim with swappiness=200 (this operation only): swaps
#      cold anonymous pages to zram instead of keeping them resident
#      (up to 2 GiB)
# Only the caller's user slice is affected; other users/system are not
# touched. Prints the MiB gained in MemAvailable (what the panel's RAM %
# is derived from).
set -u

UID_NUM="$(id -u)"
CG="/sys/fs/cgroup/user.slice/user-${UID_NUM}.slice/user@${UID_NUM}.service/memory.reclaim"
[ -w "$CG" ] || { echo 0; exit 1; }

avail_kb() { awk '/^MemAvailable:/{print $2}' /proc/meminfo; }
before="$(avail_kb)"

echo 2147483648 >"$CG" 2>/dev/null || true
echo "2147483648 swappiness=200" >"$CG" 2>/dev/null || true

after="$(avail_kb)"
echo $(( (after - before) / 1024 ))
