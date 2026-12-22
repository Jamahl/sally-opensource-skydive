#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p work/intent
# Compile with the core sources so the benchmark uses the app's own planner prompt.
swiftc -O -parse-as-library Sources/SallyCore/*.swift Scripts/{IntentBench,PlannerCompare,PlannerScenes}.swift -o work/intent/bench
work/intent/bench "$@"
