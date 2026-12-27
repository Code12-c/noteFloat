#!/bin/bash
set -eu
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/.module-cache"
app=NoteFloat.app/Contents
mkdir -p "$app/MacOS" "$app/Resources"
cp Info.plist "$app/"
swiftc -O -target arm64-apple-macosx14.0 Model.swift Views.swift main.swift -o "$app/MacOS/NoteFloat"
if [[ ! -f "$app/Resources/NoteFloat.icns" || Icon.swift -nt "$app/Resources/NoteFloat.icns" ]]; then
    swift Icon.swift "$app/Resources/NoteFloat.icns"
fi
codesign --force --sign - NoteFloat.app
codesign --verify --strict NoteFloat.app
