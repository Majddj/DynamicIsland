#!/usr/bin/env bash
set -euo pipefail

CONFIG="${1:-release}"
APP_NAME="DynamicIsland"
BUILD_DIR=".build/${CONFIG}"
APP_BUNDLE="${APP_NAME}.app"

echo "Building ${APP_NAME} (${CONFIG})..."
swift build -c "${CONFIG}"

rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS"
mkdir -p "${APP_BUNDLE}/Contents/Resources"

cp "${BUILD_DIR}/${APP_NAME}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "Resources/Info.plist" "${APP_BUNDLE}/Contents/Info.plist"
if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
fi

chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"

# Ad-hoc sign so macOS permissions (Calendar, Location, Bluetooth) persist cleanly
codesign --force --deep --sign - "${APP_BUNDLE}" 2>/dev/null || true

echo "Built ${APP_BUNDLE} successfully."
