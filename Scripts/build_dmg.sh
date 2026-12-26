#!/usr/bin/env bash
set -euo pipefail

ICON_INPUT="${1:-}"
APP_NAME="DynamicIsland"
APP_BUNDLE="${APP_NAME}.app"
DMG_NAME="${APP_NAME}.dmg"
TEMP_DMG=".build/${APP_NAME}_temp.dmg"
STAGING_DIR=".build/dmg_staging"
MOUNT_DIR="/Volumes/${APP_NAME}"

mkdir -p .build Resources

# 1. Конвертируем переданную картинку в Resources/AppIcon.icns
if [ -n "${ICON_INPUT}" ]; then
    if [ ! -f "${ICON_INPUT}" ]; then
        echo "Error: Icon file not found: ${ICON_INPUT}"
        exit 1
    fi

    if [[ "${ICON_INPUT}" == *.icns ]]; then
        cp "${ICON_INPUT}" "Resources/AppIcon.icns"
    else
        echo "Converting ${ICON_INPUT} to Resources/AppIcon.icns..."
        ICONSET_DIR=".build/AppIcon.iconset"
        rm -rf "${ICONSET_DIR}"
        mkdir -p "${ICONSET_DIR}"

        for size in 16 32 128 256 512; do
            sips -s format png -z "${size}" "${size}" "${ICON_INPUT}" --out "${ICONSET_DIR}/icon_${size}x${size}.png" >/dev/null
            double=$((size * 2))
            sips -s format png -z "${double}" "${double}" "${ICON_INPUT}" --out "${ICONSET_DIR}/icon_${size}x${size}@2x.png" >/dev/null
        done

        iconutil -c icns "${ICONSET_DIR}" -o "Resources/AppIcon.icns"
        rm -rf "${ICONSET_DIR}"
    fi
fi

# 2. Собираем .app бандл
./Scripts/build_app.sh release

# 3. Принудительно вшиваем иконку внутрь бандла и обновляем Info.plist
if [ -f "Resources/AppIcon.icns" ]; then
    mkdir -p "${APP_BUNDLE}/Contents/Resources"
    cp "Resources/AppIcon.icns" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
    /usr/libexec/PlistBuddy -c "Delete :CFBundleIconFile" "${APP_BUNDLE}/Contents/Info.plist" 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "${APP_BUNDLE}/Contents/Info.plist"
    touch "${APP_BUNDLE}"
fi

# Размонтируем старый образ, если остался открытым
if [ -d "${MOUNT_DIR}" ]; then
    hdiutil detach "${MOUNT_DIR}" -force >/dev/null || true
fi

# 4. Подготовка временной папки для DMG
rm -rf "${STAGING_DIR}" "${DMG_NAME}" "${TEMP_DMG}"
mkdir -p "${STAGING_DIR}"

ditto "${APP_BUNDLE}" "${STAGING_DIR}/${APP_BUNDLE}"
chflags -R nohidden "${STAGING_DIR}/${APP_BUNDLE}"
xattr -cr "${STAGING_DIR}/${APP_BUNDLE}"
codesign --force --deep --sign - "${STAGING_DIR}/${APP_BUNDLE}"
ln -s /Applications "${STAGING_DIR}/Applications"

echo "Creating temporary ${DMG_NAME}..."
hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${STAGING_DIR}" \
    -ov \
    -format UDRW \
    "${TEMP_DMG}" >/dev/null

# 5. Монтируем образ и аккуратно расставляем иконки
hdiutil attach "${TEMP_DMG}" -mountpoint "${MOUNT_DIR}" -nobrowse >/dev/null
sleep 1

osascript <<EOF
tell application "Finder"
    tell disk "${APP_NAME}"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {400, 200, 940, 520}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 96
        delay 0.5
        set position of item "${APP_BUNDLE}" of container window to {150, 145}
        set position of item "Applications" of container window to {390, 145}
        update without registering applications
        delay 1.5
        close
    end tell
end tell
EOF

sync
hdiutil detach "${MOUNT_DIR}" >/dev/null

echo "Compressing ${DMG_NAME}..."
hdiutil convert "${TEMP_DMG}" -format UDZO -o "${DMG_NAME}" >/dev/null

rm -rf "${STAGING_DIR}" "${TEMP_DMG}"
echo "Built ${DMG_NAME} successfully."
