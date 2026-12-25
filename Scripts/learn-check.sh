#!/bin/zsh
set -eu
setopt extendedglob
cd "${0:A:h:h}"
mkdir -p work/learn
swift build
say -v Samantha -o work/learn/sample.aiff "Open Google Chrome. [[slnc 1300]]"
cat Sources/Sally/LearnSession.swift Scripts/LearnCheck.swift >work/learn/Replay.swift
swiftc -parse-as-library -I .build/debug/Modules .build/debug/SallyCore.build/*.swift.o -F .build/debug -framework CTranscribe -Xlinker -rpath -Xlinker "$PWD/.build/debug" Sources/Sally/*.swift~Sources/Sally/(SallyApp|LearnSession).swift work/learn/Replay.swift -o work/learn/replay
work/learn/replay work/learn/sample.aiff
