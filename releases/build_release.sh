#!/bin/bash
# Includes changes from SergeyZh/RightLayout (f9bbdb4), Apache-2.0. Modified for GlyphShift, 2026.
set -e

# GlyphShift Release Builder (built from the RightLayout code)
# Creates .app bundle and .pkg installer for distribution

APP_NAME="GlyphShift"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"

# This script has no publishing target.
for argument in "$@"; do
    if [ "$argument" = "--publish" ]; then
        echo "GlyphShift builds have no publishing target." >&2
        exit 1
    fi
done

# Read version from VERSION file or use argument
if [ -n "${1:-}" ]; then
    VERSION="$1"
else
    VERSION=$(cat "$PROJECT_DIR/VERSION" | tr -d '[:space:]')
fi

BUILD_DIR="$SCRIPT_DIR/build"
APP_PATH="$BUILD_DIR/$APP_NAME.app"
PKG_PATH="$SCRIPT_DIR/$APP_NAME-$VERSION.pkg"

echo "🚀 Building $APP_NAME v$VERSION"
echo "================================"

# Sync repo-level version metadata used by local runs and bundled builds.
"$PROJECT_DIR/scripts/sync_version.sh" "$VERSION"

# Clean
rm -rf "$BUILD_DIR"
rm -rf "$PROJECT_DIR/.build"
mkdir -p "$BUILD_DIR"

# Build release binary
echo "📦 Building release binary..."
cd "$PROJECT_DIR"
swift build -c release

BINARY_PATH=""
for candidate in \
    "$PROJECT_DIR/.build/release/RightLayoutApp" \
    "$PROJECT_DIR/.build/arm64-apple-macosx/release/RightLayoutApp" \
    "$PROJECT_DIR/.build/release/RightLayout" \
    "$PROJECT_DIR/.build/arm64-apple-macosx/release/RightLayout"
do
    if [ -f "$candidate" ]; then
        BINARY_PATH="$candidate"
        break
    fi
done

if [ -z "$BINARY_PATH" ]; then
    echo "❌ Release binary not found in .build output"
    exit 1
fi

# Create .app bundle structure
echo "📁 Creating app bundle..."
mkdir -p "$APP_PATH/Contents/MacOS"
mkdir -p "$APP_PATH/Contents/Resources"

# Copy binary
cp "$BINARY_PATH" "$APP_PATH/Contents/MacOS/$APP_NAME"

# The Apache License 2.0 travels with every copy, and so does NOTICE (section 4)
cp "$PROJECT_DIR/LICENSE" "$PROJECT_DIR/NOTICE" "$APP_PATH/Contents/Resources/"

# Copy resource bundle (required by Swift Package Manager)
BUNDLE_PATH="$PROJECT_DIR/.build/release/RightLayout_RightLayout.bundle"
if [ ! -d "$BUNDLE_PATH" ]; then
    echo "Missing SwiftPM resource bundle: $BUNDLE_PATH" >&2
    exit 1
fi
cp -R "$BUNDLE_PATH" "$APP_PATH/Contents/Resources/"

# Copy icon
ICON_SRC="$PROJECT_DIR/RightLayout/Assets.xcassets/AppIcon.appiconset/icon_512.png"
if [ -f "$ICON_SRC" ]; then
    mkdir -p "$BUILD_DIR/icon.iconset"
    sips -z 16 16 "$ICON_SRC" --out "$BUILD_DIR/icon.iconset/icon_16x16.png" >/dev/null
    sips -z 32 32 "$ICON_SRC" --out "$BUILD_DIR/icon.iconset/icon_16x16@2x.png" >/dev/null
    sips -z 32 32 "$ICON_SRC" --out "$BUILD_DIR/icon.iconset/icon_32x32.png" >/dev/null
    sips -z 64 64 "$ICON_SRC" --out "$BUILD_DIR/icon.iconset/icon_32x32@2x.png" >/dev/null
    sips -z 128 128 "$ICON_SRC" --out "$BUILD_DIR/icon.iconset/icon_128x128.png" >/dev/null
    sips -z 256 256 "$ICON_SRC" --out "$BUILD_DIR/icon.iconset/icon_128x128@2x.png" >/dev/null
    sips -z 256 256 "$ICON_SRC" --out "$BUILD_DIR/icon.iconset/icon_256x256.png" >/dev/null
    sips -z 512 512 "$ICON_SRC" --out "$BUILD_DIR/icon.iconset/icon_256x256@2x.png" >/dev/null
    sips -z 512 512 "$ICON_SRC" --out "$BUILD_DIR/icon.iconset/icon_512x512.png" >/dev/null
    cp "$PROJECT_DIR/RightLayout/Assets.xcassets/AppIcon.appiconset/icon_1024.png" "$BUILD_DIR/icon.iconset/icon_512x512@2x.png"
    iconutil -c icns "$BUILD_DIR/icon.iconset" -o "$APP_PATH/Contents/Resources/AppIcon.icns"
    rm -rf "$BUILD_DIR/icon.iconset"
fi

# Create Info.plist
cat > "$APP_PATH/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundleDisplayName</key>
    <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>
    <string>com.sipyourdrink.glyphshift</string>
    <key>CFBundleVersion</key>
    <string>$VERSION</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>NSHumanReadableCopyright</key>
    <string>Copyright © 2024-2026 Alex Chernysh. Portions copyright © 2026 Sergey Zhukov (SergeyZh). Licensed under the Apache License 2.0.</string>
</dict>
</plist>
EOF

# Seal the local bundle after copying all resources. This build is for local development.
codesign --force --sign - --timestamp=none "$APP_PATH"
codesign --verify --deep --strict "$APP_PATH"
echo "✅ App bundle created: $APP_PATH"

# Create PKG installer
echo "📦 Creating PKG installer..."
rm -f "$PKG_PATH"

# Build pkg - app goes directly to /Applications
pkgbuild \
    --component "$APP_PATH" \
    --identifier "com.sipyourdrink.glyphshift" \
    --version "$VERSION" \
    --install-location "/Applications" \
    "$PKG_PATH"

echo "✅ PKG created: $PKG_PATH"
echo ""
echo "================================"
echo "📦 Release artifacts:"
echo "   App: $APP_PATH"
echo "   PKG: $PKG_PATH"
echo ""
echo "To install: Double-click the PKG file"
