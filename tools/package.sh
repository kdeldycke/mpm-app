#!/usr/bin/env bash
# Assemble dist/mpm.app from the SwiftPM release build and the vendored Apple
# silicon mpm binary, then pack it as dist/mpm.dmg. Ad-hoc signed for local use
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

# Pack assets/app-icon-1024.png into the .icns that CFBundleIconFile names.
# sips and iconutil ship with macOS, and iconutil reads a folder only when its
# name ends with `.iconset`.
WORK_DIR="$(mktemp -d)"
ICONSET_DIR="${WORK_DIR}/mpm.iconset"
mkdir -p "${ICONSET_DIR}"
trap 'rm -rf "${WORK_DIR}"' EXIT
for spec in \
	16:icon_16x16 32:icon_16x16@2x \
	32:icon_32x32 64:icon_32x32@2x \
	128:icon_128x128 256:icon_128x128@2x \
	256:icon_256x256 512:icon_256x256@2x \
	512:icon_512x512 1024:icon_512x512@2x; do
	sips -z "${spec%%:*}" "${spec%%:*}" "${ROOT}/assets/app-icon-1024.png" \
		--out "${ICONSET_DIR}/${spec#*:}.png" >/dev/null
done
iconutil --convert icns "${ICONSET_DIR}" --output "${APP_DIR}/Contents/Resources/mpm.icns"

cat >"${APP_DIR}/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>mpm-app</string>
	<key>CFBundleIdentifier</key>
	<string>${BUNDLE_ID}</string>
	<key>CFBundleIconFile</key>
	<string>mpm</string>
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

# The image holds the app beside an Applications shortcut, the target a user
# drags it onto. ditto keeps the file modes and the signed layout of the bundle.
STAGE_DIR="${WORK_DIR}/stage"
mkdir -p "${STAGE_DIR}"
ln -s /Applications "${STAGE_DIR}/Applications"
ditto "${APP_DIR}" "${STAGE_DIR}/mpm.app"
DMG_PATH="${ROOT}/dist/mpm.dmg"
rm -f "${DMG_PATH}"
# The volume carries the version, so two mounted releases stay apart in the
# Finder sidebar.
hdiutil create -quiet -volname "mpm ${VERSION}" -srcfolder "${STAGE_DIR}" -format UDZO -ov "${DMG_PATH}"

echo "Built ${APP_DIR} and ${DMG_PATH}"
