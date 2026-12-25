#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="PulseBar"
BUNDLE_ID="com.pulsebar.app"
VERSION="1.0.0"
BUILD_NUMBER="1"

RESOURCES_DIR="${ROOT_DIR}/Resources"
ICON_SOURCE="${RESOURCES_DIR}/AppIconSource.jpg"
ICONSET_DIR="${RESOURCES_DIR}/AppIcon.iconset"
ICNS_PATH="${RESOURCES_DIR}/AppIcon.icns"

DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RES_DIR="${CONTENTS_DIR}/Resources"

INSTALL_TO_APPS=false
LAUNCH_AFTER_BUILD=false
BUILD_UNIVERSAL=true
CREATE_ZIP=false

for arg in "$@"; do
  case "$arg" in
    --install)
      INSTALL_TO_APPS=true
      ;;
    --run)
      LAUNCH_AFTER_BUILD=true
      ;;
    --native)
      BUILD_UNIVERSAL=false
      ;;
    --zip)
      CREATE_ZIP=true
      ;;
  esac
done

echo "==> [1/4] Preparing macOS AppIcon.icns..."
if [[ -f "${ICON_SOURCE}" ]]; then
  if [[ ! -f "${ICNS_PATH}" || "${ICON_SOURCE}" -nt "${ICNS_PATH}" || "${ROOT_DIR}/scripts/generate_icon.swift" -nt "${ICNS_PATH}" ]]; then
    swift "${ROOT_DIR}/scripts/generate_icon.swift" "${ICON_SOURCE}" "${ICONSET_DIR}"
    iconutil -c icns "${ICONSET_DIR}" -o "${ICNS_PATH}"
    rm -rf "${ICONSET_DIR}"
    echo "    Built ${ICNS_PATH}"
  else
    echo "    Using cached ${ICNS_PATH}"
  fi
else
  echo "    Warning: ${ICON_SOURCE} not found; building without custom icon"
fi

echo "==> [2/4] Building SwiftPM Release binary (macOS 13.0+ Universal 2: arm64 + x86_64)..."
cd "${ROOT_DIR}"
if [[ "${BUILD_UNIVERSAL}" == "true" ]]; then
  swift build -c release --arch arm64 --arch x86_64
  BIN_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/${APP_NAME}"
else
  swift build -c release
  BIN_PATH="$(swift build -c release --show-bin-path)/${APP_NAME}"
fi

if [[ ! -x "${BIN_PATH}" ]]; then
  echo "Error: Release binary not found at ${BIN_PATH}" >&2
  exit 1
fi
lipo -info "${BIN_PATH}"

echo "==> [3/4] Assembling ${APP_BUNDLE}..."
rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RES_DIR}"

cp "${BIN_PATH}" "${MACOS_DIR}/${APP_NAME}"
chmod +x "${MACOS_DIR}/${APP_NAME}"

if [[ -f "${ICNS_PATH}" ]]; then
  cp "${ICNS_PATH}" "${RES_DIR}/AppIcon.icns"
fi

# Bundle NetworkDoctor scripts, common library, and 10 SHA-256 verified root certificates
DOCTOR_SRC="${RESOURCES_DIR}/NetworkDoctor"
DOCTOR_DST="${RES_DIR}/NetworkDoctor"
DOCTOR_VERSION="1.3.0"
if [[ -d "${DOCTOR_SRC}" ]]; then
  mkdir -p "${DOCTOR_DST}/lib"
  for s in diagnose.sh repair.sh restore.sh; do
    sed "s/@APP_VERSION@/${DOCTOR_VERSION}/g" "${DOCTOR_SRC}/${s}" > "${DOCTOR_DST}/${s}"
    chmod +x "${DOCTOR_DST}/${s}"
  done
  sed "s/@APP_VERSION@/${DOCTOR_VERSION}/g" "${DOCTOR_SRC}/lib/common.sh" > "${DOCTOR_DST}/lib/common.sh"
  chmod +x "${DOCTOR_DST}/lib/common.sh"
  cp -R "${DOCTOR_SRC}/certs" "${DOCTOR_DST}/certs"
  echo "    Bundled NetworkDoctor scripts & 10 root certificates"
fi

cat > "${CONTENTS_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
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
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
EOF

echo "==> [4/4] Ad-hoc code signing ${APP_BUNDLE}..."
codesign --force --deep --sign - "${APP_BUNDLE}"

echo ""
echo "✅ Build succeeded: ${APP_BUNDLE}"

if [[ "${CREATE_ZIP}" == "true" ]]; then
  ARCH_SUFFIX="Universal"
  if [[ "${BUILD_UNIVERSAL}" != "true" ]]; then
    ARCH_SUFFIX="$(uname -m)"
  fi
  ZIP_NAME="${APP_NAME}-v${VERSION}-macOS-${ARCH_SUFFIX}.zip"
  ZIP_PATH="${DIST_DIR}/${ZIP_NAME}"
  rm -f "${ZIP_PATH}" "${DIST_DIR}/SHA256SUMS.txt"
  echo "==> Packaging Release archive: ${ZIP_PATH}..."
  ditto -c -k --sequesterRsrc --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"
  (cd "${DIST_DIR}" && shasum -a 256 "${ZIP_NAME}" > SHA256SUMS.txt)
  ls -lh "${ZIP_PATH}"
  cat "${DIST_DIR}/SHA256SUMS.txt"
fi

if [[ "${INSTALL_TO_APPS}" == "true" ]]; then
  echo "==> Installing to /Applications/${APP_NAME}.app..."
  rm -rf "/Applications/${APP_NAME}.app"
  cp -R "${APP_BUNDLE}" "/Applications/${APP_NAME}.app"
  echo "✅ Installed to /Applications/${APP_NAME}.app"
  if [[ "${LAUNCH_AFTER_BUILD}" == "true" ]]; then
    open "/Applications/${APP_NAME}.app"
  fi
elif [[ "${LAUNCH_AFTER_BUILD}" == "true" ]]; then
  open "${APP_BUNDLE}"
fi
