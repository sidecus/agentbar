#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
swift build -c release "$@"
bin_dir="$(swift build -c release --show-bin-path "$@")"
app="$PWD/dist/AgentBar.app"
install -d "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$bin_dir/AgentBar" "$app/Contents/MacOS/AgentBar"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
install -m 644 Resources/AgentBar.icns "$app/Contents/Resources/AgentBar.icns"
codesign --force --sign - "$app"
printf '%s\n' "$app"
