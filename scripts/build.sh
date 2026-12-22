#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

D="$PWD/build"
mkdir -p "$D/resources"

fetch() {
  local dst="$1" url="$2" digest="$3"
  if [[ ! -f "$dst" ]]; then
    curl -fL --retry 6 --retry-all-errors --retry-delay 3 --connect-timeout 20 "$url" -o "$dst.partial"
    mv "$dst.partial" "$dst"
  fi
  printf '%s  %s\n' "$digest" "$dst" | shasum -a 256 -c -
}

echo "==> Running native Swift core & SIP/RTP tests on macOS"
xcrun swiftc \
  -swift-version 5 \
  -O \
  -parse-as-library \
  Sources/Core/*.swift \
  Sources/SIP/SIPCore.swift \
  Tests/NevaCoreTests.swift \
  -framework Foundation -framework CryptoKit -lcompression \
  -o "$D/neva-tests"
"$D/neva-tests"

echo "==> Downloading & verifying iOS models and frameworks"
fetch "$D/vosk.zip" https://github.com/artemio-vk/vosk-ios-build/releases/download/v0.3.47-ios1/vosk-ios-0.3.47.zip aadbd5bd367c9d1391b39eaa963c7d589c6f9ca4d6794a7779612ca641645c37
fetch "$D/ort.zip" https://github.com/Trickfest/ONNXRuntimeAppleArtifacts/releases/download/v1.24.2/onnxruntime-1.24.2-nuget-apple.zip 99d4d32b79e4c951a45e322e3c4c5eb08171d9b0199b68dd5c0d4c11a9e32c1d
fetch "$D/ru.zip" https://alphacephei.com/vosk/models/vosk-model-small-ru-0.22.zip 961d5ff98a17f4aa6de69864d0aa71fa5bac682301d2b5d17a3f24c5c99a46d4

for f in vocab.txt model.onnx converter.onnx ref_encoder.onnx; do
  case "$f" in
    vocab.txt) sum=f056a69b097422652053bf87565c35543e5d81540ca4b7dddd28de4157a969e0 ;;
    model.onnx) sum=96fdb44dbc77f3accf9527d6615983b92e53546f94db02255e3872f74a4c4088 ;;
    converter.onnx) sum=17c254cb33ca437f192d80e3bdc9cfdde39620aeb995a472345352e393955b64 ;;
    ref_encoder.onnx) sum=2e8b8b34c880b6f5759b31e7a8ee4ac0a5eeeca2362ec5d1270c10793703ad02 ;;
  esac
  case "$f" in
    vocab.txt|model.onnx) src=https://huggingface.co/fissium/rubert-tiny2/resolve/main ;;
    *) src=https://huggingface.co/moonbox-dev/OpenVoiceV2-ONNX/resolve/main/int8 ;;
  esac
  fetch "$D/resources/$f" "$src/$f" "$sum"
done

unzip -qo "$D/vosk.zip" -d "$D"
unzip -qo "$D/ort.zip" 'onnxruntime.xcframework/ios-arm64/*' -d "$D"
unzip -qo "$D/ru.zip" -d "$D"
rm -rf "$D/resources/ru"
ditto "$D/vosk-model-small-ru-0.22" "$D/resources/ru"

V="$D/Vosk.xcframework/ios-arm64/Vosk.framework"
O="$D/onnxruntime.xcframework/ios-arm64/onnxruntime.framework"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CXX="$(xcrun --sdk iphoneos -f clang++)"

echo "==> Compiling C++ ONNX Runtime bridge for arm64-apple-ios16.4"
"$CXX" \
  -target arm64-apple-ios16.4 \
  -isysroot "$SDK" \
  -O2 -std=c++17 \
  -I"$O/Headers" \
  -c Sources/Neural/neural.cpp \
  -o "$D/neural.o"

echo "==> Compiling Swift & SwiftUI app for arm64-apple-ios16.4"
xcrun --sdk iphoneos swiftc \
  -sdk "$SDK" \
  -target arm64-apple-ios16.4 \
  -swift-version 5 \
  -O \
  -parse-as-library \
  -import-objc-header Sources/Neural/NevaBridging.h \
  -I "$V/Headers" \
  Sources/Core/*.swift \
  Sources/Audio/*.swift \
  Sources/SIP/*.swift \
  Sources/App/*.swift \
  Sources/UI/*.swift \
  "$D/neural.o" \
  "$V/Vosk" \
  "$O/onnxruntime" \
  -framework SwiftUI \
  -framework UIKit \
  -framework Foundation \
  -framework CoreFoundation \
  -framework AVFoundation \
  -framework AudioToolbox \
  -framework CoreMedia \
  -framework Speech \
  -framework Accelerate \
  -framework Security \
  -framework CoreGraphics \
  -framework SystemConfiguration \
  -framework UniformTypeIdentifiers \
  -framework CryptoKit \
  -lcompression \
  -Xlinker -weak_framework -Xlinker CoreML \
  -lc++ -lz -lresolv \
  -Xlinker -dead_strip \
  -o "$D/NEVA"

echo "==> Verifying ARM64 iOS Mach-O executable"
file "$D/NEVA" | grep -q "Mach-O 64-bit executable arm64"
otool -l "$D/NEVA" | grep -A 4 "LC_BUILD_VERSION"

echo "==> Assembling unsigned iOS .ipa bundle"
APP="$D/Payload/NEVA.app"
rm -rf "$D/Payload" "$D/NEVA-Swift-iPhone.ipa"
mkdir -p "$APP"
cp "$D/NEVA" "$APP/NEVA"
chmod 755 "$APP/NEVA"

cat > "$APP/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>app.neva.voice.manager</string>
  <key>CFBundleDisplayName</key>
  <string>НЕВА</string>
  <key>CFBundleName</key>
  <string>NEVA</string>
  <key>CFBundleExecutable</key>
  <string>NEVA</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleDevelopmentRegion</key>
  <string>ru</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>ru</string>
  </array>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleShortVersionString</key>
  <string>5.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>CFBundleSupportedPlatforms</key>
  <array>
    <string>iPhoneOS</string>
  </array>
  <key>MinimumOSVersion</key>
  <string>16.4</string>
  <key>LSRequiresIPhoneOS</key>
  <true/>
  <key>UIDeviceFamily</key>
  <array>
    <integer>1</integer>
  </array>
  <key>UIRequiredDeviceCapabilities</key>
  <array>
    <string>arm64</string>
  </array>
  <key>UILaunchScreen</key>
  <dict/>
  <key>CFBundleIcons</key>
  <dict>
    <key>CFBundlePrimaryIcon</key>
    <dict>
      <key>CFBundleIconFiles</key>
      <array>
        <string>Icon60</string>
      </array>
      <key>UIPrerenderedIcon</key>
      <true/>
    </dict>
  </dict>
  <key>UISupportedInterfaceOrientations</key>
  <array>
    <string>UIInterfaceOrientationPortrait</string>
  </array>
  <key>NSMicrophoneUsageDescription</key>
  <string>Микрофон нужен для тренажёра, записи реплик и создания голоса.</string>
  <key>NSSpeechRecognitionUsageDescription</key>
  <string>Офлайн-распознавание речи Apple улучшает понимание диалога, терминов КТС/ОС и разбор ваших звонков.</string>
  <key>NSLocalNetworkUsageDescription</key>
  <string>Доступ нужен для соединения с локальной IP-телефонией.</string>
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsLocalNetworking</key>
    <true/>
  </dict>
  <key>ITSAppUsesNonExemptEncryption</key>
  <false/>
</dict>
</plist>
PLIST
plutil -convert binary1 "$APP/Info.plist"

cp ios/Icon60@2x.png ios/Icon60@3x.png "$APP/"
cp examples.json "$APP/"
cp -R voices "$APP/voices"
if [[ -d voices_hd ]]; then
  cp -R voices_hd "$APP/voices_hd"
fi
cp -R Notices "$APP/Notices"
for f in converter.onnx ref_encoder.onnx model.onnx vocab.txt; do
  cp "$D/resources/$f" "$APP/$f"
done
cp -R "$D/resources/ru" "$APP/ru"

(cd "$D" && zip -q -r -5 "NEVA-Swift-iPhone.ipa" Payload)
unzip -tq "$D/NEVA-Swift-iPhone.ipa"
shasum -a 256 "$D/NEVA-Swift-iPhone.ipa" | tee "$D/NEVA-Swift-iPhone.sha256"
ls -lh "$D/NEVA-Swift-iPhone.ipa"
