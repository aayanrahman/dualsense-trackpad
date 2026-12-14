#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="DualSenseTrackpad"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

UNIVERSAL=0
SKIP_SIGN=0
RAW_VERSION="0.1.0"
BUILD_VERSION=""

usage() {
  cat <<'USAGE'
Usage: scripts/bundle-app.sh [options]

Options:
  --universal                 Build a universal macOS binary (arm64 + x86_64)
  --version <ver>             Set CFBundleShortVersionString (strips leading 'v', default: 0.1.0)
  --build-version <ver>       Set CFBundleVersion (default: numeric prefix of --version, or 1)
  --no-sign                   Skip ad-hoc codesigning (for external Developer ID signing)
  -h, --help                  Show this help
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --universal)
      UNIVERSAL=1
      shift
      ;;
    --version)
      [[ $# -ge 2 ]] || { echo "error: --version requires an argument" >&2; exit 1; }
      RAW_VERSION="$2"
      shift 2
      ;;
    --build-version)
      [[ $# -ge 2 ]] || { echo "error: --build-version requires an argument" >&2; exit 1; }
      BUILD_VERSION="$2"
      shift 2
      ;;
    --no-sign)
      SKIP_SIGN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "error: unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

SHORT_VERSION="${RAW_VERSION#v}"
if [[ -z "$BUILD_VERSION" ]]; then
  if [[ "$SHORT_VERSION" =~ ^([0-9]+(\.[0-9]+)*) ]]; then
    BUILD_VERSION="${BASH_REMATCH[1]}"
  else
    BUILD_VERSION="1"
  fi
fi

cd "$ROOT_DIR"

BUILD_ARGS=(-c release --product "$APP_NAME")
if [[ "$UNIVERSAL" -eq 1 ]]; then
  echo "Building ${APP_NAME} ${SHORT_VERSION} (universal arm64 + x86_64 release)..."
  BUILD_ARGS+=(--arch arm64 --arch x86_64)
else
  echo "Building ${APP_NAME} ${SHORT_VERSION} (release)..."
fi

swift build "${BUILD_ARGS[@]}"

BIN_PATH="$(swift build "${BUILD_ARGS[@]}" --show-bin-path)/${APP_NAME}"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "error: built binary not found at $BIN_PATH" >&2
  exit 1
fi

if [[ "$UNIVERSAL" -eq 1 ]] && command -v lipo >/dev/null 2>&1; then
  ARCHS="$(lipo -archs "$BIN_PATH")"
  echo "Built architectures: $ARCHS"
  if [[ "$ARCHS" != *"arm64"* || "$ARCHS" != *"x86_64"* ]]; then
    echo "error: expected universal binary (arm64 + x86_64), got: $ARCHS" >&2
    exit 1
  fi
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"

ICON_PLIST_ENTRY=""
ICON_SOURCE="$ROOT_DIR/Resources/AppIcon.png"
if [[ -f "$ICON_SOURCE" ]] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
  TMP_ICON_DIR="$(mktemp -d)"
  ICONSET_DIR="$TMP_ICON_DIR/AppIcon.iconset"
  mkdir -p "$ICONSET_DIR"
  for size in 16 32 128 256 512; do
    double_size=$((size * 2))
    sips -z "$size" "$size" "$ICON_SOURCE" --out "$ICONSET_DIR/icon_${size}x${size}.png" >/dev/null
    sips -z "$double_size" "$double_size" "$ICON_SOURCE" --out "$ICONSET_DIR/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"
  rm -rf "$TMP_ICON_DIR"
  ICON_PLIST_ENTRY="    <key>CFBundleIconFile</key>
    <string>AppIcon</string>"
fi

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>DualSenseTrackpad</string>
${ICON_PLIST_ENTRY}
    <key>CFBundleIdentifier</key>
    <string>com.aayanrahman.DualSenseTrackpad</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>DualSense Trackpad</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${SHORT_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_VERSION}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAccessibilityUsageDescription</key>
    <string>DualSense Trackpad uses Accessibility permissions to move the pointer and synthesize trackpad scroll and gesture events from your PS5 DualSense touchpad.</string>
</dict>
</plist>
PLIST

# Ad-hoc sign by default so macOS Accessibility TCC remembers the app bundle across launches.
if [[ "$SKIP_SIGN" -eq 0 ]] && command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP_BUNDLE"
fi

echo "Built app bundle: $APP_BUNDLE (version ${SHORT_VERSION}, build ${BUILD_VERSION})"
echo "Run with: open \"$APP_BUNDLE\""
