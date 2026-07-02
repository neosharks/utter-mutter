#!/usr/bin/env bash
#
# Build UtterMutter.app and package it into a drag-to-install DMG for release.
#
#   ./make_dmg.sh
#
# The DMG is NOT notarized (no Apple Developer account), so on another Mac the
# first launch needs a one-time unblock — see the README "Download" section.
set -euo pipefail
cd "$(dirname "$0")"

APP="UtterMutter.app"
DMG="UtterMutter.dmg"
VOL="UtterMutter"

# 1) Build the .app (release + signed).
./build_app.sh

# 2) Ad-hoc re-sign so the public artifact isn't tied to a personal cert.
#    (Downloaders unblock via Gatekeeper regardless; this just keeps it clean.)
codesign --force --options runtime --entitlements UtterMutter.entitlements --sign - "$APP"

# 3) Assemble a staging folder: the app + a shortcut to /Applications.
echo "▶︎ Packaging ${DMG}…"
STAGING="$(mktemp -d)"
cp -R "$APP" "$STAGING/"
ln -s /Applications "$STAGING/Applications"

# 4) Build a compressed DMG.
rm -f "$DMG"
hdiutil create -volname "$VOL" -srcfolder "$STAGING" -ov -format UDZO "$DMG" >/dev/null
rm -rf "$STAGING"

echo "✓ Built ./${DMG}  ($(du -h "$DMG" | cut -f1))"
echo "  Upload this to a GitHub Release as an asset named exactly: ${DMG}"
echo "  Then the link  <repo>/releases/latest/download/${DMG}  always points to it."
