#!/bin/bash
# Checks a signed app (an .app folder, or an .ipa) carries Apple's push entitlement for the App Store:
# aps-environment = production, and no get-task-allow (a development build). Exits 1 if not.
# Used by .github/workflows/ios.yml on the archive and on the exported IPA, before it's uploaded.
set -euo pipefail
target="$1"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
if [[ "$target" == *.ipa ]]; then
  unzip -q "$target" -d "$work/ipa"
  app=$(find "$work/ipa/Payload" -maxdepth 1 -name '*.app' | head -1)
else
  app="$target"
fi
if [ -z "$app" ] || [ ! -d "$app" ]; then
  echo "::error::No app found in $target"
  exit 1
fi
codesign -d --entitlements :- "$app" > "$work/entitlements.plist" 2>/dev/null || true
aps=$(/usr/libexec/PlistBuddy -c "Print :aps-environment" "$work/entitlements.plist" 2>/dev/null || true)
debug=$(/usr/libexec/PlistBuddy -c "Print :get-task-allow" "$work/entitlements.plist" 2>/dev/null || true)
if [ "$aps" != "production" ]; then
  echo "::error::$(basename "$target") has aps-environment '${aps}', not 'production': push reminders wouldn't work"
  exit 1
fi
if [ "$debug" = "true" ]; then
  echo "::error::$(basename "$target") is a development build (get-task-allow)"
  exit 1
fi
echo "$(basename "$target"): aps-environment = production"
