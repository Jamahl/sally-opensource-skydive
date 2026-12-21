#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p work/intent
swift build -c release --target SallyCore
bin=$(swift build -c release --show-bin-path)
swiftc -O -parse-as-library -I "$bin/Modules" "$bin"/SallyCore.build/*.swift.o Scripts/IntentBench.swift -o work/intent/bench
work/intent/bench "$@"
