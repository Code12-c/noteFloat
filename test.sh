#!/bin/bash
set -eu
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/.module-cache"
swiftc -D TEST -target arm64-apple-macosx14.0 Model.swift Views.swift Tests.swift Tests/Editor.swift main.swift -o .test-note
./.test-note
./.test-note --saved-newline
