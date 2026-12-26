#!/usr/bin/env bash
# Builds the C++ tests and the Godot extension.
set -uo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/old
rm -f build/old/*.dll 2>/dev/null # fails for those still in use, which is fine
if ! .venv/Scripts/scons -Q -j12 > build/build.log 2>&1; then
    if grep -q "Access is denied\|LNK1104" build/build.log; then
        # a running game keeps the extension open; Windows still lets us move it out of the way
        for dll in game/bin/*.dll; do mv "$dll" "build/old/$(date +%s%N)_$(basename "$dll")"; done
        .venv/Scripts/scons -Q -j12 > build/build.log 2>&1 && exit 0
    fi
    grep -E "error|Error|denied" build/build.log | head -30
    echo "BUILD FAILED (build/build.log)"
    exit 1
fi
