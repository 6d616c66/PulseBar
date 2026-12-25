#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="PulseBar"
BUNDLE_ID="com.pulsebar.app"
VERSION="1.0.0"
BUILD_NUMBER="1"
DOCTOR_VERSION="1.3.0"

RESOURCES_DIR="${ROOT_DIR}/Resources"
ICON_SOURCE="${RESOURCES_DIR}/AppIconSource.jpg"
ICONSET_DIR="${RESOURCES_DIR}/AppIcon.iconset"
ICNS_PATH="${RESOURCES_DIR}/AppIcon.icns"
DIST_DIR="${ROOT_DIR}/dist"

INSTALL_TO_APPS=false
LAUNCH_AFTER_BUILD=false
CREATE_ZIP=false
BUILD_MODE="native" # native | arm64 | x86_64 | split | universal

while [[ $# -gt 0 ]]; do
  case "$1" in
    --install)
      INSTALL_TO_APPS=true
      ;;
    --run)
      LAUNCH_AFTER_BUILD=true
      ;;
    --zip)
      CREATE_ZIP=true
      ;;
    --split|--all)
      BUILD_MODE="split"
      ;;
    --universal)
      BUILD_MODE="universal"
      ;;
    --native)
      BUILD_MODE="native"
      ;;
    --arch)
      shift
      BUILD_MODE="${1:-native}"
      ;;
    --arm64)
      BUILD_MODE="arm64"
      ;;
    --x86_64|--intel)
      BUILD_MODE="x86_64"
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 [--split|--arm64|--x86_64|--universal|--native] [--zip] [--install] [--run]" >&2
      exit 1
      ;;
  esac
  shift
done

prepare_icon() {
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
}

assemble_bundle() {
  local bin_path="$1"
  local app_bundle="$2"
  local contents_dir="${app_bundle}/Contents"
  local macos_dir="${contents_dir}/MacOS"
  local res_dir="${contents_dir}/Resources"

  rm -rf "${app_bundle}"
  mkdir -p "${macos_dir}" "${res_dir}"

  cp "${bin_path}" "${macos_dir}/${APP_NAME}"
  chmod +x "${macos_dir}/${APP_NAME}"

  if [[ -f "${ICNS_PATH}" ]]; then
    cp "${ICNS_PATH}" "${res_dir}/AppIcon.icns"
  fi

  local doctor_src="${RESOURCES_DIR}/NetworkDoctor"
  local doctor_dst="${res_dir}/NetworkDoctor"
  if [[ -d "${doctor_src}" ]]; then
    mkdir -p "${doctor_dst}/lib"
    for s in diagnose.sh repair.sh restore.sh; do
      sed "s/@APP_VERSION@/${DOCTOR_VERSION}/g" "${doctor_src}/${s}" > "${doctor_dst}/${s}"
      chmod +x "${doctor_dst}/${s}"
    done
    sed "s/@APP_VERSION@/${DOCTOR_VERSION}/g" "${doctor_src}/lib/common.sh" > "${doctor_dst}/lib/common.sh"
    chmod +x "${doctor_dst}/lib/common.sh"
    cp -R "${doctor_src}/certs" "${doctor_dst}/certs"
  fi

  cat > "${contents_dir}/Info.plist" <<EOF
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

  codesign --force --deep --sign - "${app_bundle}" >/dev/null 2>&1
  codesign --verify --deep --strict "${app_bundle}"
}

build_single_arch() {
  local arch="$1"
  local label="$2"
  local stage_dir="$3"
  local zip_suffix="$4"

  echo "==> Building macOS 13.0+ Release binary (${label}: ${arch})..."
  cd "${ROOT_DIR}"
  swift build -c release --arch "${arch}"
  local bin_path
  bin_path="$(swift build -c release --arch "${arch}" --show-bin-path)/${APP_NAME}"

  if [[ ! -x "${bin_path}" ]]; then
    echo "Error: Release binary not found at ${bin_path}" >&2
    exit 1
  fi

  mkdir -p "${stage_dir}"
  local app_bundle="${stage_dir}/${APP_NAME}.app"
  assemble_bundle "${bin_path}" "${app_bundle}"
  echo "    ✅ Built & signed: ${app_bundle}"
  lipo -info "${app_bundle}/Contents/MacOS/${APP_NAME}"

  if [[ "${CREATE_ZIP}" == "true" ]]; then
    local zip_name="${APP_NAME}-v${VERSION}-macOS-${zip_suffix}.zip"
    local zip_path="${DIST_DIR}/${zip_name}"
    rm -f "${zip_path}"
    ditto -c -k --sequesterRsrc --keepParent "${app_bundle}" "${zip_path}"
    echo "    📦 Packaged: ${zip_path} ($(du -h "${zip_path}" | awk '{print $1}'))"
    CREATED_ZIPS+=("${zip_name}")
  fi
}

