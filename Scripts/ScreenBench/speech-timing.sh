#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h:h}"
mkdir -p work/parity
swift build -c release
swiftc -O -parse-as-library -I .build/release/Modules .build/release/SallyCore.build/*.swift.o Sources/Sally/SpeechEngine.swift Scripts/ScreenBench/SpeechTiming.swift -o work/parity/voice
say -v Samantha -o work/parity/probe.aiff "Open Google Chrome. [[slnc 1000]] Open a new tab. [[slnc 1000]] Scroll down. [[slnc 1000]] Click show more in the sidebar. [[slnc 1000]] Click preview next to invoice. [[slnc 1000]] Close the settings notification. [[slnc 1000]] Click the second link. [[slnc 1000]] Click show more at the bottom. [[slnc 1000]] Type click save in the dialog. [[slnc 1000]] Click send, actually don't. [[slnc 1000]] Open a new tab then go to example dot com. [[slnc 1000]] Stop listening. [[slnc 1500]]"
work/parity/voice work/parity/probe.aiff | tee work/parity/speech.tsv
if [[ "${1:-}" == "--compare" ]]; then
    # Isolated variant only. Never change the production speech engine.
    sed 's/0\.32/0.16/g' Sources/Sally/SpeechEngine.swift > work/parity/ShortPause.swift
    swiftc -O -parse-as-library -I .build/release/Modules .build/release/SallyCore.build/*.swift.o work/parity/ShortPause.swift Scripts/ScreenBench/SpeechTiming.swift -o work/parity/short
    say -v Samantha -o work/parity/pauses.aiff "Click show more [[slnc 180]] in the sidebar. [[slnc 1100]] Open Google [[slnc 180]] Chrome. [[slnc 1100]] Type blue [[slnc 180]] shoes into the search box. [[slnc 1100]] Click send [[slnc 180]] actually don't. [[slnc 1100]] Click preview [[slnc 180]] next to invoice. [[slnc 1300]]"
    work/parity/short work/parity/probe.aiff | tee work/parity/short.tsv
    work/parity/voice work/parity/pauses.aiff | tee work/parity/pauses.tsv
    work/parity/short work/parity/pauses.aiff | tee work/parity/short-pauses.tsv
fi
