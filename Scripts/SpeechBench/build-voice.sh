#!/bin/zsh
set -eu
cd "${0:A:h:h:h}"
stage=$(mktemp -d -t sallytest)
app="$stage/Sally Voice Lab 2.app"
model=work/asr/parakeet-q8.bin
[[ $(shasum -a 256 "$model" | cut -d' ' -f1) == 4d64e9e96c2792186d072fde0034df0ad670cf680a2f53069052ead827fd600e ]]
swift build -c release --target SallyCore
swiftc -parse-as-library -I .build/release/Modules .build/release/SallyCore.build/*.swift.o -I /opt/homebrew/include -L /opt/homebrew/lib -lggml -lggml-base -lparakeet -import-objc-header /opt/homebrew/include/parakeet.h Sources/Sally/SpeechEngine.swift Sources/Sally/LocalVoice.swift Scripts/SpeechBench/{VoiceTest,VoicePrompts}.swift -o work/asr/VoiceLab2
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp work/asr/VoiceLab2 "$app/Contents/MacOS/"
cp -c "$model" "$app/Contents/Resources/"
liquid="$app/Contents/Resources/Liquid"
mkdir -p "$liquid"
cp -c work/asr/liquid/*Q4_0.gguf "$liquid/"
ditto --noextattr work/asr/liquid/runner/llama-liquid-audio-macos-arm64 "$liquid/runner"
zsh Scripts/SpeechBench/package-gemma.sh "$app"
cp outputs/Sally.app/Contents/Resources/Sally.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.sally.voice-lab2</string>
<key>CFBundleExecutable</key><string>VoiceLab2</string>
<key>CFBundleName</key><string>Sally Voice Lab 2</string>
<key>CFBundleIconFile</key><string>Sally.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>NSMicrophoneUsageDescription</key><string>Compare one spoken phrase locally with Apple, NVIDIA, Liquid and Google Gemma. No recording is saved.</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify "$app"
[[ ! -e "outputs/Sally Voice Lab 2.app" ]] || { echo "Move the existing Voice Lab 2 build before rebuilding."; exit 1; }
mv "$app" outputs/
codesign --verify "outputs/Sally Voice Lab 2.app"
