#!/usr/bin/env bash
set -euo pipefail

ICON_INPUT="${1:-}"
APP_NAME="DynamicIsland"
APP_BUNDLE="${APP_NAME}.app"
DMG_NAME="${APP_NAME}.dmg"
STAGING_DIR=".build/dmg_staging"

# If an image path is provided, convert it to Resources/AppIcon.icns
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
            sips -z "${size}" "${size}" "${ICON_INPUT}" --out "${ICONSET_DIR}/icon_${size}x${size}.png" >/dev/null
            double=$((size * 2))
            sips -z "${double}" "${double}" "${ICON_INPUT}" --out "${ICONSET_DIR}/icon_${size}x${size}@2x.png" >/dev/null
        done

        iconutil -c icns "${ICONSET_DIR}" -o "Resources/AppIcon.icns"
        rm -rf "${ICONSET_DIR}"
    fi
fi

# Build .app bundle
./Scripts/build_app.sh release

# Package into .dmg with /Applications drag-and-drop link
rm -rf "${STAGING_DIR}" "${DMG_NAME}"
mkdir -p "${STAGING_DIR}"
cp -R "${APP_BUNDLE}" "${STAGING_DIR}/${APP_BUNDLE}"
chflags -R nohidden "${STAGING_DIR}/${APP_BUNDLE}"
SetFile -a v "${STAGING_DIR}/${APP_BUNDLE}"
ln -s /Applications "${STAGING_DIR}/Applications"

echo "Creating ${DMG_NAME}..."
hdiutil create \
    -volname "${APP_NAME}" \
    -srcfolder "${STAGING_DIR}" \
    -ov \
    -format UDZO \
    "${DMG_NAME}" >/dev/null

rm -rf "${STAGING_DIR}"
echo "Built ${DMG_NAME} successfully."
