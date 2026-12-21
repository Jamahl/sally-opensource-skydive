#!/bin/zsh
# Exercise release parser latency and peak process memory without operating any apps.
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p work/impact
swift build -c release --target SallyCore
bin=$(swift build -c release --show-bin-path)
swiftc -O -I "$bin/Modules" "$bin"/SallyCore.build/*.swift.o Scripts/InteractionBench.swift -o work/impact/interaction
/usr/bin/time -l work/impact/interaction --strict
