#!/bin/bash
set -euo pipefail
project_dir="$(cd -- "$(dirname -- "$0")" && pwd)"
test_dir="$(mktemp -d)"
trap 'rm -rf -- "$test_dir"' EXIT
xcrun swiftc -warnings-as-errors \
    "$project_dir/Sources/DictationMusicBridge/MusicControl.swift" \
    "$project_dir/Sources/DictationMusicBridge/DictationSession.swift" \
    "$project_dir/Tests/main.swift" -o "$test_dir/session-tests"
"$test_dir/session-tests"
xcrun swiftc -warnings-as-errors \
    "$project_dir/Sources/DictationMusicBridge/MusicControl.swift" \
    "$project_dir/Tests/MusicControlTests.swift" -o "$test_dir/music-tests"
"$test_dir/music-tests"
