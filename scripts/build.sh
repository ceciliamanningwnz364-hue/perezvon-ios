#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/resources
D="$PWD/build"
fetch(){
 local dst="$1" url="$2" digest="$3"
 if [[ ! -f "$dst" ]];then
   curl -fL --retry 3 "$url" -o "$dst.partial"
   mv "$dst.partial" "$dst"
 fi
 printf '%s  %s\n' "$digest" "$dst" | shasum -a 256 -c -
}
fetch "$D/vosk.zip" https://github.com/artemio-vk/vosk-ios-build/releases/download/v0.3.47-ios1/vosk-ios-0.3.47.zip aadbd5bd367c9d1391b39eaa963c7d589c6f9ca4d6794a7779612ca641645c37
fetch "$D/ort.zip" https://github.com/Trickfest/ONNXRuntimeAppleArtifacts/releases/download/v1.24.2/onnxruntime-1.24.2-nuget-apple.zip 99d4d32b79e4c951a45e322e3c4c5eb08171d9b0199b68dd5c0d4c11a9e32c1d
fetch "$D/ru.zip" https://alphacephei.com/vosk/models/vosk-model-small-ru-0.22.zip 961d5ff98a17f4aa6de69864d0aa71fa5bac682301d2b5d17a3f24c5c99a46d4
for f in vocab.txt model.onnx converter.onnx ref_encoder.onnx;do
 case $f in
 vocab.txt) sum=f056a69b097422652053bf87565c35543e5d81540ca4b7dddd28de4157a969e0;;
 model.onnx) sum=96fdb44dbc77f3accf9527d6615983b92e53546f94db02255e3872f74a4c4088;;
 converter.onnx) sum=17c254cb33ca437f192d80e3bdc9cfdde39620aeb995a472345352e393955b64;;
 ref_encoder.onnx) sum=2e8b8b34c880b6f5759b31e7a8ee4ac0a5eeeca2362ec5d1270c10793703ad02;;
 esac
 case $f in
 vocab.txt|model.onnx) src=https://huggingface.co/fissium/rubert-tiny2/resolve/main;;
 *) src=https://huggingface.co/moonbox-dev/OpenVoiceV2-ONNX/resolve/main/int8;;
 esac
 fetch "$D/resources/$f" "$src/$f" "$sum"
done
unzip -qo "$D/vosk.zip" -d "$D"
unzip -qo "$D/ort.zip" 'onnxruntime.xcframework/ios-arm64/*' -d "$D"
unzip -qo "$D/ru.zip" -d "$D"
ditto "$D/vosk-model-small-ru-0.22" "$D/resources/ru"
V="$D/Vosk.xcframework/ios-arm64/Vosk.framework"
O="$D/onnxruntime.xcframework/ios-arm64/onnxruntime.framework"
sdk="$(xcrun --sdk iphoneos --show-sdk-path)"
export GOOS=ios GOARCH=arm64 CGO_ENABLED=1 CC="$(xcrun --sdk iphoneos -f clang)"
export CGO_CFLAGS="-O2 -target arm64-apple-ios16.4 -isysroot \"$sdk\" -I\"$V/Headers\""
export CGO_LDFLAGS="-target arm64-apple-ios16.4 -isysroot \"$sdk\""
go build -trimpath -buildmode=c-archive -ldflags="-s -w" -o "$D/neva.a" .
flags=(-target arm64-apple-ios16.4 -isysroot "$sdk" -O2)
"$CC" "${flags[@]}" -fobjc-arc -fblocks -I"$D" -c ios/App.m -o "$D/App.o"
"$CC" "${flags[@]}" -std=c++17 -I"$O/Headers" -c ios/neural.cpp -o "$D/neural.o"
"$CC" "${flags[@]}" "$D/App.o" "$D/neural.o" "$D/neva.a" "$V/Vosk" "$O/onnxruntime" -framework Foundation -framework UIKit -framework CoreFoundation -framework WebKit -framework Accelerate -framework Security -framework CoreGraphics -framework AVFoundation -framework AudioToolbox -framework SystemConfiguration -weak_framework CoreML -lc++ -lz -lresolv -Wl,-dead_strip -o "$D/NEVA"
python3 scripts/pack.py "$D/NEVA" "$D/resources" "$D/NEVA-3-iPhone.ipa"
