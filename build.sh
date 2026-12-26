#!/bin/sh
set -eu
cd "$(dirname "$0")"
[ "$(uname -m)" = arm64 ]
dest='资费哨.app/Contents'
mkdir -p "$dest/MacOS" "$dest/Resources"
sh compile.sh -O -whole-module-optimization src/*.swift -o "$dest/MacOS/Tariff"
cp Info.plist "$dest/"
cp Scout.icns "$dest/Resources/"
codesign --force --sign - --timestamp=none "资费哨.app"
codesign --verify --strict "资费哨.app"
file "$dest/MacOS/Tariff"
