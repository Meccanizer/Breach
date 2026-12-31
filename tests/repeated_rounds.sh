#!/usr/bin/env bash
# Run from the project root. Keep each peer's logs and settings separate.
set -eu
run=$(mktemp -d)
echo "Peer logs in $run"
pids=()
for peer in host a b; do
    display=(--headless)
    if [[ $peer == a && ${1:-} == --windowed-guest ]]; then
        display=(--audio-driver Dummy --resolution 800x450)
    fi
    XDG_DATA_HOME="$run/$peer" timeout 300 godot "${display[@]}" --path game --script ../tests/repeated_rounds.gd -- "$peer" "$run" --trace-controls >"$run/$peer.log" 2>&1 &
    pids+=("$!")
    if [[ $peer == host ]]; then
        for attempt in {1..100}; do
            [[ -s "$run/host-0-code" ]] && break
            sleep 0.1
        done
        [[ -s "$run/host-0-code" ]] || { cat "$run/host.log"; exit 1; }
    fi
done
status=0
for pid in "${pids[@]}"; do
    wait "$pid" || status=1
done
for log in "$run"/*.log; do
    grep '^DONE .* failures=0$' "$log" || status=1
    if grep -m 10 -E 'SCRIPT ERROR|^ERROR:' "$log"; then status=1; fi
done
exit "$status"
