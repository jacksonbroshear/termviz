#!/bin/sh
# Builds bin/termviz with swiftc directly (no Xcode or SwiftPM needed).
set -e
cd "$(dirname "$0")"
mkdir -p bin

# Some Command Line Tools installs keep a stale module.modulemap next to bridging.modulemap,
# which breaks every Swift build ("redefinition of module 'SwiftBridging'"). Hide it for this build.
flags=""
swift_inc=/Library/Developer/CommandLineTools/usr/include/swift
if [ -f "$swift_inc/module.modulemap" ] && [ -f "$swift_inc/bridging.modulemap" ]; then
  tmp=$(mktemp -d)
  : > "$tmp/empty.modulemap"
  printf '{"version":0,"roots":[{"name":"%s/module.modulemap","type":"file","external-contents":"%s/empty.modulemap"}]}\n' "$swift_inc" "$tmp" > "$tmp/vfs.yaml"
  flags="-vfsoverlay $tmp/vfs.yaml"
fi

swiftc -O -swift-version 5 -target "$(uname -m)-apple-macosx14.2" $flags Sources/termviz/*.swift -o bin/termviz
echo "built bin/termviz"
