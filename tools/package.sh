#!/usr/bin/env bash
# Assemble dist/mpm.app from the SwiftPM release build and the vendored Apple
# silicon mpm binary, then zip it as dist/mpm.zip. Ad-hoc signed for local use
# only: the bundle has no Developer ID signature and is not notarized.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# The version that bump-my-version writes into the sources of the app.
SOURCE_VERSION="$(sed -n 's/.*static let current = "\([^"]*\)".*/\1/p' "${ROOT}/Sources/mpm-app/AppVersion.swift")"
if [[ -z "${SOURCE_VERSION}" ]]; then
	echo "Sources/mpm-app/AppVersion.swift holds no version." >&2
	exit 1
fi
# The release workflow passes the version of the release it builds: the sources
# of that release must carry it.
VERSION="${VERSION:-${SOURCE_VERSION}}"
if [[ "${VERSION}" != "${SOURCE_VERSION}" ]]; then
	echo "The release version ${VERSION} is not the version of the sources, ${SOURCE_VERSION}." >&2
	exit 1
fi
BUILD_NUMBER="${BUILD_NUMBER:-1}"
BUNDLE_ID="${BUNDLE_ID:-com.deldycke.mpm}"
APP_DIR="${ROOT}/dist/mpm.app"

python3 "${ROOT}/tools/vendor_mpm.py"
swift build --configuration release --package-path "${ROOT}"

rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
cp "${ROOT}/.build/release/mpm-app" "${APP_DIR}/Contents/MacOS/mpm-app"
cp "${ROOT}/vendor/bin/mpm-arm64.bin" "${APP_DIR}/Contents/Resources/mpm-arm64.bin"

cat >"${APP_DIR}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>mpm-app</string>
	<key>CFBundleIdentifier</key>
	<string>${BUNDLE_ID}</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>mpm</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${VERSION}</string>
	<key>CFBundleVersion</key>
	<string>${BUILD_NUMBER}</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.utilities</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSHumanReadableCopyright</key>
	<string>© Kevin Deldycke</string>
</dict>
</plist>
PLIST

# Sign nested executables first, then the bundle (no deprecated --deep).
codesign --force --sign - "${APP_DIR}/Contents/Resources/mpm-arm64.bin"
codesign --force --sign - "${APP_DIR}"

# ditto keeps the file modes and the signed layout of the bundle, which an
# upload of the bare folder as a CI artifact does not.
ZIP_PATH="${ROOT}/dist/mpm.zip"
rm -f "${ZIP_PATH}"
ditto -c -k --keepParent "${APP_DIR}" "${ZIP_PATH}"

echo "Built ${APP_DIR} and ${ZIP_PATH}"
