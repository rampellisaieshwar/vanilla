#!/bin/zsh
# test.sh: builds the tests and runs them. They use a pretend Mac, so nothing on the real screen is read or touched.
# The task tests ask the real Claude, on your plan (a few small requests).
cd "${0:A:h}"; mkdir -p build
swiftc -swift-version 5 -O -D TESTS -target arm64-apple-macos26.0 src/*.swift tests/Tests.swift -o build/vanilla-tests 2>&1 | grep "error" | sort -u
[[ $pipestatus[1] == 0 ]] || exit 1
[[ "$1" == build ]] && exit 0
build/vanilla-tests rules | grep -v "^ok" ; R=$pipestatus[1]; [[ $R == 0 ]] && echo "ok    rules: all passed"
W=("$@"); (( $#W )) || W=(pinned start no yes page stop delete changed chat)
T=$(mktemp -d); for n in $W; do ( build/vanilla-tests task $n > $T/$n 2>&1 || touch $T/failed ) & done; wait
cat $T/*(.) ; [[ -e $T/failed || $R != 0 ]] && { echo "SOME TESTS FAILED"; exit 1; }; echo "ALL PASSED"
