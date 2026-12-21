#!/bin/sh
# Runs the engine tests. With full Xcode selected, plain `swift test` works.
# With only Command Line Tools, Swift Testing needs its framework path spelled out.
cd "$(dirname "$0")"
if xcodebuild -version >/dev/null 2>&1; then
  exec swift test "$@"
fi
F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
exec swift test -Xswiftc -F -Xswiftc "$F" \
  -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays \
  -Xlinker -F -Xlinker "$F" -Xlinker -rpath -Xlinker "$F" "$@"
