#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -f "$tmp/check" "$tmp/Account.swift"; rmdir "$tmp"' EXIT
{ echo 'import Foundation'; sed -n '/^@MainActor extension Player/,$p' Sources/Account.swift; } > "$tmp/Account.swift"
swiftc "$tmp/Account.swift" Tests/Likes.swift -o "$tmp/check"
"$tmp/check"