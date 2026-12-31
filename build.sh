#!/bin/zsh
# build.sh: makes dist/Vanilla.app. Installs nothing.
set -e; cd "${0:A:h}"; mkdir -p build dist; V=$(cat VERSION); A=dist/Vanilla.app
swiftc -swift-version 5 -O -file-prefix-map "$PWD=." -target arm64-apple-macos26.0 src/*.swift -o build/Vanilla
rm -rf $A; mkdir -p $A/Contents/MacOS $A/Contents/Resources; cp build/Vanilla $A/Contents/MacOS/
I=$(mktemp -d)/Vanilla.iconset; mkdir -p $I; swiftc -parse-as-library -swift-version 5 icon.swift src/Cone.swift -o build/icon; build/icon $I; iconutil -c icns $I -o $A/Contents/Resources/Vanilla.icns
cat > $A/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Vanilla</string><key>CFBundleIdentifier</key><string>io.github.rampellisaieshwar.vanilla</string><key>CFBundleExecutable</key><string>Vanilla</string>
<key>CFBundleIconFile</key><string>Vanilla</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>$V</string><key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string><key>LSUIElement</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Vanilla listens after you press its shortcut. Your speech is turned into words on this Mac.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Vanilla turns your speech into words on this Mac.</string>
</dict></plist>
P
# Signed with the Apple Development certificate that is on this Mac already, so macOS keeps the permissions after a rebuild.
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
[[ -n $RELEASE ]] && ID=            # what others download carries no personal certificate
codesign --force --sign "${ID:--}" $A; codesign --verify --strict $A; echo "built $PWD/$A ($( [[ -n $ID ]] && echo "signed with your certificate" || echo "signed for this Mac only"))"
if [[ -n $RELEASE ]]; then ditto -c -k --keepParent $A dist/Vanilla.zip; (cd dist; shasum -a 256 Vanilla.zip > Vanilla.zip.sha256; cat Vanilla.zip.sha256); fi
