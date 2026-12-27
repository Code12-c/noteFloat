#!/bin/bash
set -eu
cd "$(dirname "$0")"
mkdir -p .snapshots
NOTEFLOAT_SNAPSHOTS="$PWD/.snapshots" bash test.sh
