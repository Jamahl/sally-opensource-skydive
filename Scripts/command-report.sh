#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p work/checks
swiftc -O -parse-as-library Sources/SallyCore/*.swift Scripts/CommandReport.swift -o work/checks/command-report
work/checks/command-report "$@"
