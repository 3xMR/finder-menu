#!/bin/bash
# Query the installed app via Launch Services, without requesting permissions.
set -euo pipefail
app="${DEST:-$HOME/Applications}/Finder Menu.app"
result=$(mktemp)
trap 'rm -f "$result"' EXIT
open -n -g --stdout "$result" "$app" --args --accessibility-status
# A fast status query can exit before open -W starts waiting for it.
for _ in {1..100}; do
    if grep -qxE '(not )?granted' "$result"; then
        cat "$result"
        grep -qx granted "$result"
        exit $?
    fi
    sleep 0.1
done
echo "The installed app did not return an Accessibility status." >&2
exit 2
