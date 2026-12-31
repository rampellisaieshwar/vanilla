#!/bin/zsh
# build.sh: makes dist/Glider.app. Installs nothing.
set -e; cd "${0:A:h}"; mkdir -p build dist; A=dist/Glider.app
swiftc -swift-version 5 -O -target arm64-apple-macos26.0 src/*.swift -o build/Glider
rm -rf $A; mkdir -p $A/Contents/MacOS $A/Contents/Resources; cp build/Glider $A/Contents/MacOS/
I=$(mktemp -d)/Glider.iconset; mkdir -p $I; swift icon.swift $I; iconutil -c icns $I -o $A/Contents/Resources/Glider.icns
cat > $A/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Glider</string><key>CFBundleIdentifier</key><string>local.glider.assistant</string><key>CFBundleExecutable</key><string>Glider</string>
<key>CFBundleIconFile</key><string>Glider</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>0.1.0</string><key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string><key>LSUIElement</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Glider listens after you press its shortcut. Your speech is turned into words on this Mac.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Glider turns your speech into words on this Mac.</string>
</dict></plist>
P
# Signed with the Apple Development certificate that is on this Mac already, so macOS keeps the permissions after a rebuild.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${ID:--}" $A; codesign --verify --strict $A; echo "built $PWD/$A ($( [[ -n $ID ]] && echo "signed with your certificate" || echo "signed for this Mac only"))"
