#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
./scripts/swift.sh build --product WorkdayRhythmApp
bin_dir=$(./scripts/swift.sh build --show-bin-path)
app_dir="$PWD/.build/Workday Rhythm.app"
mkdir -p "$app_dir/Contents/MacOS" "$app_dir/Contents/Resources"
cp scripts/app-info.plist "$app_dir/Contents/Info.plist"
cp "$bin_dir/WorkdayRhythmApp" "$app_dir/Contents/MacOS/WorkdayRhythmApp"
cp Resources/AppIcon.icns "$app_dir/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$app_dir"
printf '%s\n' "$app_dir"
