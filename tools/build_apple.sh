#!/bin/bash
# Builds the two Apple libraries the game uses, StoreKit 2 (the full-game
# purchase) and Game Center, and puts them in addons/, where Godot embeds
# them in the iOS export. Run on a Mac with Xcode, from the project folder:
#
#   tools/build_apple.sh
#
# Both are parts of GodotApplePlugins (MIT, github.com/migueldeicaza/
# GodotApplePlugins). Its prebuilt releases are no longer published, so they
# are built here from a pinned commit, for iPhone only. The source and build
# products stay in build/vendor/; the frameworks, and the SwiftGodot runtime
# they share, land in addons/GodotApplePlugins*/. None of it is kept in git.
# Without them the game runs with its stand-in store (run from the project) or
# sells nothing (exported), and shows nothing about Game Center.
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
	"FRAMEWORK_NAMES=GodotApplePluginsStoreKit GodotApplePluginsGameCenter" \
	"DESTINATIONS=generic/platform=iOS" \
	XCODEBUILD_SETTINGS=-skipMacroValidation)

rm -rf addons/GodotApplePluginsStoreKit addons/GodotApplePluginsGameCenter addons/GodotApplePluginsRuntime

mkdir -p addons/GodotApplePluginsRuntime/bin
xcodebuild -create-xcframework \
	-framework "$PRODUCTS/SwiftGodotRuntime.framework" \
	-output addons/GodotApplePluginsRuntime/bin/SwiftGodotRuntime.xcframework
cp "$VENDOR/LICENSE" addons/GodotApplePluginsRuntime/LICENSE

# $1 the framework, $2 its .gdextension file, $3 the function Godot starts it
# with. iPhone only: on other systems Godot finds no library and the game does
# without.
add() {
	mkdir -p "addons/$1/bin"
	xcodebuild -create-xcframework \
		-framework "$PRODUCTS/$1.framework" \
		-output "addons/$1/bin/$1.xcframework"
	cp "$VENDOR/LICENSE" "addons/$1/LICENSE"
	cat > "addons/$1/$2.gdextension" <<EOF
[configuration]

entry_symbol = "$3"
compatibility_minimum = 4.2

[libraries]
ios = "res://addons/$1/bin/$1.xcframework"

[dependencies]
ios = { "res://addons/GodotApplePluginsRuntime/bin/SwiftGodotRuntime.xcframework": "" }
EOF
}

add GodotApplePluginsStoreKit godot_apple_plugins_storekit godot_apple_plugins_storekit_start
add GodotApplePluginsGameCenter godot_apple_plugins_game_center godot_apple_plugins_game_center_start

echo "StoreKit and Game Center libraries ready in addons/ (commit $PIN)."
