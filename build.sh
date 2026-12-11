#!/bin/sh
# Cần: Xcode, brew install xcodegen ldid
set -e
xcodegen
xcodebuild -project DI.xcodeproj -target DI -configuration Release -sdk iphoneos SYMROOT="$PWD/build" CODE_SIGNING_ALLOWED=NO build
rm -rf Payload MiniIsland.tipa && mkdir Payload
cp -R build/Release-iphoneos/DI.app Payload/
ldid -Sentitlements.plist Payload/DI.app/DI
zip -qr MiniIsland.tipa Payload
