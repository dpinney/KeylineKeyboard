#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
export CLANG_MODULE_CACHE_PATH="$d/modules"
swiftc --version
swiftc -O Shared/Engine.swift Shared/Catalog.swift Tests/main.swift -o "$d/check"
"$d/check"
swiftc -parse Shared/*.swift App/*.swift
swiftc -parse Shared/*.swift Keyboard/*.swift
printf '%s\n' fs '#1' /reset /save\ Amber amber '#1' /clear amber /quit | sh ./demo.sh > "$d/session"
grep -Fq 'Draft [Ahttps://example.invalid/drive/feeder.pdf|B]' "$d/session"
grep -Fq 'Draft [AAmber|B]' "$d/session"
test "$(tail -n 1 "$d/session")" = 'Draft [AAmber|B]'
echo 'PASS terminal insertion and clip session'
