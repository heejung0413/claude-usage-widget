#!/bin/bash
# Builds the app and installs it to /Applications, then starts it.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

if [ ! -f Config/Local.xcconfig ]; then
  echo "Config/Local.xcconfig is missing. Copy Config/Local.xcconfig.example and put your Apple team ID in it." >&2
  exit 1
fi

xcodegen generate
xcodebuild -project ClaudeUsage.xcodeproj -scheme ClaudeUsage -configuration Release \
  -derivedDataPath "$ROOT/build" build > "$ROOT/build.log" 2>&1 || {
  echo "Build failed. See build.log." >&2
  exit 1
}

pkill -x ClaudeUsage || true
sleep 1
rm -rf /Applications/ClaudeUsage.app
ditto "$ROOT/build/Build/Products/Release/ClaudeUsage.app" /Applications/ClaudeUsage.app
open /Applications/ClaudeUsage.app
echo "Installed /Applications/ClaudeUsage.app"
