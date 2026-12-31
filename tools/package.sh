#!/usr/bin/env bash
# Assemble dist/mpm.app from the SwiftPM release build, its Sparkle framework and
# the vendored Apple silicon mpm binary, then pack it as dist/mpm.dmg.
#
# With the five Developer ID secrets in its environment, the script signs the
# bundle with that certificate and the hardened runtime. Without them, it signs
# the bundle ad-hoc, so that a pull request from a fork still builds.
# NOTARIZE=true also has Apple notarize the bundle and staples the ticket to it,
# as a release build does: it needs the secrets, and refuses the ad-hoc path.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# The version that bump-my-version writes into the sources of the app.
SOURCE_VERSION="$(sed -n 's/.*static let current = "\([^"]*\)".*/\1/p' "${ROOT}/Sources/mpm-app/AppVersion.swift")"
if [[ -z "${SOURCE_VERSION}" ]]; then
	echo "Sources/mpm-app/AppVersion.swift holds no version." >&2
	exit 1
fi
# The copyright notice that the About pane of the app shows.
COPYRIGHT="$(sed -n 's/.*static let copyright = "\([^"]*\)".*/\1/p' "${ROOT}/Sources/mpm-app/AppVersion.swift")"
if [[ -z "${COPYRIGHT}" ]]; then
	echo "Sources/mpm-app/AppVersion.swift holds no copyright notice." >&2
	exit 1
fi
# The release workflow passes the version of the release it builds: the sources
# of that release must carry it.
VERSION="${VERSION:-${SOURCE_VERSION}}"
if [[ "${VERSION}" != "${SOURCE_VERSION}" ]]; then
	echo "The release version ${VERSION} is not the version of the sources, ${SOURCE_VERSION}." >&2
	exit 1
fi
# Sparkle offers a release whose `sparkle:version` is higher than this build
# number. The release workflow passes the number of its run. A local build
# takes the number of the newest release in the update feed, so Sparkle offers
# it only a later release, never one older than its sources.
NEWEST_BUILD="$(sed -n 's/.*<sparkle:version>\([0-9]*\)<\/sparkle:version>.*/\1/p' "${ROOT}/docs/appcast.xml" | sort -n | tail -n 1)"
BUILD_NUMBER="${BUILD_NUMBER:-${NEWEST_BUILD:-1}}"
# The bundle ID comes from mpm.run, the domain that also serves the update feed.
# Releases up to 0.2.0 used com.deldycke.mpm: Casks/mpm.rb zaps what both left.
BUNDLE_ID="${BUNDLE_ID:-run.mpm.app}"
APP_DIR="${ROOT}/dist/mpm.app"

# Where Sparkle reads the update feed, and the public half of the EdDSA key pair
# that signs each update. Every shipped copy keeps both, so neither may change.
# An ad-hoc build gets a new code signature each time, so Sparkle accepts an
# update on this key alone. Sparkle `2.10.1` logs that the code signatures of
# the two builds differ, then installs the update once its EdDSA signature
# checks. Sparkle also installs an update from an ad-hoc build to a Developer ID
# build. It then skips the atomic swap and the Gatekeeper scan, because the old
# `Autoupdate` is not signed with the identity of the new app. It installs an
# update with another bundle ID too, in place of the old app: it finds the new
# app in the image by its file name. The settings of the old ID stay in their
# own domain, which the new ID does not read. Between two Developer ID builds,
# Sparkle logs no mismatch of code signatures, and does the swap and the scan.
# After each release, update-test.yaml replays the update from the release
# before, through the live feed.
# Sparkle's `generate_keys --account mpm-app -p` prints the key from the
# keychain that holds its private half.
SPARKLE_FEED_URL="https://mpm.run/app/appcast.xml"
SPARKLE_PUBLIC_ED_KEY="H1JMhSAHVeZMHjnsyPqaihaKQDgZeAItCheZaxldWsE="

# The team of the Developer ID certificate. The script signs with no other team,
# so a certificate of another team in the secrets fails the build.
DEVELOPER_TEAM_ID="S87VL9BGYH"

# The Developer ID path needs all five secrets, and the ad-hoc path none. The
# check runs before the build, so that a wrong set of secrets fails at once.
SIGNING_SECRETS=(DEVELOPER_ID_P12 DEVELOPER_ID_P12_PASSWORD NOTARY_ISSUER_ID NOTARY_KEY NOTARY_KEY_ID)
secrets_set=0
for name in "${SIGNING_SECRETS[@]}"; do
	if [[ -n "${!name:-}" ]]; then
		secrets_set=$((secrets_set + 1))
	fi
done
if [[ "${secrets_set}" -eq "${#SIGNING_SECRETS[@]}" ]]; then
	SIGNING="developer-id"
elif [[ "${secrets_set}" -eq 0 ]]; then
	SIGNING="ad-hoc"
else
	echo "Only ${secrets_set} of the ${#SIGNING_SECRETS[@]} Developer ID secrets are set: ${SIGNING_SECRETS[*]}." >&2
	exit 1
fi
NOTARIZE="${NOTARIZE:-false}"
if [[ "${SIGNING}" == "ad-hoc" && "${NOTARIZE}" == "true" ]]; then
	echo "NOTARIZE is true, and no Developer ID secret is set." >&2
	exit 1
fi
echo "Signing: ${SIGNING}, notarize: ${NOTARIZE}"

python3 "${ROOT}/tools/vendor_mpm.py"
# Under the Command Line Tools, the default build system of SwiftPM records the
# deployment target as the SDK version of the app, and macOS then draws the
# app in the design of macOS 14. The native build system records the SDK.
if [[ "$(xcode-select --print-path)" == /Library/Developer/CommandLineTools ]]; then
	swift build --configuration release --package-path "${ROOT}" --build-system native
else
	swift build --configuration release --package-path "${ROOT}"
fi

rm -rf "${APP_DIR}"
mkdir -p "${APP_DIR}/Contents/MacOS" "${APP_DIR}/Contents/Resources"
cp "${ROOT}/.build/release/mpm-app" "${APP_DIR}/Contents/MacOS/mpm-app"
cp "${ROOT}/vendor/bin/mpm-arm64.bin" "${APP_DIR}/Contents/Resources/mpm-arm64.bin"
# The text of the license, so that each copy of the app carries it. The `.txt`
# extension lets the Finder open it in a text editor.
cp "${ROOT}/license" "${APP_DIR}/Contents/Resources/license.txt"

# Sparkle without its XPC services, which only a sandboxed app uses.
SPARKLE_DIR="${APP_DIR}/Contents/Frameworks/Sparkle.framework"
mkdir -p "${APP_DIR}/Contents/Frameworks"
ditto "${ROOT}/.build/release/Sparkle.framework" "${SPARKLE_DIR}"
rm -rf "${SPARKLE_DIR}/XPCServices" "${SPARKLE_DIR}/Versions/B/XPCServices"

# SwiftPM points rpaths of the executable at its build tree, where it put the
# framework. Replace them with the folder of the bundle that holds it.
EXECUTABLE="${APP_DIR}/Contents/MacOS/mpm-app"
while IFS= read -r rpath; do
	if [[ "${rpath}" == "${ROOT}/.build/"* ]]; then
		install_name_tool -delete_rpath "${rpath}" "${EXECUTABLE}"
	fi
done < <(otool -l "${EXECUTABLE}" | sed -n 's/^ *path \(.*\) (offset [0-9]*)$/\1/p')
install_name_tool -add_rpath "@executable_path/../Frameworks" "${EXECUTABLE}"

# Pack docs/assets/app-icon-1024.png into the .icns that CFBundleIconFile names.
# sips and iconutil ship with macOS, and iconutil reads a folder only when its
# name ends with `.iconset`.
WORK_DIR="$(mktemp -d)"
ICONSET_DIR="${WORK_DIR}/mpm.iconset"
mkdir -p "${ICONSET_DIR}"
# The keychain of the Developer ID path lives in the work folder. The cleanup
# puts back the search list of the user's keychains, then deletes it.
KEYCHAIN="${WORK_DIR}/signing.keychain-db"
SEARCH_LIST=()
cleanup() {
	if [[ -e "${KEYCHAIN}" ]]; then
		security list-keychains -d user -s ${SEARCH_LIST[@]+"${SEARCH_LIST[@]}"} || true
		security delete-keychain "${KEYCHAIN}" || true
	fi
	rm -rf "${WORK_DIR}"
}
trap cleanup EXIT
for spec in \
	16:icon_16x16 32:icon_16x16@2x \
	32:icon_32x32 64:icon_32x32@2x \
	128:icon_128x128 256:icon_128x128@2x \
	256:icon_256x256 512:icon_256x256@2x \
	512:icon_512x512 1024:icon_512x512@2x; do
	sips -z "${spec%%:*}" "${spec%%:*}" "${ROOT}/docs/assets/app-icon-1024.png" \
		--out "${ICONSET_DIR}/${spec#*:}.png" >/dev/null
done
iconutil --convert icns "${ICONSET_DIR}" --output "${APP_DIR}/Contents/Resources/mpm.icns"

# `SUEnableAutomaticChecks` skips the question that Sparkle asks on the second
# launch: the app checks for updates until its settings turn that off.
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
	<string>${COPYRIGHT}</string>
	<key>SUEnableAutomaticChecks</key>
	<true/>
	<key>SUFeedURL</key>
	<string>${SPARKLE_FEED_URL}</string>
	<key>SUPublicEDKey</key>
	<string>${SPARKLE_PUBLIC_ED_KEY}</string>
</dict>
</plist>
PLIST

if [[ "${SIGNING}" == "developer-id" ]]; then
	# A keychain of its own holds the certificate, ahead of the user's keychains
	# in the search list.
	while IFS= read -r line; do
		line="${line#"${line%%[![:space:]]*}"}"
		line="${line#\"}"
		SEARCH_LIST+=("${line%\"}")
	done < <(security list-keychains -d user)
	KEYCHAIN_PASSWORD="$(uuidgen)"
	security create-keychain -p "${KEYCHAIN_PASSWORD}" "${KEYCHAIN}"
	security set-keychain-settings -lut 3600 "${KEYCHAIN}"
	security unlock-keychain -p "${KEYCHAIN_PASSWORD}" "${KEYCHAIN}"
	security list-keychains -d user -s "${KEYCHAIN}" ${SEARCH_LIST[@]+"${SEARCH_LIST[@]}"}
	P12_PATH="${WORK_DIR}/developer-id.p12"
	(umask 077 && printf '%s' "${DEVELOPER_ID_P12}" | base64 --decode >"${P12_PATH}")
	security import "${P12_PATH}" -k "${KEYCHAIN}" -P "${DEVELOPER_ID_P12_PASSWORD}" -T /usr/bin/codesign >/dev/null
	rm -f "${P12_PATH}"
	# Lets codesign use the key with no prompt.
	security set-key-partition-list -S apple-tool:,apple: -s -k "${KEYCHAIN_PASSWORD}" "${KEYCHAIN}" >/dev/null
	IDENTITY="$(security find-identity -v -p codesigning "${KEYCHAIN}" |
		sed -n "s/^ *[0-9]*) \([0-9A-F]\{40\}\) \"Developer ID Application: .* (${DEVELOPER_TEAM_ID})\"$/\1/p" |
		head -n 1 || true)"
	if [[ -z "${IDENTITY}" ]]; then
		echo "DEVELOPER_ID_P12 holds no valid Developer ID Application identity of team ${DEVELOPER_TEAM_ID}." >&2
		echo "Its chain needs Apple's Developer ID G2 intermediate: https://www.apple.com/certificateauthority/DeveloperIDG2CA.cer" >&2
		security find-identity -p codesigning "${KEYCHAIN}" >&2
		exit 1
	fi
	sign() {
		codesign --force --sign "${IDENTITY}" --keychain "${KEYCHAIN}" --options runtime --timestamp "$@"
	}
else
	sign() {
		codesign --force --sign - "$@"
	}
fi

# Sign nested code first, then the bundle (no deprecated --deep). The helpers of
# Sparkle go before its framework, in the order that Sparkle documents.
sign "${APP_DIR}/Contents/Resources/mpm-arm64.bin"
sign "${SPARKLE_DIR}/Versions/B/Autoupdate"
sign "${SPARKLE_DIR}/Versions/B/Updater.app"
sign "${SPARKLE_DIR}"
sign "${APP_DIR}"

if [[ "${NOTARIZE}" == "true" ]]; then
	# The notary service reads a zip of the bundle. Its ticket then goes into the
	# bundle, so that Gatekeeper also accepts a copy that opens offline.
	ZIP_PATH="${WORK_DIR}/mpm.zip"
	ditto -c -k --keepParent "${APP_DIR}" "${ZIP_PATH}"
	NOTARY_KEY_PATH="${WORK_DIR}/notary-key.p8"
	(umask 077 && printf '%s\n' "${NOTARY_KEY}" >"${NOTARY_KEY_PATH}")
	NOTARY_AUTH=(--key "${NOTARY_KEY_PATH}" --key-id "${NOTARY_KEY_ID}" --issuer "${NOTARY_ISSUER_ID}")
	# The status in the JSON answer decides, whatever the exit status. In
	# December 2026, Apple took about 17 minutes for one submission, and over 20
	# minutes for each of the first two submissions of the team.
	xcrun notarytool submit "${ZIP_PATH}" "${NOTARY_AUTH[@]}" --wait --timeout 60m --output-format json \
		>"${WORK_DIR}/notary.json" || true
	status="$(plutil -extract status raw -o - "${WORK_DIR}/notary.json" 2>/dev/null || true)"
	if [[ "${status}" != "Accepted" ]]; then
		cat "${WORK_DIR}/notary.json" >&2
		submission="$(plutil -extract id raw -o - "${WORK_DIR}/notary.json" 2>/dev/null || true)"
		if [[ -n "${submission}" ]]; then
			xcrun notarytool log "${submission}" "${NOTARY_AUTH[@]}" >&2 || true
		fi
		echo "The notary service did not accept the app: ${status:-no status}." >&2
		exit 1
	fi
	# A new ticket can take a moment to reach the server that stapler reads.
	for attempt in 1 2 3 4 5; do
		if xcrun stapler staple "${APP_DIR}"; then
			break
		fi
		if [[ "${attempt}" -eq 5 ]]; then
			echo "stapler found no ticket for the app." >&2
			exit 1
		fi
		sleep 15
	done
	xcrun stapler validate "${APP_DIR}"
	# The assessment needs Gatekeeper on, which a runner can have off.
	if [[ "$(spctl --status 2>&1)" == *'assessments enabled'* ]]; then
		spctl --assess --type execute --verbose=2 "${APP_DIR}" 2>&1 | tee "${WORK_DIR}/spctl.txt"
		grep --quiet '^source=Notarized Developer ID$' "${WORK_DIR}/spctl.txt"
	else
		echo "Gatekeeper assessments are off: no spctl check." >&2
	fi
fi

# The image holds the app beside an Applications shortcut, the target a user
# drags it onto, and the text of the license. ditto keeps the file modes and the
# signed layout of the bundle.
STAGE_DIR="${WORK_DIR}/stage"
mkdir -p "${STAGE_DIR}"
ln -s /Applications "${STAGE_DIR}/Applications"
ditto "${APP_DIR}" "${STAGE_DIR}/mpm.app"
cp "${ROOT}/license" "${STAGE_DIR}/license.txt"
DMG_PATH="${ROOT}/dist/mpm.dmg"
rm -f "${DMG_PATH}"
# The volume carries the version, so two mounted releases stay apart in the
# Finder sidebar.
hdiutil create -quiet -volname "mpm ${VERSION}" -srcfolder "${STAGE_DIR}" -format UDZO -ov "${DMG_PATH}"

echo "Built ${APP_DIR} and ${DMG_PATH}"
