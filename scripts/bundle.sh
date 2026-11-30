#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="DiskBloom"
BUNDLE_ID="com.vcdx71.DiskBloom"
VERSION="${VERSION:-1.0.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
BUILD_DIR="${REPO_ROOT}/dist"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
INSTALL_TO_APPLICATIONS="${INSTALL_TO_APPLICATIONS:-1}"
UNIVERSAL="${UNIVERSAL:-0}"
PACKAGE_RELEASE="${PACKAGE_RELEASE:-0}"

cd "${REPO_ROOT}"

BUILD_ARGS=(-c release --product "${APP_NAME}")
ARCH_LABEL="$(uname -m)"
if [[ "${UNIVERSAL}" == "1" ]]; then
  BUILD_ARGS+=(--arch arm64 --arch x86_64)
  ARCH_LABEL="universal"
fi

echo "==> Building ${APP_NAME} v${VERSION} (${ARCH_LABEL})..."
swift build "${BUILD_ARGS[@]}"

SHOW_BIN_ARGS=(-c release --show-bin-path)
if [[ "${UNIVERSAL}" == "1" ]]; then
  SHOW_BIN_ARGS+=(--arch arm64 --arch x86_64)
fi
BIN_PATH="$(swift build "${SHOW_BIN_ARGS[@]}")/${APP_NAME}"
if [[ ! -f "${BIN_PATH}" ]]; then
  echo "Error: Built executable not found at ${BIN_PATH}" >&2
  exit 1
fi

echo "==> Generating AppIcon.icns..."
ICONSET_DIR="${BUILD_DIR}/AppIcon.iconset"
ICNS_PATH="${BUILD_DIR}/AppIcon.icns"
mkdir -p "${BUILD_DIR}"
swift "${REPO_ROOT}/scripts/generate_icon.swift" "${ICONSET_DIR}"
iconutil -c icns "${ICONSET_DIR}" -o "${ICNS_PATH}"
rm -rf "${ICONSET_DIR}"

echo "==> Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${APP_BUNDLE}/Contents/MacOS" "${APP_BUNDLE}/Contents/Resources"

cp "${BIN_PATH}" "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
chmod +x "${APP_BUNDLE}/Contents/MacOS/${APP_NAME}"
cp "${ICNS_PATH}" "${APP_BUNDLE}/Contents/Resources/AppIcon.icns"
rm -f "${ICNS_PATH}"

cat > "${APP_BUNDLE}/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>15.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
EOF

echo "==> Ad-hoc codesigning ${APP_BUNDLE}..."
codesign --force --deep --sign - "${APP_BUNDLE}"
codesign --verify --deep --strict "${APP_BUNDLE}"

if [[ "${PACKAGE_RELEASE}" == "1" ]]; then
  ZIP_PATH="${BUILD_DIR}/${APP_NAME}-v${VERSION}-macOS-${ARCH_LABEL}.zip"
  DMG_PATH="${BUILD_DIR}/${APP_NAME}-v${VERSION}-macOS-${ARCH_LABEL}.dmg"
  DMG_STAGE="${BUILD_DIR}/dmg-stage"

  echo "==> Packaging ${ZIP_PATH}..."
  rm -f "${ZIP_PATH}" "${DMG_PATH}" "${BUILD_DIR}/SHA256SUMS.txt"
  ditto -c -k --sequesterRsrc --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"

  echo "==> Packaging ${DMG_PATH}..."
  rm -rf "${DMG_STAGE}"
  mkdir -p "${DMG_STAGE}"
  cp -R "${APP_BUNDLE}" "${DMG_STAGE}/${APP_NAME}.app"
  ln -s /Applications "${DMG_STAGE}/Applications"
  hdiutil create \
    -volname "${APP_NAME} ${VERSION}" \
    -srcfolder "${DMG_STAGE}" \
    -ov \
    -format UDZO \
    "${DMG_PATH}"
  rm -rf "${DMG_STAGE}"

  (cd "${BUILD_DIR}" && shasum -a 256 "$(basename "${ZIP_PATH}")" "$(basename "${DMG_PATH}")" > SHA256SUMS.txt)
  echo "✅ Packaged release assets:"
  ls -lh "${ZIP_PATH}" "${DMG_PATH}" "${BUILD_DIR}/SHA256SUMS.txt"
fi

if [[ "${INSTALL_TO_APPLICATIONS}" == "1" ]]; then
  TARGET="/Applications/${APP_NAME}.app"
  echo "==> Installing to ${TARGET}..."
  rm -rf "${TARGET}"
  cp -R "${APP_BUNDLE}" "${TARGET}"
  echo "✅ Installed ${TARGET}"
else
  echo "✅ Built ${APP_BUNDLE}"
fi
