#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h:h}"
mkdir -p work/liquid
python3 Scripts/ScreenBench/run.py
if [[ -f work/liquid/Baseline.swift ]]; then
    cat work/liquid/Baseline.swift Scripts/ScreenBench/Native.swift > work/liquid/main.swift
    swiftc -O -D BASELINE work/liquid/main.swift -o work/liquid/baseline
    work/liquid/baseline > work/liquid/baseline.jsonl
fi
cat Sources/Sally/{ScreenRegion,MacControls,TextSpan,AppCommand,SpatialClick,IconGlyph}.swift Scripts/ScreenBench/Native.swift > work/liquid/main.swift
swiftc -O work/liquid/main.swift -o work/liquid/native
work/liquid/native > work/liquid/native.jsonl
