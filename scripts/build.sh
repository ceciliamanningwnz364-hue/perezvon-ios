#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

D="$PWD/build"
mkdir -p "$D/resources"

fetch() {
  local dst="$1" url="$2" digest="${3:-}"
  if [[ ! -f "$dst" ]]; then
    curl -fL --retry 6 --retry-all-errors --retry-delay 3 --connect-timeout 25 "$url" -o "$dst.partial"
    mv "$dst.partial" "$dst"
  fi
  if [[ -n "$digest" ]]; then
    printf '%s  %s\n' "$digest" "$dst" | shasum -a 256 -c -
  fi
}

echo "==> Running native Swift core, 494M Brain RAG, Keychain SIP & SIP/RTP tests on macOS"
xcrun swiftc \
  -swift-version 5 \
  -O \
  -parse-as-library \
  Sources/Core/*.swift \
  Sources/SIP/SIPCore.swift \
  Tests/NevaCoreTests.swift \
  -framework Foundation -framework CryptoKit -framework Security -lcompression \
  -o "$D/neva-tests"
"$D/neva-tests"

echo "==> Downloading & verifying NEVA 6.0 Ultra iOS frameworks & offline neural models (~795M)"

# 1. Vosk iOS (streaming VAD/endpointing)
fetch "$D/vosk.zip" \
  https://github.com/artemio-vk/vosk-ios-build/releases/download/v0.3.47-ios1/vosk-ios-0.3.47.zip \
  aadbd5bd367c9d1391b39eaa963c7d589c6f9ca4d6794a7779612ca641645c37
fetch "$D/ru.zip" \
  https://alphacephei.com/vosk/models/vosk-model-small-ru-0.22.zip \
  961d5ff98a17f4aa6de69864d0aa71fa5bac682301d2b5d17a3f24c5c99a46d4

# 2. Sherpa-ONNX v1.12.40 iOS static XCFramework (with espeak-ng + piper-phonemize + GigaAM CTC)
#    + matching static ONNX Runtime 1.17.1 XCFramework (zero ABI mismatch!)
fetch "$D/sherpa-ios.tar.bz2" \
  https://github.com/k2-fsa/sherpa-onnx/releases/download/v1.12.40/sherpa-onnx-v1.12.40-ios.tar.bz2
fetch "$D/ort117.tar.bz2" \
  https://github.com/csukuangfj/onnxruntime-libs/releases/download/v1.17.1/onnxruntime.xcframework-1.17.1.tar.bz2

# 3. Official llama.cpp b13633 iOS XCFramework (for 494M Russian Sales LLM)
fetch "$D/llama-xcf.zip" \
  https://github.com/ggml-org/llama.cpp/releases/download/b13633/llama-b13633-xcframework.zip

# 4. OpenVoice V2 HD (30M voice cloner)
fetch "$D/resources/converter.onnx" \
  https://huggingface.co/moonbox-dev/OpenVoiceV2-ONNX/resolve/main/int8/converter.onnx \
  17c254cb33ca437f192d80e3bdc9cfdde39620aeb995a472345352e393955b64
fetch "$D/resources/ref_encoder.onnx" \
  https://huggingface.co/moonbox-dev/OpenVoiceV2-ONNX/resolve/main/int8/ref_encoder.onnx \
  2e8b8b34c880b6f5759b31e7a8ee4ac0a5eeeca2362ec5d1270c10793703ad02

# 5. 494M Russian Sales LLM: Vikhr-Qwen-2.5-0.5B-instruct Q4_K_M (~398 MB, Apache 2.0)
if [[ ! -f "$D/resources/vikhr-0.5b-q4_k_m.gguf" ]]; then
  if ! curl -fL --retry 5 --retry-all-errors --retry-delay 4 --connect-timeout 25 \
    "https://huggingface.co/Vikhrmodels/Vikhr-Qwen-2.5-0.5B-instruct-GGUF/resolve/main/Vikhr-Qwen-2.5-0.5B-instruct-Q4_K_M.gguf" \
    -o "$D/resources/vikhr-0.5b-q4_k_m.gguf.partial"; then
    echo "Primary Vikhr mirror failed, falling back to official Qwen2.5-0.5B-Instruct Q4_K_M..."
    curl -fL --retry 5 --retry-all-errors --retry-delay 4 --connect-timeout 25 \
      "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/main/qwen2.5-0.5b-instruct-q4_k_m.gguf" \
      -o "$D/resources/vikhr-0.5b-q4_k_m.gguf.partial"
  fi
  mv "$D/resources/vikhr-0.5b-q4_k_m.gguf.partial" "$D/resources/vikhr-0.5b-q4_k_m.gguf"
fi

# 6. 240M Sber GigaAM-v3 Punct CTC Russian ASR (~163 MB compressed, MIT)
fetch "$D/gigaam-v3.tar.bz2" \
  https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-nemo-ctc-punct-giga-am-v3-russian-2025-12-16.tar.bz2

# 7. Live On-Device Piper VITS INT8 Russian Neural TTS (Dmitri, Denis, Irina — 21 MB each!)
fetch "$D/tts-dmitri.tar.bz2" \
  https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-ru_RU-dmitri-medium-int8.tar.bz2
fetch "$D/tts-denis.tar.bz2" \
  https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-ru_RU-denis-medium-int8.tar.bz2
fetch "$D/tts-irina.tar.bz2" \
  https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-ru_RU-irina-medium-int8.tar.bz2

echo "==> Extracting iOS frameworks & models"
unzip -qo "$D/vosk.zip" -d "$D"
unzip -qo "$D/ru.zip" -d "$D"
rm -rf "$D/resources/ru"
ditto "$D/vosk-model-small-ru-0.22" "$D/resources/ru"

rm -rf "$D/sherpa-extract" "$D/ort117-extract" "$D/llama-extract"
mkdir -p "$D/sherpa-extract" "$D/ort117-extract" "$D/llama-extract"
tar -xjf "$D/sherpa-ios.tar.bz2" -C "$D/sherpa-extract"
tar -xjf "$D/ort117.tar.bz2" -C "$D/ort117-extract"
unzip -qo "$D/llama-xcf.zip" -d "$D/llama-extract"

# Extract GigaAM-v3 Punct CTC
rm -rf "$D/gigaam-extract" "$D/resources/gigaam"
mkdir -p "$D/gigaam-extract" "$D/resources/gigaam"
tar -xjf "$D/gigaam-v3.tar.bz2" -C "$D/gigaam-extract"
GIGA_SRC="$(dirname "$(find "$D/gigaam-extract" -name 'model.int8.onnx' | head -n1)")"
cp "$GIGA_SRC/model.int8.onnx" "$D/resources/gigaam/model.int8.onnx"
cp "$GIGA_SRC/tokens.txt" "$D/resources/gigaam/tokens.txt"

# Extract Live Piper VITS INT8 Russian TTS (share one espeak-ng-data across all 3 voices)
rm -rf "$D/tts-extract" "$D/resources/tts"
mkdir -p "$D/tts-extract" "$D/resources/tts"
for v in dmitri denis irina; do
  mkdir -p "$D/tts-extract/$v" "$D/resources/tts/$v"
  tar -xjf "$D/tts-$v.tar.bz2" -C "$D/tts-extract/$v"
  V_ONNX="$(find "$D/tts-extract/$v" -name '*.onnx' | head -n1)"
  V_TOK="$(find "$D/tts-extract/$v" -name 'tokens.txt' | head -n1)"
  cp "$V_ONNX" "$D/resources/tts/$v/model.int8.onnx"
  cp "$V_TOK" "$D/resources/tts/$v/tokens.txt"
  if [[ ! -d "$D/resources/tts/espeak-ng-data" ]]; then
    ESPEAK_DIR="$(find "$D/tts-extract/$v" -type d -name 'espeak-ng-data' | head -n1)"
    cp -R "$ESPEAK_DIR" "$D/resources/tts/espeak-ng-data"
  fi
done

# Resolve extracted iOS arm64 framework libraries & header paths reliably
V="$D/Vosk.xcframework/ios-arm64/Vosk.framework"
SHERPA_LIB="$(find "$D/sherpa-extract" -path '*ios-arm64/*' -name 'libsherpa-onnx.a' | head -n1)"
SHERPA_INC="$(dirname "$(dirname "$(dirname "$(find "$D/sherpa-extract" -path '*/sherpa-onnx/c-api/c-api.h' | head -n1)")")")"
ORT_LIB="$(find "$D/ort117-extract" -path '*ios-arm64/*' \( -name 'onnxruntime.a' -o -name 'libonnxruntime.a' -o -name 'onnxruntime' \) -type f | head -n1)"
ORT_INC="$(dirname "$(find "$D/ort117-extract" -name 'onnxruntime_cxx_api.h' | head -n1)")"
LLAMA_FW="$(find "$D/llama-extract" -path '*ios-arm64/*' -type d -name 'llama.framework' | head -n1)"
LLAMA_FW_DIR="$(dirname "$LLAMA_FW")"
LLAMA_INC="$LLAMA_FW/Headers"

