#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="TokenBar"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/${APP_NAME}.app"
BUNDLE_CCUSAGE="auto"
INSTALL_TO_APPS="false"

for arg in "$@"; do
  case "$arg" in
    --no-bundle-ccusage) BUNDLE_CCUSAGE="no" ;;
    --bundle-ccusage)    BUNDLE_CCUSAGE="yes" ;;
    --install)           INSTALL_TO_APPS="true" ;;
    *)
      echo "Unknown option: $arg"
      echo "Usage: $0 [--bundle-ccusage | --no-bundle-ccusage] [--install]"
      exit 1
      ;;
  esac
done

echo "==> Building ${APP_NAME} (release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH"
  exit 1
fi

echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"
mkdir -p "$APP_BUNDLE/Contents/Helpers"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# Optionally bundle native MIT ccusage helper binary for zero-dependency distribution
if [[ "$BUNDLE_CCUSAGE" != "no" ]]; then
  ARCH="$(uname -m)"
  if [[ "$ARCH" == "arm64" ]]; then
    PKG_ARCH="darwin-arm64"
  else
    PKG_ARCH="darwin-x64"
  fi

  CANDIDATES=(
    "${CCUSAGE_NATIVE_BIN:-}"
    "$HOME/.local/lib/node_modules/ccusage/node_modules/@ccusage/ccusage-${PKG_ARCH}/bin/ccusage"
    "$HOME/.local/lib/node_modules/@ccusage/ccusage-${PKG_ARCH}/bin/ccusage"
    "/opt/homebrew/lib/node_modules/ccusage/node_modules/@ccusage/ccusage-${PKG_ARCH}/bin/ccusage"
    "/usr/local/lib/node_modules/ccusage/node_modules/@ccusage/ccusage-${PKG_ARCH}/bin/ccusage"
  )

  FOUND_HELPER=""
  for c in "${CANDIDATES[@]}"; do
    if [[ -n "$c" && -x "$c" ]]; then
      FOUND_HELPER="$c"
      break
    fi
  done

  if [[ -n "$FOUND_HELPER" ]]; then
    echo "==> Bundling MIT native ccusage helper from: $FOUND_HELPER"
    cp "$FOUND_HELPER" "$APP_BUNDLE/Contents/Helpers/ccusage"
    chmod +x "$APP_BUNDLE/Contents/Helpers/ccusage"
    if [[ -f "$ROOT_DIR/THIRD_PARTY_LICENSES.md" ]]; then
      cp "$ROOT_DIR/THIRD_PARTY_LICENSES.md" "$APP_BUNDLE/Contents/Resources/THIRD_PARTY_LICENSES.md"
    fi
  elif [[ "$BUNDLE_CCUSAGE" == "yes" ]]; then
    echo "Error: --bundle-ccusage requested, but native ccusage binary was not found."
    echo "Set CCUSAGE_NATIVE_BIN=/path/to/ccusage-native-bin and retry."
    exit 1
  else
    echo "==> Note: Native ccusage helper not found locally; app will resolve system ccusage at runtime."
  fi
fi

echo "==> Ad-hoc signing ${APP_BUNDLE}..."
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

APP_SIZE="$(du -sh "$APP_BUNDLE" | awk '{print $1}')"
echo "==> Done! Built: $APP_BUNDLE ($APP_SIZE)"

if [[ "$INSTALL_TO_APPS" == "true" ]]; then
  TARGET="/Applications/${APP_NAME}.app"
  echo "==> Installing to $TARGET..."
  rm -rf "$TARGET"
  cp -R "$APP_BUNDLE" "$TARGET"
  echo "==> Installed! Launch with: open \"$TARGET\""
else
  echo "Run directly: open \"$APP_BUNDLE\""
  echo "Or install to /Applications: ./scripts/build_app.sh --install"
fi
