#!/bin/bash
# Tidies the Xcode project Godot has just exported. Run on the Mac, from the
# project folder, after every iOS export; tools/ios.sh and tools/testflight.sh
# do so themselves.
#
# Godot's export always writes camera and photo library permission texts, blank
# unless the preset fills them in. The game uses neither, and nor does Godot's
# iOS library, so they go. The microphone's stays, filled in by the preset:
# Godot's library has code that can ask for the microphone, and Apple refuses
# an upload with such code and no text, though the game never asks.
set -euo pipefail
cd "$(dirname "$0")/.."

plist=build/ios/DrillBot/DrillBot-Info.plist
for key in NSCameraUsageDescription NSPhotoLibraryUsageDescription; do
	if /usr/libexec/PlistBuddy -c "Print :$key" "$plist" > /dev/null 2>&1; then
		/usr/libexec/PlistBuddy -c "Delete :$key" "$plist"
	fi
done
if [ -z "$(/usr/libexec/PlistBuddy -c "Print :NSMicrophoneUsageDescription" "$plist" 2> /dev/null)" ]; then
	echo "The microphone text is blank: set privacy/microphone_usage_description in export_presets.cfg." >&2
	exit 1
fi

# The code that lets the screen turn on a folding iPhone; see the file. Godot
# writes dummy.cpp afresh at each export.
if ! grep -q drillbot_let_it_turn build/ios/DrillBot/dummy.cpp; then
	cat tools/fold_hook.cpp >> build/ios/DrillBot/dummy.cpp
fi
