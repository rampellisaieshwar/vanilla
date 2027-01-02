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
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSMicrophoneUsageDescription</key><string>Vanilla listens after you press its shortcut. Your speech is turned into words on this Mac.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Vanilla turns your speech into words on this Mac.</string>
</dict></plist>
P
H=$A/Contents/Library/LoginItems/VanillaShortcut.app
mkdir -p $H/Contents/MacOS
swiftc -swift-version 5 -O -file-prefix-map "$PWD=." -target arm64-apple-macos26.0 shortcut/main.swift -o $H/Contents/MacOS/VanillaShortcut
cat > $H/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Vanilla Shortcut</string>
<key>CFBundleIdentifier</key><string>io.github.rampellisaieshwar.vanilla.shortcut</string>
<key>CFBundleExecutable</key><string>VanillaShortcut</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$V</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
# macOS remembers permissions by who signed the app, so the signature must stay the same from build to build.
# RELEASE=1: the release certificate (no person's name in it; its key is kept outside this repo). Otherwise the Apple Development one, or none.
if [[ -n $RELEASE ]]; then
  S=${VANILLA_SIGNING:-$PWD/../vanilla-signing}; K=$S/vanilla-signing.keychain-db; security unlock-keychain -p "$(cat $S/keychain-password.txt)" $K
  codesign --force --keychain $K --sign 6de199dd07c0c3df7162e3fa0eec448d3553f930 $H
  codesign --force --keychain $K --sign 6de199dd07c0c3df7162e3fa0eec448d3553f930 $A; security lock-keychain $K; W="signed for release"
else
  ID=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}'); codesign --force --sign "${ID:--}" $H; codesign --force --sign "${ID:--}" $A; W=$([[ -n $ID ]] && echo "signed with your certificate" || echo "signed for this Mac only")
fi
codesign --verify --strict $A; echo "built $PWD/$A ($W)"
if [[ -n $RELEASE ]]; then ditto -c -k --keepParent $A dist/Vanilla.zip; (cd dist; shasum -a 256 Vanilla.zip > Vanilla.zip.sha256; cat Vanilla.zip.sha256); fi