echo "  Vosk:       $V"
echo "  Sherpa lib: $SHERPA_LIB"
echo "  Sherpa inc: $SHERPA_INC"
echo "  ORT lib:    $ORT_LIB"
echo "  ORT inc:    $ORT_INC"
echo "  Llama fw:   $LLAMA_FW"

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CXX="$(xcrun --sdk iphoneos -f clang++)"

echo "==> Compiling C++17 neural bridges (OpenVoice V2, 494M LLM, GigaAM ASR, Piper TTS) for arm64-apple-ios16.4"
"$CXX" \
  -target arm64-apple-ios16.4 \
  -isysroot "$SDK" \
  -O2 -std=c++17 \
  -I"$ORT_INC" \
  -c Sources/Neural/neural.cpp \
  -o "$D/neural.o"

"$CXX" \
  -target arm64-apple-ios16.4 \
  -isysroot "$SDK" \
  -O2 -std=c++17 \
  -I"$LLAMA_INC" \
  -I"$SHERPA_INC" \
  -c Sources/Neural/llm_and_speech.cpp \
  -o "$D/llm_and_speech.o"

echo "==> Isolate Sherpa and ONNX from Vosk and defer llama loading"
AI="$D/NevaAI.framework"
mkdir -p "$AI"
"$CXX" -target arm64-apple-ios16.4 -isysroot "$SDK" -dynamiclib \
  -install_name @rpath/NevaAI.framework/NevaAI -Wl,-rpath,@loader_path/.. \
  "$D/neural.o" "$D/llm_and_speech.o" "$SHERPA_LIB" "$ORT_LIB" \
  -F "$LLAMA_FW_DIR" -framework llama -framework Foundation -framework Accelerate \
  -framework Metal -framework MetalKit -framework CoreFoundation -weak_framework CoreML \
  -framework AVFoundation -framework UIKit -framework CoreGraphics -framework Security \
  -framework SystemConfiguration -lz -lresolv -lc++ -o "$AI/NevaAI"
