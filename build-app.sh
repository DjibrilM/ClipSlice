#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="ClipSlice"
APP_BUNDLE="$PROJECT_DIR/build/${APP_NAME}.app"
CONTENTS="$APP_BUNDLE/Contents"

echo "Building ${APP_NAME} (release)..."
cd "$PROJECT_DIR"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"

rm -rf "$APP_BUNDLE"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BIN_PATH" "$CONTENTS/MacOS/${APP_NAME}"
chmod +x "$CONTENTS/MacOS/${APP_NAME}"

if [ -f "$PROJECT_DIR/Resources/AppIcon.icns" ]; then
    cp "$PROJECT_DIR/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
fi

# Bundle local static ffmpeg/ffprobe binaries if present under Resources/bin/
HOST_ARCH="$(uname -m)"
for tool in ffmpeg ffprobe; do
    SRC_BIN=""
    if [ -f "$PROJECT_DIR/Resources/bin/${HOST_ARCH}/${tool}" ]; then
        SRC_BIN="$PROJECT_DIR/Resources/bin/${HOST_ARCH}/${tool}"
    elif [ -f "$PROJECT_DIR/Resources/bin/x86_64/${tool}" ]; then
        SRC_BIN="$PROJECT_DIR/Resources/bin/x86_64/${tool}"
    fi
    if [ -n "$SRC_BIN" ]; then
        mkdir -p "$CONTENTS/Resources/bin"
        cp "$SRC_BIN" "$CONTENTS/Resources/bin/${tool}"
        chmod +x "$CONTENTS/Resources/bin/${tool}"
        xattr -cr "$CONTENTS/Resources/bin/${tool}" 2>/dev/null || true
        codesign --force --sign - "$CONTENTS/Resources/bin/${tool}" 2>/dev/null || true
        echo "Bundled ${tool} from ${SRC_BIN}"
    fi
done

cat > "$CONTENTS/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>ClipSlice</string>
    <key>CFBundleIdentifier</key>
    <string>com.jibrilm.ClipSlice</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>ClipSlice</string>
    <key>CFBundleDisplayName</key>
    <string>ClipSlice</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Video</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.movie</string>
                <string>public.mpeg-4</string>
                <string>com.apple.quicktime-movie</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_BUNDLE" 2>/dev/null || true

echo "Packaged: $APP_BUNDLE"
