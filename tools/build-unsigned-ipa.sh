#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v xcodebuild >/dev/null; then echo '需要 macOS 和 Xcode 26 或更新版本。' >&2; exit 1; fi
version="$(xcrun --sdk iphoneos --show-sdk-version)"
if (( ${version%%.*} < 26 )); then echo '需要 iOS 26 或更新 SDK 才能构建 Liquid Glass 版。' >&2; exit 1; fi
root="$PWD"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
xcodebuild -project Qingyu.xcodeproj -scheme Qingyu -configuration Release -sdk iphoneos \
  -destination 'generic/platform=iOS' -derivedDataPath "$scratch/Derived" CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" ARCHS=arm64 build
app="$scratch/Derived/Build/Products/Release-iphoneos/Qingyu.app"
test -x "$app/Qingyu"
test -f "$app/Info.plist"
test -f "$app/Assets.car"
test -f "$app/PrivacyInfo.xcprivacy"
test -f "$app/OfflineCities/offline-cities-notice.txt"
cities_checksum="$(cat "$app/OfflineCities"/offline-cities-{1,2,3,4}.part | shasum -a 256 | awk '{print $1}')"
test "$cities_checksum" = '6a038cec258d738005d4c4df954fa5329057aaaf6facccb7c6d3db006e1884e9'
test "$(cat "$app/OfflineCities"/offline-cities-{1,2,3,4}.part | wc -l | tr -d '[:space:]')" = 5068
cp "$root/LICENSE" "$app/LICENSE.txt"
widget="$app/PlugIns/QingyuWidget.appex"
test -x "$widget/QingyuWidget"
/usr/libexec/PlistBuddy -c 'Print NSExtension:NSExtensionPointIdentifier' "$widget/Info.plist" | grep -Fx 'com.apple.widgetkit-extension'
xcrun lipo -archs "$widget/QingyuWidget" | grep -Eq '(^|[[:space:]])arm64([[:space:]]|$)' 
xcrun lipo -archs "$app/Qingyu" | grep -Eq '(^|[[:space:]])arm64([[:space:]]|$)'
xcrun vtool -show-build "$app/Qingyu" | grep -Eq 'platform[[:space:]]+IOS([[:space:]]|$)'
/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$app/Info.plist" | grep -Fx 'com.dreamjiaozi.qingyu'
mkdir -p "$root/dist" "$scratch/Payload"
cp -R "$app" "$scratch/Payload/"
(cd "$scratch" && /usr/bin/zip -qry "$scratch/Qingyu-unsigned.ipa" Payload)
unzip -tq "$scratch/Qingyu-unsigned.ipa"
mv -f "$scratch/Qingyu-unsigned.ipa" "$root/dist/Qingyu-unsigned.ipa"
shasum -a 256 "$root/dist/Qingyu-unsigned.ipa"
echo '构建完成。此 IPA 未签名，需要按自己的安装方式签名。'
