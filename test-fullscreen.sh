#!/bin/bash
# Starts two isolated test apps in the logged-in GUI session. No production note access.
set -eu
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/.module-cache"
mkdir -p .fullscreen-test
dir=$(mktemp -d "$PWD/.fullscreen-test/trial.XXXXXX")
for name in Host Probe; do
    plist="$dir/$name.app/Contents/Info.plist"
    mkdir -p "$dir/$name.app/Contents/MacOS"
    cp Info.plist "$plist"
    plutil -replace CFBundleExecutable -string "$name" "$plist"
    plutil -replace CFBundleIdentifier -string "local.phil.NoteFloatTest$name" "$plist"
    plutil -replace CFBundleName -string "NoteFloatTest$name" "$plist"
    plutil -remove CFBundleIconFile "$plist"
done
swiftc -parse-as-library Tests/Fullscreen/Host.swift -o "$dir/Host.app/Contents/MacOS/Host"
swiftc -O -D FULLSCREEN_TEST Model.swift Views.swift main.swift Tests/Fullscreen/Probe.swift -o "$dir/Probe.app/Contents/MacOS/Probe"
for name in Host Probe; do codesign -f -s - "$dir/$name.app"; done
"$dir/Probe.app/Contents/MacOS/Probe"
test -f "$dir/pass"
