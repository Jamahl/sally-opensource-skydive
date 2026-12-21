#!/bin/zsh
set -eu
cd "${0:A:h:h:h}"
mkdir -p work/asr
model=${1:A}
[[ -f "$model" ]] || { echo "Pass the path to a whisper.cpp model"; exit 1; }
swift build -c release --target SallyCore
swiftc -parse-as-library -I .build/release/Modules .build/release/SallyCore.build/*.swift.o -I /opt/homebrew/include -L /opt/homebrew/lib -lwhisper -lggml -lggml-base -import-objc-header /opt/homebrew/include/whisper.h Sources/Sally/SpeechEngine.swift Scripts/SpeechBench/compare.swift -o work/asr/compare
cd work/asr
: >cases.tsv
for voice in Karen Daniel Samantha; do
  n=0
  for phrase in "Open Apps and type in Stremio" "Type Stremio" "Open Stremio" "Open Ollama" "Open Techmeme" "Click on Leaderboards" "Open Google Chrome" "Click the second link" "Search for the best decision models" "Highlight the second paragraph" "Type blue shoes" "Close this tab"; do
    n=$((n+1))
    file=$voice-$n.wav
    say -v "$voice" -o sample.aiff "$phrase. [[slnc 1100]]"
    ffmpeg -loglevel error -y -i sample.aiff -ar 16000 -ac 1 "$file"
    printf '%s\t%s\n' "$file" "$phrase" >>cases.tsv
  done
done
./compare > apple.tsv
./compare "$model" > whisper.tsv
./compare "$model" hints > hinted.tsv
./compare --commands > phrases.tsv
./compare "$model" --commands > contextual.tsv
./compare "$model" --plain --commands > plain.tsv
python3 ../../Scripts/SpeechBench/score.py apple.tsv phrases.tsv whisper.tsv hinted.tsv contextual.tsv plain.tsv
swiftc -I ../../.build/release/Modules ../../.build/release/SallyCore.build/*.swift.o ../../Scripts/SpeechBench/actions.swift -o actions
./actions apple.tsv phrases.tsv whisper.tsv hinted.tsv contextual.tsv plain.tsv
