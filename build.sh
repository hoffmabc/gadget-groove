#!/usr/bin/env bash
set -euo pipefail

APP_NAME="GadgetGroove"
VERSION="1.0.0"
BUNDLE="${APP_NAME}.app"
DMG_NAME="${APP_NAME}-${VERSION}.dmg"

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT_DIR"

UNIVERSAL=0
if [[ "${1:-}" == "--universal" ]]; then
    UNIVERSAL=1
fi

echo "==> Building ${APP_NAME} v${VERSION}..."

SOURCES=(
    src/AGTProtocol.m
    src/Logger.m
    src/BearBluetooth.m
    src/AudioTap.m
    src/MediaWatcher.m
    src/AppDelegate.m
    src/main.m
)

COMMON_FLAGS=(
    -fobjc-arc
    -Wall
    -Wextra
    -Werror=implicit-function-declaration
    -O2
    -mmacosx-version-min=14.2
    -Isrc
    -framework Cocoa
    -framework IOBluetooth
    -framework CoreAudio
    -framework AudioToolbox
    -framework Foundation
    -framework AVFoundation
)

rm -rf "${BUNDLE}" "${DMG_NAME}" .build-tmp
mkdir -p "${BUNDLE}/Contents/MacOS" "${BUNDLE}/Contents/Resources" .build-tmp

if [[ "$UNIVERSAL" -eq 1 ]]; then
    echo "==> Compiling universal binary (arm64 + x86_64)..."
    clang -arch arm64 "${COMMON_FLAGS[@]}" "${SOURCES[@]}" -o ".build-tmp/${APP_NAME}-arm64"
    clang -arch x86_64 "${COMMON_FLAGS[@]}" "${SOURCES[@]}" -o ".build-tmp/${APP_NAME}-x86_64"
    lipo -create ".build-tmp/${APP_NAME}-arm64" ".build-tmp/${APP_NAME}-x86_64" -output "${BUNDLE}/Contents/MacOS/${APP_NAME}"
else
    echo "==> Compiling native binary ($(uname -m))..."
    clang "${COMMON_FLAGS[@]}" "${SOURCES[@]}" -o "${BUNDLE}/Contents/MacOS/${APP_NAME}"
fi

cp Info.plist "${BUNDLE}/Contents/Info.plist"

echo "==> Generating AppIcon.icns..."
if command -v swift >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
    ICONSET=".build-tmp/AppIcon.iconset"
    mkdir -p "$ICONSET"
    swift resources/make_icon.swift ".build-tmp/icon_1024.png"
    for sz in 16 32 128 256 512; do
        sips -z "$sz" "$sz" ".build-tmp/icon_1024.png" --out "${ICONSET}/icon_${sz}x${sz}.png" >/dev/null
        sz2=$((sz * 2))
        sips -z "$sz2" "$sz2" ".build-tmp/icon_1024.png" --out "${ICONSET}/icon_${sz}x${sz}@2x.png" >/dev/null
    done
    iconutil -c icns "$ICONSET" -o "${BUNDLE}/Contents/Resources/AppIcon.icns"
fi

echo "==> Signing ${BUNDLE}..."
if [[ -n "${DEVELOPER_ID:-}" ]]; then
    codesign --force --deep --options runtime --timestamp --sign "${DEVELOPER_ID}" "${BUNDLE}"
else
    codesign --force --deep --sign - "${BUNDLE}"
fi

echo "==> Packaging ${DMG_NAME}..."
STAGING=".build-tmp/dmg-staging"
mkdir -p "$STAGING"
cp -R "${BUNDLE}" "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -volname "${APP_NAME}" -srcfolder "$STAGING" -ov -format UDZO "${DMG_NAME}" >/dev/null

rm -rf .build-tmp

echo "==> Done!"
echo "    App: ${ROOT_DIR}/${BUNDLE}"
echo "    DMG: ${ROOT_DIR}/${DMG_NAME}"
