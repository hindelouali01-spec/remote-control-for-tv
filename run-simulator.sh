#!/bin/bash
# Builds Velour and launches it in the iOS Simulator. Log: build.log
cd "$(dirname "$0")"
SIM=$(xcrun simctl list devices available | grep -E "iPhone 1[5-9]|iPhone 2[0-9]" | grep -v "Plus\|Max\|mini\|e (" | tail -1 | sed -E 's/^ *(.*) \(([0-9A-F-]{36})\).*/\2/')
[ -z "$SIM" ] && SIM=$(xcrun simctl list devices available | grep iPhone | tail -1 | sed -E 's/^ *(.*) \(([0-9A-F-]{36})\).*/\2/')
echo "Simulator: $SIM" | tee build.log
xcrun simctl boot "$SIM" 2>/dev/null; open -a Simulator
xcodebuild -project Velour.xcodeproj -scheme Velour -configuration Debug \
  -destination "id=$SIM" -derivedDataPath build CODE_SIGNING_ALLOWED=NO build >> build.log 2>&1
STATUS=$?
grep -E "error:|warning: .*(will be an error|unavailable)" build.log | sort -u > build-errors.txt
if [ $STATUS -ne 0 ]; then echo "BUILD FAILED — see build-errors.txt"; cat build-errors.txt; exit 1; fi
APP=$(find build/Build/Products -name "Velour.app" -maxdepth 3 | head -1)
xcrun simctl install "$SIM" "$APP" && xcrun simctl launch "$SIM" com.remotecontrol.fortv
echo "BUILD OK — Velour is running in the Simulator"
