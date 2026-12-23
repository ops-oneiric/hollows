#!/bin/bash
# Builds DrillBot for the App Store and, with "upload", sends it to App Store
# Connect for TestFlight. Run on the Mac, from the project folder, with your
# Team ID in export_presets.cfg and the Apple libraries built
# (tools/build_apple.sh):
#
#   tools/testflight.sh archive    # archive only, signed for development
#   tools/testflight.sh            # archive and export an .ipa, no upload
#   tools/testflight.sh upload     # archive and upload to App Store Connect
#
# The build number is the number of commits, so every upload from a newer
# commit is higher than the last, as App Store Connect requires. The version
# players see is application/short_version in export_presets.cfg. Uploading
# uses the Apple account signed in to Xcode (Settings, Accounts); Xcode makes
# the distribution certificate and profile if they are missing.

set -euo pipefail
cd "$(dirname "$0")/.."

GODOT=${GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
MODE=${1:-export}
BUILD=$(git rev-list --count HEAD)
OUT=build/ios

if [ ! -d addons/GodotApplePluginsStoreKit/bin/GodotApplePluginsStoreKit.xcframework ] ||
	[ ! -d addons/GodotApplePluginsGameCenter/bin/GodotApplePluginsGameCenter.xcframework ]; then
	echo "The StoreKit or Game Center library is missing: run tools/build_apple.sh first." >&2
	exit 1
fi
if grep -q 'app_store_team_id="0000000000"' export_presets.cfg; then
	echo "Put your Team ID in export_presets.cfg first." >&2
	exit 1
fi

mkdir -p "$OUT"
"$GODOT" --headless --path . --import > /dev/null 2>&1 || true
"$GODOT" --headless --path . --export-release "iOS" "$OUT/DrillBot.ipa" > "$OUT/export-release.log" 2>&1
tail -1 "$OUT/export-release.log"
tools/tidy_export.sh

rm -rf "$OUT/DrillBot.xcarchive"
# Godot's release config asks for "Apple Distribution", which automatic
# signing refuses. Archive with the development identity; -exportArchive
# below re-signs it for the App Store.
xcodebuild -project "$OUT/DrillBot.xcodeproj" -scheme DrillBot -configuration Release \
	-destination "generic/platform=iOS" -archivePath "$OUT/DrillBot.xcarchive" \
	-allowProvisioningUpdates CODE_SIGN_IDENTITY="Apple Development" \
	CURRENT_PROJECT_VERSION="$BUILD" archive > "$OUT/archive.log" 2>&1 \
	|| { tail -30 "$OUT/archive.log"; exit 1; }
echo "Archived build $BUILD: $OUT/DrillBot.xcarchive"
if [ "$MODE" = "archive" ]; then
	exit 0
fi

DEST=export
if [ "$MODE" = "upload" ]; then
	DEST=upload
fi
cat > "$OUT/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>$DEST</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>uploadSymbols</key>
	<true/>
	<key>manageAppVersionAndBuildNumber</key>
	<false/>
</dict>
</plist>
EOF

rm -rf "$OUT/AppStore"
xcodebuild -exportArchive -archivePath "$OUT/DrillBot.xcarchive" \
	-exportOptionsPlist "$OUT/ExportOptions.plist" -exportPath "$OUT/AppStore" \
	-allowProvisioningUpdates > "$OUT/export-archive.log" 2>&1 \
	|| { tail -30 "$OUT/export-archive.log"; exit 1; }
tail -3 "$OUT/export-archive.log"
if [ "$DEST" = "upload" ]; then
	echo "Uploaded build $BUILD. It shows in App Store Connect, TestFlight, once Apple has processed it."
else
	echo "Exported build $BUILD to $OUT/AppStore/. Run with 'upload' to send it to App Store Connect."
fi
