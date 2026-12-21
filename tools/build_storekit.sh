#!/bin/bash
# Builds the StoreKit 2 library the full-game purchase needs and puts it in
# addons/, where Godot embeds it in the iOS export. Run on a Mac with Xcode,
# from the project folder:
#
#   tools/build_storekit.sh
#
# The library is GodotApplePlugins (MIT, github.com/migueldeicaza/
# GodotApplePlugins). Its prebuilt releases are no longer published, so it is
# built here from a pinned commit, for iPhone only. The source and build
# products stay in build/vendor/, the two frameworks land in
# addons/GodotApplePluginsStoreKit/ and addons/GodotApplePluginsRuntime/;
# none of it is kept in git. Without them the game runs with its stand-in
# store (debug builds) or sells nothing (release builds).
#
# -skipMacroValidation lets xcodebuild run the package's own Swift macro
# (SwiftGodot's) without the trust prompt Xcode would show in its window.

set -euo pipefail

PIN=a66f619a253cbc39922ff9018b2307b6ec6862cc
VENDOR=build/vendor/GodotApplePlugins
PRODUCTS="$VENDOR/.xcodebuild/Build/Products/Release-iphoneos/PackageFrameworks"

cd "$(dirname "$0")/.."

if [ ! -d "$VENDOR/.git" ]; then
	mkdir -p build/vendor
	git clone https://github.com/migueldeicaza/GodotApplePlugins "$VENDOR"
fi
git -C "$VENDOR" fetch --depth 1 origin "$PIN"
git -C "$VENDOR" checkout --detach "$PIN"

(cd "$VENDOR" && make build \
	FRAMEWORK_NAMES=GodotApplePluginsStoreKit \
	"DESTINATIONS=generic/platform=iOS" \
	XCODEBUILD_SETTINGS=-skipMacroValidation)

rm -rf addons/GodotApplePluginsStoreKit addons/GodotApplePluginsRuntime
mkdir -p addons/GodotApplePluginsStoreKit/bin addons/GodotApplePluginsRuntime/bin
xcodebuild -create-xcframework \
	-framework "$PRODUCTS/GodotApplePluginsStoreKit.framework" \
	-output addons/GodotApplePluginsStoreKit/bin/GodotApplePluginsStoreKit.xcframework
xcodebuild -create-xcframework \
	-framework "$PRODUCTS/SwiftGodotRuntime.framework" \
	-output addons/GodotApplePluginsRuntime/bin/SwiftGodotRuntime.xcframework
cp "$VENDOR/LICENSE" addons/GodotApplePluginsStoreKit/LICENSE
cp "$VENDOR/LICENSE" addons/GodotApplePluginsRuntime/LICENSE

# iPhone only: on other systems Godot finds no library here and the game
# falls back to its stand-in store.
cat > addons/GodotApplePluginsStoreKit/godot_apple_plugins_storekit.gdextension <<'EOF'
[configuration]

entry_symbol = "godot_apple_plugins_storekit_start"
compatibility_minimum = 4.2

[libraries]
ios = "res://addons/GodotApplePluginsStoreKit/bin/GodotApplePluginsStoreKit.xcframework"

[dependencies]
ios = { "res://addons/GodotApplePluginsRuntime/bin/SwiftGodotRuntime.xcframework": "" }
EOF

echo "StoreKit library ready in addons/ (commit $PIN)."
