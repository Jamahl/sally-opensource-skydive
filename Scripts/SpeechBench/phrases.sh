#!/bin/zsh
# Replay the same phrases as the test window, including requests with no direct route.
set -eu
cd "${0:A:h:h:h}/work/asr"
bench=../../../Scripts/SpeechBench
mkdir -p phrases
cd phrases
swiftc -parse-as-library -DEXPORT_PROMPTS "$bench/VoicePrompts.swift" -o export-prompts
./export-prompts >phrases.txt
: >cases.tsv
n=0
while IFS= read -r phrase; do
    n=$((n+1))
    say -v Karen -o sample.aiff "$phrase [[slnc 1100]]"
    ffmpeg -nostdin -loglevel error -y -i sample.aiff -ar 16000 -ac 1 "Karen-$n.wav"
    printf '%s\t%s\n' "Karen-$n.wav" "$phrase" >>cases.tsv
done <phrases.txt
../parakeetTest ../parakeet-q8.bin >parakeet.tsv
../compare >apple.tsv
python3 "$bench/score.py" apple.tsv parakeet.tsv
