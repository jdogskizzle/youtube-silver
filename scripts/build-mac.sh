#!/bin/bash
# Builds dist/Silver.app. Signs it for other Macs if DEVELOPER_ID and TEAM_ID
# are set, and lets it update itself if UPDATE_KEY and UPDATE_FEED are. With
# PROFILE, the name of an installed provisioning profile, it also gets iCloud.
# usage: build-mac.sh VERSION BUILD
set -euo pipefail

settings=(MARKETING_VERSION="$1" CURRENT_PROJECT_VERSION="$2")
if [ -n "${UPDATE_KEY:-}" ]; then
  public=$(printf '%s\n' "$UPDATE_KEY" | swift "$(dirname "$0")/update-key.swift")
  settings+=(UPDATE_FEED="$UPDATE_FEED" UPDATE_PUBLIC_KEY="$public")
fi
if [ -n "${DEVELOPER_ID:-}" ]; then
  settings+=(CODE_SIGN_IDENTITY="$DEVELOPER_ID" DEVELOPMENT_TEAM="$TEAM_ID"
    ENABLE_HARDENED_RUNTIME=YES OTHER_CODE_SIGN_FLAGS=--timestamp)
fi
if [ -n "${PROFILE:-}" ]; then
  settings+=(PROVISIONING_PROFILE_SPECIFIER="$PROFILE" CODE_SIGN_ENTITLEMENTS=.github/iCloud.entitlements
    CLOUD_CONTAINER=iCloud.com.jdogskizzle.silver)
fi

xcodebuild archive -project Silver.xcodeproj -scheme SilverMac -configuration Release \
  -destination 'generic/platform=macOS' -archivePath SilverMac.xcarchive -derivedDataPath build \
  "${settings[@]}"

rm -rf dist && mkdir dist
if [ -n "${DEVELOPER_ID:-}" ]; then
  # Exporting also signs the updater's own helpers.
  options=$(mktemp)
  plutil -create xml1 "$options"
  plutil -insert method -string developer-id "$options"
  plutil -insert signingStyle -string manual "$options"
  plutil -insert signingCertificate -string "Developer ID Application" "$options"
  plutil -insert teamID -string "$TEAM_ID" "$options"
  if [ -n "${PROFILE:-}" ]; then
    plutil -insert iCloudContainerEnvironment -string Production "$options"
    plutil -insert provisioningProfiles -json "{\"com.jdogskizzle.silver.mac\":\"$PROFILE\"}" "$options"
  fi
  xcodebuild -exportArchive -archivePath SilverMac.xcarchive -exportOptionsPlist "$options" -exportPath dist
else
  ditto SilverMac.xcarchive/Products/Applications/Silver.app dist/Silver.app
fi
codesign --verify --deep --strict dist/Silver.app
