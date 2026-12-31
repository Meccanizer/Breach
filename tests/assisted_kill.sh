#!/usr/bin/env bash
# Run from the project root after importing game/.
set -eu
folder=$(mktemp -d)
echo "Logs in $folder"
pids=()
for peer in host helper defender; do
    XDG_DATA_HOME="$folder/$peer" timeout 100 godot --headless --path game --script ../tests/assisted_kill.gd -- "$peer" "$folder" >"$folder/$peer.log" 2>&1 &
    pids+=("$!")
    if [[ $peer == host ]]; then
        for attempt in {1..100}; do
            [[ -s "$folder/hostcode" ]] && break
            sleep 0.1
        done
        [[ -s "$folder/hostcode" ]] || { cat "$folder/host.log"; exit 1; }
    fi
done
status=0
for pid in "${pids[@]}"; do
    wait "$pid" || status=1
done
for log in "$folder"/*.log; do
    grep ' sees ' "$log" || status=1
    grep 'assisted kill passed' "$log" || status=1
    if grep -E 'SCRIPT ERROR|^ERROR:' "$log"; then status=1; fi
done
exit "$status"
