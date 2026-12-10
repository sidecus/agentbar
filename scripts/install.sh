#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
source_app="$PWD/dist/AgentBar.app"
destination="/Applications/AgentBar.app"
staging="/Applications/.AgentBar.install"
previous="$staging/previous.app"
app_installed=false

if [[ ! -x "$source_app/Contents/MacOS/AgentBar" ]]; then
    printf 'Build AgentBar first with %q\n' "$PWD/scripts/build.sh" >&2
    exit 1
fi

if ! mkdir -m 700 "$staging"; then
    printf 'Could not stage the install. Check write access to /Applications and whether another install is in progress.\n' >&2
    exit 1
fi

cleanup() {
    if [[ "$app_installed" == false && -e "$previous" ]]; then
        if [[ -e "$destination" || -L "$destination" ]] || ! mv "$previous" "$destination"; then
            printf 'The previous AgentBar app is available at %s\n' "$previous" >&2
            return
        fi
    fi
    rm -rf -- "$staging"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

ditto "$source_app" "$staging/AgentBar.app"
codesign --verify --strict "$staging/AgentBar.app"

if [[ -e "$destination" || -L "$destination" ]]; then
    bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$destination/Contents/Info.plist" 2>/dev/null) || bundle_id=''
    if [[ -L "$destination" || "$bundle_id" != dev.agentbar.AgentBar ]]; then
        printf 'Could not replace %s because it is not an AgentBar app bundle.\n' "$destination" >&2
        exit 1
    fi
    mv "$destination" "$previous"
fi

mv "$staging/AgentBar.app" "$destination"
app_installed=true

executable="$destination/Contents/MacOS/AgentBar"
if ! "$executable" install-hooks; then
    printf 'AgentBar is installed. After fixing the hook setup error, retry with %q install-hooks.\n' "$executable" >&2
    exit 1
fi

printf 'Installed %s\n' "$destination"