prepare_icon
mkdir -p "${DIST_DIR}"
CREATED_ZIPS=()
PRIMARY_APP="${DIST_DIR}/${APP_NAME}.app"

case "${BUILD_MODE}" in
  split)
    echo "==> [2/4] Building separate Apple Silicon (arm64) & Intel (x86_64) packages..."
    build_single_arch "arm64"  "Apple Silicon" "${DIST_DIR}/AppleSilicon" "AppleSilicon-arm64"
    build_single_arch "x86_64" "Intel"         "${DIST_DIR}/Intel"        "Intel-x86_64"

    # Keep host-native .app at dist/PulseBar.app for convenient local launch/install
    HOST_ARCH="$(uname -m)"
    rm -rf "${PRIMARY_APP}"
    if [[ "${HOST_ARCH}" == "arm64" ]]; then
      cp -R "${DIST_DIR}/AppleSilicon/${APP_NAME}.app" "${PRIMARY_APP}"
    else
      cp -R "${DIST_DIR}/Intel/${APP_NAME}.app" "${PRIMARY_APP}"
    fi
    ;;

  arm64)
    echo "==> [2/4] Building Apple Silicon (arm64) package..."
    build_single_arch "arm64" "Apple Silicon" "${DIST_DIR}" "AppleSilicon-arm64"
    ;;

  x86_64)
    echo "==> [2/4] Building Intel (x86_64) package..."
    build_single_arch "x86_64" "Intel" "${DIST_DIR}" "Intel-x86_64"
    ;;

  universal)
    echo "==> [2/4] Building Universal 2 (arm64 + x86_64) package..."
    cd "${ROOT_DIR}"
    swift build -c release --arch arm64 --arch x86_64
    BIN_PATH="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/${APP_NAME}"
    assemble_bundle "${BIN_PATH}" "${PRIMARY_APP}"
    echo "    ✅ Built & signed: ${PRIMARY_APP}"
    lipo -info "${PRIMARY_APP}/Contents/MacOS/${APP_NAME}"
    if [[ "${CREATE_ZIP}" == "true" ]]; then
      ZIP_NAME="${APP_NAME}-v${VERSION}-macOS-Universal.zip"
      rm -f "${DIST_DIR}/${ZIP_NAME}"
      ditto -c -k --sequesterRsrc --keepParent "${PRIMARY_APP}" "${DIST_DIR}/${ZIP_NAME}"
      CREATED_ZIPS+=("${ZIP_NAME}")
    fi
    ;;

  native)
    HOST_ARCH="$(uname -m)"
    if [[ "${HOST_ARCH}" == "arm64" ]]; then
      build_single_arch "arm64" "Apple Silicon" "${DIST_DIR}" "AppleSilicon-arm64"
    else
      build_single_arch "x86_64" "Intel" "${DIST_DIR}" "Intel-x86_64"
    fi
    ;;

  *)
    echo "Error: Unsupported build mode '${BUILD_MODE}'" >&2
    exit 1
    ;;
esac

if [[ "${CREATE_ZIP}" == "true" && ${#CREATED_ZIPS[@]} -gt 0 ]]; then
  echo "==> [3/4] Generating SHA256SUMS.txt..."
  (
    cd "${DIST_DIR}"
    rm -f SHA256SUMS.txt
    for z in "${CREATED_ZIPS[@]}"; do
      shasum -a 256 "$z" >> SHA256SUMS.txt
    done
  )
  cat "${DIST_DIR}/SHA256SUMS.txt"
fi

echo "==> [4/4] Done!"

if [[ "${INSTALL_TO_APPS}" == "true" ]]; then
  echo "==> Installing to /Applications/${APP_NAME}.app..."
  rm -rf "/Applications/${APP_NAME}.app"
  cp -R "${PRIMARY_APP}" "/Applications/${APP_NAME}.app"
  echo "✅ Installed to /Applications/${APP_NAME}.app"
  if [[ "${LAUNCH_AFTER_BUILD}" == "true" ]]; then
    open "/Applications/${APP_NAME}.app"
  fi
elif [[ "${LAUNCH_AFTER_BUILD}" == "true" ]]; then
  open "${PRIMARY_APP}"
fi
