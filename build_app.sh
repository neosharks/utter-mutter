#!/usr/bin/env bash
#
# Build UtterMutter into a runnable, ad-hoc-signed UtterMutter.app bundle.
#
#   ./build_app.sh          # build the .app
#   ./build_app.sh --run    # build, then launch it
#
# Requires only the Swift toolchain (no full Xcode). Apple Silicon, macOS 14+.
set -euo pipefail

cd "$(dirname "$0")"

APP_NAME="UtterMutter"
BUNDLE_ID="com.uttermutter.app"
APP="${APP_NAME}.app"
CONFIG="release"

echo "▶︎ Building ${APP_NAME} (${CONFIG})… first build compiles FluidAudio and takes a few minutes."
swift build -c "${CONFIG}"

BIN_PATH="$(swift build -c "${CONFIG}" --show-bin-path)/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "✗ Built binary not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "▶︎ Assembling ${APP}…"
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BIN_PATH}" "${APP}/Contents/MacOS/${APP_NAME}"

# App icon (waveform). Generate on first build, then embed.
if [[ ! -f Icon/AppIcon.icns ]]; then
    echo "▶︎ Generating app icon…"
    ./make_icon.sh
fi
cp Icon/AppIcon.icns "${APP}/Contents/Resources/AppIcon.icns"

cat > "${APP}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>                <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>         <string>UtterMutter</string>
    <key>CFBundleIdentifier</key>          <string>${BUNDLE_ID}</string>
    <key>CFBundleExecutable</key>          <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>            <string>AppIcon</string>
    <key>CFBundlePackageType</key>         <string>APPL</string>
    <key>CFBundleShortVersionString</key>  <string>1.0</string>
    <key>CFBundleVersion</key>             <string>1</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>LSMinimumSystemVersion</key>      <string>14.0</string>
    <!-- Menu-bar-only agent: no Dock icon. -->
    <key>LSUIElement</key>                 <true/>
    <key>NSMicrophoneUsageDescription</key><string>UtterMutter transcribes your speech on-device.</string>
    <key>NSHumanReadableCopyright</key>    <string>Runs fully on-device. No audio or text leaves your Mac.</string>
</dict>
</plist>
PLIST

printf 'APPL????' > "${APP}/Contents/PkgInfo"

# Prefer a stable self-signed identity so macOS keeps Microphone + Accessibility
# grants across rebuilds; fall back to ad-hoc (grants reset every build).
SIGN_ID="-"
if security find-identity -p codesigning 2>/dev/null | grep -q "UtterMutter Local Signing"; then
    SIGN_ID="UtterMutter Local Signing"
    echo "▶︎ Code-signing with stable identity (permissions persist across rebuilds)…"
else
    echo "▶︎ Ad-hoc code-signing (run ./make_signing_cert.sh once so permissions persist)…"
fi
codesign --force --options runtime \
    --entitlements "${APP_NAME}.entitlements" \
    --sign "${SIGN_ID}" "${APP}"

codesign --verify --verbose "${APP}" 2>&1 | sed 's/^/   /' || true

echo ""
echo "✓ Built ./${APP}"
echo "  First launch: grant Microphone (prompt) + Accessibility"
echo "  (System Settings → Privacy & Security → Accessibility → enable UtterMutter), then relaunch."
echo ""
if [[ "${SIGN_ID}" == "-" ]]; then
    echo "  Note: ad-hoc signed — macOS may ask you to re-grant Accessibility/Mic"
    echo "  after each rebuild. Run ./make_signing_cert.sh once to stop that."
else
    echo "  Signed with a stable identity — permissions persist across rebuilds."
fi

if [[ "${1:-}" == "--run" ]]; then
    echo "▶︎ Launching…"
    open "${APP}"
fi
