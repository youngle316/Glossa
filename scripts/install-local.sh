#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

DEFAULT_IDENTITY="Apple Development: youngle316@gmail.com (K542289BP9)"
SIGN_IDENTITY="${GLOSSA_SIGN_IDENTITY:-}"

if [[ -z "$SIGN_IDENTITY" ]]; then
  if security find-identity -v -p codesigning | grep -Fq "$DEFAULT_IDENTITY"; then
    SIGN_IDENTITY="$DEFAULT_IDENTITY"
  else
    SIGN_IDENTITY="$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development:/ {print $2; exit}')"
  fi
fi

if [[ -z "$SIGN_IDENTITY" ]]; then
  echo "Warning: No Apple Development signing identity found; falling back to ad-hoc signing (TCC permissions will reset on rebuild)."
  SIGN_IDENTITY="-"
fi

echo "==> Generating Xcode project..."
xcodegen generate

echo "==> Building Release Glossa.app..."
xcodebuild \
  -project Glossa.xcodeproj \
  -scheme Glossa \
  -configuration Release \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO \
  build | tail -n 10

echo "==> Installing to /Applications/Glossa.app..."
pkill -x Glossa 2>/dev/null || true
sleep 0.4
rm -rf /Applications/Glossa.app
cp -R build/DerivedData/Build/Products/Release/Glossa.app /Applications/Glossa.app

echo "==> Signing with: $SIGN_IDENTITY"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --deep --sign - --identifier dev.glossa.app /Applications/Glossa.app
else
  codesign \
    --force \
    --deep \
    --timestamp=none \
    --options runtime \
    --entitlements App/Resources/Glossa.entitlements \
    --sign "$SIGN_IDENTITY" \
    /Applications/Glossa.app
fi

codesign --verify --deep --strict --verbose=2 /Applications/Glossa.app
echo "==> Designated Requirement:"
codesign -d -r - /Applications/Glossa.app 2>&1 | grep -E "designated =>|Authority=" || true

echo "==> Launching /Applications/Glossa.app..."
open /Applications/Glossa.app
sleep 1
pgrep -fl "/Applications/Glossa.app/Contents/MacOS/Glossa"
