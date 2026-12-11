#!/bin/sh
# Cần: Xcode, brew install xcodegen ldid
set -e
V=$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml)
xcodegen
# Số build tự đổi theo thời gian ở mỗi lần build
xcodebuild -project DI.xcodeproj -target DI -configuration Release -sdk iphoneos SYMROOT="$PWD/build" CODE_SIGNING_ALLOWED=NO CURRENT_PROJECT_VERSION="$(date +%y%m%d%H%M)" build
rm -rf Payload && mkdir Payload
cp -R build/Release-iphoneos/DI.app Payload/
test -f "Payload/DI.app/$(/usr/libexec/PlistBuddy -c "Print :CFBundleExecutable" Payload/DI.app/Info.plist)" || { echo "LOI: app thieu file chay chinh"; exit 1; }
ldid -Sentitlements.plist Payload/DI.app/DI
rm -f "MiniIsland-$V.tipa"
zip -qr "MiniIsland-$V.tipa" Payload
