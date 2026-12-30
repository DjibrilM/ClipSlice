#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="ClipSlice"
VERSION="1.0.0"
BUILD_DIR="$PROJECT_DIR/build"

cd "$PROJECT_DIR"
mkdir -p "$BUILD_DIR"

echo "Building ${APP_NAME} (release) for x86_64..."
swift build -c release --arch x86_64
X64_BIN="$(swift build -c release --arch x86_64 --show-bin-path)/${APP_NAME}"

echo "Building ${APP_NAME} (release) for arm64 (Apple Silicon)..."
swift build -c release --arch arm64
ARM64_BIN="$(swift build -c release --arch arm64 --show-bin-path)/${APP_NAME}"

UNIVERSAL_BIN="$BUILD_DIR/${APP_NAME}-universal"
echo "Creating Universal binary (x86_64 + arm64)..."
lipo -create -output "$UNIVERSAL_BIN" "$X64_BIN" "$ARM64_BIN"

package_dmg() {
    local arch_label="$1"
    local bin_path="$2"
    local stage_dir="$BUILD_DIR/dmg-stage-${arch_label}"
    local app_bundle="$stage_dir/${APP_NAME}.app"
    local contents="$app_bundle/Contents"
    local dmg_path="$BUILD_DIR/${APP_NAME}-${VERSION}-${arch_label}.dmg"

    echo "Packaging ${dmg_path}..."
    rm -rf "$stage_dir" "$dmg_path"
    mkdir -p "$contents/MacOS" "$contents/Resources"

    cp "$bin_path" "$contents/MacOS/${APP_NAME}"
    chmod +x "$contents/MacOS/${APP_NAME}"

    if [ -f "$PROJECT_DIR/Resources/AppIcon.icns" ]; then
        cp "$PROJECT_DIR/Resources/AppIcon.icns" "$contents/Resources/AppIcon.icns"
    fi

    # Bundle static ffmpeg/ffprobe binaries matching the target architecture when available
    for tool in ffmpeg ffprobe; do
        local x64_tool="$PROJECT_DIR/Resources/bin/x86_64/${tool}"
        local arm_tool="$PROJECT_DIR/Resources/bin/arm64/${tool}"
        local dest_tool="$contents/Resources/bin/${tool}"

        if [ "$arch_label" = "universal" ] && [ -f "$x64_tool" ] && [ -f "$arm_tool" ]; then
            mkdir -p "$contents/Resources/bin"
            lipo -create -output "$dest_tool" "$x64_tool" "$arm_tool"
        elif [ "$arch_label" = "arm64" ] && [ -f "$arm_tool" ]; then
            mkdir -p "$contents/Resources/bin"
            cp "$arm_tool" "$dest_tool"
        elif [ -f "$x64_tool" ]; then
            mkdir -p "$contents/Resources/bin"
            cp "$x64_tool" "$dest_tool"
        elif [ -f "$arm_tool" ]; then
            mkdir -p "$contents/Resources/bin"
            cp "$arm_tool" "$dest_tool"
        fi

        if [ -f "$dest_tool" ]; then
            chmod +x "$dest_tool"
            xattr -cr "$dest_tool" 2>/dev/null || true
            codesign --force --sign - "$dest_tool" 2>/dev/null || true
            echo "  Bundled ${tool} into ${APP_NAME}.app (${arch_label})"
        fi
    done

    cat > "$contents/Info.plist" << 'EOF'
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

    codesign --force --deep --sign - "$app_bundle" 2>/dev/null || true
    ln -s /Applications "$stage_dir/Applications"

    hdiutil create \
        -volname "${APP_NAME}" \
        -srcfolder "$stage_dir" \
        -ov \
        -format UDZO \
        "$dmg_path"

    rm -rf "$stage_dir"
    echo "Created: $dmg_path"
}

package_dmg "x86_64" "$X64_BIN"
package_dmg "arm64" "$ARM64_BIN"
package_dmg "universal" "$UNIVERSAL_BIN"

rm -f "$UNIVERSAL_BIN"

echo ""
echo "All DMG installers ready:"
ls -lh "$BUILD_DIR"/*.dmg