cp "$LLAMA_FW/Info.plist" "$AI/Info.plist"
plutil -replace CFBundleExecutable -string NevaAI "$AI/Info.plist"
plutil -replace CFBundleName -string NevaAI "$AI/Info.plist"
plutil -replace CFBundleIdentifier -string app.neva.voice.manager.ai "$AI/Info.plist"
"$CXX" -target arm64-apple-ios16.4 -isysroot "$SDK" -O2 -std=c++17 \
  -I"$V/Headers" -c Sources/Neural/loader.cpp -o "$D/loader.o"
echo "==> Compiling Swift & SwiftUI app for arm64-apple-ios16.4"
xcrun --sdk iphoneos swiftc \
  -sdk "$SDK" \
  -target arm64-apple-ios16.4 \
  -swift-version 5 \
  -O \
  -parse-as-library \
  -import-objc-header Sources/Neural/NevaBridging.h \
  -I "$V/Headers" \
  -F "$LLAMA_FW_DIR" \
  Sources/Core/*.swift \
  Sources/Audio/*.swift \
  Sources/SIP/*.swift \
  Sources/App/*.swift \
  Sources/UI/*.swift \
  "$D/loader.o" "$V/Vosk" \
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
  -Xlinker -rpath -Xlinker @executable_path/Frameworks \
  -lc++ -lz -lresolv \
  -Xlinker -dead_strip \
  -o "$D/NEVA"

echo "==> Verifying ARM64 iOS Mach-O executable"
file "$D/NEVA" | grep -q "Mach-O 64-bit executable arm64"
otool -l "$D/NEVA" | grep -A 4 "LC_BUILD_VERSION"
otool -L "$D/NEVA" | head -n 20

echo "==> Assembling unsigned NEVA 6.0 Ultra iOS .ipa bundle"
APP="$D/Payload/NEVA.app"
rm -rf "$D/Payload" "$D/NEVA-Swift-iPhone.ipa"
mkdir -p "$APP/Frameworks" "$APP/llm"
cp "$D/NEVA" "$APP/NEVA"
chmod 755 "$APP/NEVA"
cp -R "$LLAMA_FW" "$APP/Frameworks/llama.framework"
cp -R "$AI" "$APP/Frameworks/"
if otool -L "$APP/NEVA" | grep -E 'llama.framework|NevaAI.framework'; then
  echo "Unexpected startup dependency"; exit 1
fi
otool -L "$AI/NevaAI"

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
  <string>6.0.1</string>
  <key>CFBundleVersion</key>
  <string>2</string>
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
  <string>Офлайн-распознавание речи Apple дополняет встроенный GigaAM-v3 240M для максимальной точности диалога.</string>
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
cp "$D/resources/converter.onnx" "$APP/converter.onnx"
cp "$D/resources/ref_encoder.onnx" "$APP/ref_encoder.onnx"
cp "$D/resources/vikhr-0.5b-q4_k_m.gguf" "$APP/llm/vikhr-0.5b-q4_k_m.gguf"
cp -R "$D/resources/gigaam" "$APP/gigaam"
cp -R "$D/resources/tts" "$APP/tts"
cp -R "$D/resources/ru" "$APP/ru"

echo "==> Packaging NEVA-Swift-iPhone.ipa (fast zip level -1 for dense quantized neural weights)"
(cd "$D" && zip -q -r -1 "NEVA-Swift-iPhone.ipa" Payload)
unzip -tq "$D/NEVA-Swift-iPhone.ipa"
shasum -a 256 "$D/NEVA-Swift-iPhone.ipa" | tee "$D/NEVA-Swift-iPhone.sha256"
ls -lh "$D/NEVA-Swift-iPhone.ipa"
