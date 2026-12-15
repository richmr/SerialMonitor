#!/usr/bin/env bash
# Builds a release "Serial Monitor.app" and packs it into a disk image:
#   dist/SerialMonitor-<version>-macos.dmg
# Run from anywhere:  tool/package_macos.sh
#
# Signing, in order of preference:
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"  sign with that certificate
#     (needs an Apple Developer account), and optionally
#   NOTARY_PROFILE=<name>   also notarize, using credentials saved once with
#                           xcrun notarytool store-credentials <name>
#   Otherwise, if the self-signed identity named by LOCAL_SIGN_IDENTITY is in the
#   keychain, sign with it. The signature then stays the same across rebuilds, so
#   macOS keeps the app's privacy permissions. Not notarized: only for this Mac.
#   Otherwise the app stays ad-hoc signed: fine on the Mac that built it; on
#   another Mac, see "Opening an unsigned build" in docs/PACKAGING.md.
set -euo pipefail
cd "$(dirname "$0")/.."

[[ "$(uname)" == "Darwin" ]] || { echo "Run this on macOS." >&2; exit 1; }

version=$(sed -n 's/^version: *\([0-9][0-9.]*\).*/\1/p' pubspec.yaml)
app="build/macos/Build/Products/Release/Serial Monitor.app"
out="dist/SerialMonitor-$version-macos.dmg"

local_identity="${LOCAL_SIGN_IDENTITY:-Michael Rich Local Code Signing}"
identity="${SIGN_IDENTITY:-}"
timestamp=(--timestamp)
runtime=(--options runtime)
if [[ -z "$identity" ]] && security find-identity -v -p codesigning | grep -qF "\"$local_identity\""; then
  identity="$local_identity"
  # A self-signed certificate gets no secure timestamp from Apple, and has no
  # Team ID. The hardened runtime (needed only for notarization) would then
  # refuse to load the app's own frameworks, so leave it off.
  timestamp=(--timestamp=none)
  runtime=()
fi

flutter build macos --release

if [[ -n "$identity" ]]; then
  echo "Signing with: $identity"
  codesign --force --deep ${runtime[@]+"${runtime[@]}"} "${timestamp[@]}" \
    --entitlements macos/Runner/Release.entitlements \
    --sign "$identity" "$app"
else
  echo "No signing identity found: the app stays ad-hoc signed."
fi
codesign --verify --deep --strict "$app"

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/Serial Monitor.app"
ln -s /Applications "$stage/Applications"

mkdir -p dist
rm -f "$out"
hdiutil create -quiet -volname "Serial Monitor $version" -srcfolder "$stage" \
  -fs HFS+ -format UDZO "$out"

if [[ -n "$identity" ]]; then
  codesign "${timestamp[@]}" --sign "$identity" "$out"
fi
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    xcrun notarytool submit "$out" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$out"
  fi
fi

echo
echo "Wrote $out"
