#!/bin/zsh
set -eu
cd "$(dirname "$0")/.."
app="$1"
extension="$app/Contents/PlugIns/MacRARFinder.appex"
mkdir -p "$extension/Contents/MacOS" "$extension/Contents/Resources"
cp FinderExtension/Info.plist "$extension/Contents/Info.plist"
for key in CFBundleVersion CFBundleShortVersionString; do
  value=$(/usr/libexec/PlistBuddy -c "Print $key" "$app/Contents/Info.plist")
  /usr/bin/plutil -replace "$key" -string "$value" "$extension/Contents/Info.plist"
done
swiftc -O -swift-version 5 -target arm64-apple-macos13.0 -application-extension \
  -framework AppKit -framework FinderSync -Xlinker -e -Xlinker _NSExtensionMain \
  -module-name MacRARFinder FinderExtension/MacRARFinder.swift Sources/FinderActions.swift Sources/Localization.swift \
  -o "$extension/Contents/MacOS/MacRARFinder"
