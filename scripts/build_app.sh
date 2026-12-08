#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="NetAlive"
BUILD_DIR="${ROOT_DIR}/build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "==> Building ${APP_NAME} (release)..."
cd "${ROOT_DIR}"
swift build -c release

BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
    echo "Error: compiled binary not found at ${BIN_PATH}" >&2
    exit 1
fi

echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"
cp "${ROOT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"

PREBUILT_ICONSET="${ROOT_DIR}/Resources/AppIcon.iconset"
ICON_SRC="${ROOT_DIR}/Resources/AppIcon.png"
if [[ -d "${PREBUILT_ICONSET}" ]] && command -v iconutil >/dev/null 2>&1; then
    echo "==> Packaging AppIcon.icns from Resources/AppIcon.iconset..."
    iconutil -c icns "${PREBUILT_ICONSET}" -o "${RESOURCES_DIR}/AppIcon.icns"
elif [[ -f "${ICON_SRC}" ]] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
    echo "==> Generating AppIcon.icns from Resources/AppIcon.png..."
    ICONSET_DIR="${BUILD_DIR}/AppIcon.iconset"
    rm -rf "${ICONSET_DIR}"
    mkdir -p "${ICONSET_DIR}"

    for size in 16 32 128 256 512; do
        sips -z "${size}" "${size}" "${ICON_SRC}" --out "${ICONSET_DIR}/icon_${size}x${size}.png" >/dev/null
        double=$((size * 2))
        sips -z "${double}" "${double}" "${ICON_SRC}" --out "${ICONSET_DIR}/icon_${size}x${size}@2x.png" >/dev/null
    done

    iconutil -c icns "${ICONSET_DIR}" -o "${RESOURCES_DIR}/AppIcon.icns"
    rm -rf "${ICONSET_DIR}"
fi

if command -v codesign >/dev/null 2>&1; then
    echo "==> Ad-hoc signing ${APP_BUNDLE}..."
    codesign --force --deep --sign - "${APP_BUNDLE}"
fi

echo ""
echo "Built successfully: ${APP_BUNDLE}"
echo ""
echo "Next steps:"
echo "  1. Install to Applications (required for Start at Login via SMAppService):"
echo "       cp -R \"${APP_BUNDLE}\" /Applications/"
echo "  2. Launch the app:"
echo "       open \"/Applications/${APP_NAME}.app\""
