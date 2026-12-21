#!/bin/zsh
# Run after run.sh to reuse the exact same waveforms and reference routes.
set -eu
cd "${0:A:h:h:h}/work/asr"
[[ -s cases.tsv && -s apple.tsv && -s parakeet-q8.bin ]]
bench=../../Scripts/SpeechBench
engine=../../Sources/Sally/SpeechEngine.swift
flags=(-parse-as-library -I ../../.build/release/Modules ../../.build/release/SallyCore.build/*.swift.o -I /opt/homebrew/include -L /opt/homebrew/lib -lggml -lggml-base)
swiftc $flags -DPARAKEET -lparakeet -import-objc-header /opt/homebrew/include/parakeet.h "$engine" "$bench/compare.swift" -o parakeetTest
./parakeetTest parakeet-q8.bin >parakeet.tsv
./parakeetTest parakeet-q8.bin --endpoint >endpoint.tsv
# Swap the transcriber in a disposable copy only.
sed -e 's/DictationTranscriber/SpeechTranscriber/g' -e 's/contentHints: \[\], //' -e 's/\.frequentFinalization/.fastResults/' -e 's/guard endpoint, pause.consume()/guard !CommandLine.arguments.contains("--natural"), endpoint, pause.consume()/' "$engine" >Alternate.swift
swiftc $flags -lwhisper -import-objc-header /opt/homebrew/include/whisper.h Alternate.swift "$bench/compare.swift" -o alternate
./alternate >fast.tsv
./alternate --natural >native.tsv
python3 "$bench/score.py" apple.tsv fast.tsv native.tsv parakeet.tsv endpoint.tsv
./actions apple.tsv fast.tsv native.tsv parakeet.tsv endpoint.tsv
