#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")/.."
folder=$(mktemp -d)
echo "Peer logs in $folder"
run_peer() {
    XDG_DATA_HOME="$folder/$1" timeout 75 "${GODOT:-godot}" --headless --path game \
        --script ../tests/breach_match_checks.gd -- "$1" "$folder/invite" >"$folder/$1.log" 2>&1
}
run_peer host &
server=$!
for attempt in {1..200}; do
    if [[ -s "$folder/invite" ]]; then break; fi
    sleep 0.05
done
[[ -s "$folder/invite" ]] || { cat "$folder/host.log"; exit 1; }
status=0
run_peer guest || status=1
wait "$server" || status=1
for peer in host guest; do
    cat "$folder/$peer.log"
    grep -q "^$peer destruction checks passed" "$folder/$peer.log" || status=1
    if grep -q 'SCRIPT ERROR\|^ERROR:' "$folder/$peer.log"; then status=1; fi
done
exit "$status"
