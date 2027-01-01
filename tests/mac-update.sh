#!/bin/bash
# Installs an old copy of the Mac app and checks that it replaces itself with a
# newer one, and that it refuses an update signed with the wrong key.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
export UPDATE_KEY=$(openssl rand -base64 32) UPDATE_FEED=http://localhost:8123/appcast.xml
scripts/build-mac.sh 0.0.1 1

# Only the version differs. Plain HTTP is allowed just for this test.
make() { # make BUILD FOLDER
  mkdir -p "$2"
  ditto dist/Silver.app "$2/Silver.app"
  local plist="$2/Silver.app/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "$1" "$plist"
  plutil -replace CFBundleShortVersionString -string "0.0.$1" "$plist"
  plutil -insert NSAppTransportSecurity -json '{"NSAllowsLocalNetworking":true}' "$plist"
  codesign --force --sign - "$2/Silver.app"
}
installed="$work/installed/Silver.app"
version() { plutil -extract CFBundleVersion raw "$installed/Contents/Info.plist"; }

try() { # try NAME — opens the installed copy, lets it look, then quits it
  defaults delete com.jdogskizzle.silver.mac 2>/dev/null || true
  open "$installed"
  for _ in $(seq 30); do
    sleep 1
    grep -q 'GET /Silver.zip' "$work/server.log" && break
  done
  sleep 30 # Unpacking and checking the update can be slow here.
  osascript -e 'tell application id "com.jdogskizzle.silver.mac" to quit'
  for _ in $(seq 40); do [ "$(version)" = 2 ] && break; sleep 1; done
  echo "$1: now at version $(version)"
}

mkdir "$work/site"
make 2 "$work/new"
scripts/make-update.sh "$work/new/Silver.app" "$work/site/Silver.zip"
(cd "$work/site" && exec python3 -u -m http.server 8123) > "$work/server.log" 2>&1 &
trap 'kill %1; cat "$work/server.log"' EXIT

make 1 "$work/installed"
UPDATE_KEY=$(openssl rand -base64 32) \
  scripts/make-appcast.sh "$work/site/Silver.zip" http://localhost:8123/Silver.zip 0.0.2 2 > "$work/site/appcast.xml"
try "Wrong key"
grep -q 'GET /Silver.zip' "$work/server.log" || { echo "It never looked for the update."; exit 1; }
[ "$(version)" = 1 ] || { echo "It installed an update with the wrong signature."; exit 1; }

: > "$work/server.log"
scripts/make-appcast.sh "$work/site/Silver.zip" http://localhost:8123/Silver.zip 0.0.2 2 > "$work/site/appcast.xml"
try "Right key"
if [ "$(version)" != 2 ]; then
  log show --last 3m --style compact --predicate 'subsystem CONTAINS "sparkle" OR process == "Autoupdate"' | tail -60
  echo "It did not update."
  exit 1
fi
codesign --verify --deep "$installed"
open "$installed"; sleep 5
pgrep -f "$installed" > /dev/null || { echo "The updated app does not open."; exit 1; }
echo "PASSED: updated itself and still opens"
