#!/bin/zsh
# Build Video Notes signed with the Developer ID and notarized by Apple. Unsigned builds get flagged
# as malware by macOS (XProtect) and deleted.
#   scripts/build-signed-mac.sh            .app in dist/mac-arm64/
#   scripts/build-signed-mac.sh --release  also the dmg
# Needs on this Mac only: ~/.private_keys/developer-id/developer-id.p12, Keychain
# claude.apple.developer-id.p12-password, ~/.private_keys/AuthKey_WZCJYW5KT9.p8 (notarytool).
set -euo pipefail
cd "$(dirname "$0")/.."

# Our own throwaway keychain (electron-builder's CSC_LINK keychain fails to unlock on macOS 27): import the p12, let
# codesign use it without a dialog, delete it when done.
KC="${TMPDIR:-/tmp}/videonotes-sign-$$.keychain-db"
KP="$(openssl rand -hex 16)"
trap 'security delete-keychain "$KC" 2>/dev/null; security list-keychains -d user -s ${(z)OLD_KCS} 2>/dev/null' EXIT
OLD_KCS="$(security list-keychains -d user | tr -d '"' | xargs)"
security create-keychain -p "$KP" "$KC"
security set-keychain-settings -lut 7200 "$KC"
security unlock-keychain -p "$KP" "$KC"
security import "$HOME/.private_keys/developer-id/developer-id.p12" -k "$KC" \
  -P "$(security find-generic-password -s claude.apple.developer-id.p12-password -w)" -T /usr/bin/codesign >/dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KP" "$KC" >/dev/null
security list-keychains -d user -s "$KC" ${(z)OLD_KCS}
export CSC_KEYCHAIN="$KC"
unset CSC_LINK CSC_KEY_PASSWORD
export APPLE_API_KEY="$HOME/.private_keys/AuthKey_WZCJYW5KT9.p8"
export APPLE_API_KEY_ID=WZCJYW5KT9
export APPLE_API_ISSUER=02b71951-6d9c-4619-937b-4e3cd35ec60b
unset ELECTRON_RUN_AS_NODE  # the T3 agent shell sets it; Electron then refuses to start

ARGS=(-c.mac.identity="ASHTON MICHAEL MILLER (R2RDA8476R)" -c.mac.notarize=true -c.mac.hardenedRuntime=true -c.mac.gatekeeperAssess=false)
npm run build
if [[ "${1:-}" == "--release" ]]; then
  npx electron-builder --mac --arm64 "${ARGS[@]}"
else
  npx electron-builder --mac --arm64 --dir "${ARGS[@]}"
fi

APP="dist/mac-arm64/Video Notes.app"
codesign --verify --deep --strict "$APP"
spctl -a -t exec -vv "$APP"
xcrun stapler validate "$APP"
echo "Signed and notarized: $APP"
