#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p work/desktop
swift build -c release --target SallyCore
bin=$(swift build -c release --show-bin-path)
swiftc -parse-as-library -O -I "$bin/Modules" "$bin"/SallyCore.build/*.swift.o Scripts/DesktopBench.swift -o work/desktop/bench
work/desktop/bench
