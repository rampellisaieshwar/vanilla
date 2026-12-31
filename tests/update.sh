#!/bin/zsh
# Real updates with a throwaway copy of the app (another name, another id, "new versions" served from this Mac). Needs the release certificate.
# good: replaces itself and opens again. Signed by somebody else, or changed on the way: refused, and the old one stays.
cd "${0:A:h}/.."; U=$(mktemp -d); mkdir $U/srv; A=/Applications/VanillaUpdateTest.app; [[ -e $A ]] && { echo "$A is in the way"; exit 1; }; [[ -d dist/Vanilla.app ]] || ./build.sh
swiftc -swift-version 5 -O -D UPDATETEST -target arm64-apple-macos26.0 src/*.swift -o $U/bin || exit 1
S=${VANILLA_SIGNING:-$PWD/../vanilla-signing}; K=$S/vanilla-signing.keychain-db; security unlock-keychain -p "$(cat $S/keychain-password.txt)" $K; ID=io.github.rampellisaieshwar.vanilla.updatetest
mk() { mkdir $U/$1; P=$U/$1/Vanilla.app; ditto dist/Vanilla.app $P; cp $U/bin $P/Contents/MacOS/Vanilla; plutil -replace CFBundleShortVersionString -string $2 $P/Contents/Info.plist; plutil -replace CFBundleIdentifier -string $ID $P/Contents/Info.plist; codesign --force --keychain $K --sign $3 $P 2>/dev/null; }
H=6de199dd07c0c3df7162e3fa0eec448d3553f930; mk old 9.0.0 $H; mk new 9.1.0 $H; mk strange 9.1.0 -; mk broken 9.1.0 $H; echo x >> $U/broken/Vanilla.app/Contents/Resources/Vanilla.icns; security lock-keychain $K
printf '{"tag_name":"v9.1.0","assets":[{"name":"Vanilla.zip","browser_download_url":"http://127.0.0.1:18931/Vanilla.zip"}]}' > $U/srv/latest
python3 -m http.server 18931 --bind 127.0.0.1 --directory $U/srv >/dev/null 2>&1 & W=$!; sleep 1; SAID=/tmp/vanilla-update-test.txt; BAD=0
for t in new:9.1.0 strange:9.0.0 broken:9.0.0; do n=${t%:*}; rm -rf $A $SAID $U/srv/Vanilla.zip; ditto $U/old/Vanilla.app $A; ditto -c -k --keepParent $U/$n/Vanilla.app $U/srv/Vanilla.zip; open $A; P1=; AGAIN=no
  for i in {1..60}; do sleep 0.25; p=$(pgrep -f "^$A" | head -1); [[ -n $p && -z $P1 ]] && P1=$p; [[ -n $p && $p != $P1 ]] && { AGAIN=yes; break; }; [[ -e $SAID ]] && break; done
  V=$(defaults read $A/Contents/Info CFBundleShortVersionString); pkill -f "^$A"; sleep 0.5
  [[ $V == ${t#*:} && $AGAIN == $([[ $n == new ]] && echo yes || echo no) ]] && codesign --verify --strict $A && echo "ok    $n: $V $(cat $SAID 2>/dev/null)" || { echo "FAIL  $n: $V, opened again: $AGAIN"; BAD=1; }; done
kill $W; rm -rf $A $U $SAID; defaults delete $ID 2>/dev/null; exit $BAD
