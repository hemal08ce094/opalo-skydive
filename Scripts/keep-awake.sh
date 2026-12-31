#!/bin/bash
# Keeps test iPhones awake by leaving a dark Opalo page open. Test builds only.
#   Scripts/keep-awake.sh            every connected iPhone with Opalo
#   Scripts/keep-awake.sh off        back to normal
#   Scripts/keep-awake.sh on UDID    one iPhone
# An iPhone that is already locked has to be unlocked by its owner first.
set -uo pipefail
want=YES; page="-page awake"
[ "${1:-on}" = off ] && { want=NO; page=""; }
shift || true
phones=("$@")
if [ ${#phones[@]} = 0 ]; then
  while read -r id; do phones+=("$id"); done < <(xcrun devicectl list devices 2>/dev/null | grep -E "iPhone" | grep -E "connected|available" | grep -v unavailable | grep -oE "[0-9A-F]{8}-[0-9A-F]{16}")
fi
for id in "${phones[@]}"; do (
  for try in 1 2 3; do
    out=$(xcrun devicectl device process launch --timeout 25 --terminate-existing --device "$id" -- com.hemal.skydive -keepAwake $want $page 2>&1)
    case "$out" in
      *"Launched application"*) echo "$id keepAwake $want"; exit 0;;
      *Locked*) echo "$id is locked. Unlock it, then run this again."; exit 1;;
    esac
    sleep 2
  done
  echo "$id could not be reached"
) & done
wait
